import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/anjuman_model.dart';
import '../models/closed_member_model.dart';
import '../models/financial_settings_model.dart';
import '../models/loan_model.dart';
import '../models/registration_request_model.dart';
import '../models/transaction_model.dart';
import '../models/user_model.dart';
import '../utils/username_generator.dart';
import 'auth_service.dart';
import 'loan_rules.dart';
import 'sms_service.dart';

class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final AuthService _authService = AuthService();
  final SmsService _smsService = SmsService();

  // ===========================================================================
  // ANJUMAN STREAMS & QUERIES
  // ===========================================================================

  Stream<List<AnjumanModel>> streamApprovedAnjumans() {
    return _db
        .collection('NGOs')
        .where('status', whereIn: ['Active', 'Approved'])
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map(AnjumanModel.fromDoc)
              .where((a) => a.isAccountEnabled && !a.isExpired())
              .toList();
          list.sort((a, b) => a.ngoName.toLowerCase().compareTo(b.ngoName.toLowerCase()));
          return list;
        });
  }

  Stream<List<AnjumanModel>> streamAllAnjumans() {
    return _db.collection('NGOs').snapshots().map((snap) {
      final list = snap.docs.map(AnjumanModel.fromDoc).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  Stream<AnjumanModel?> streamAnjuman(String ngoId) {
    return _db.collection('NGOs').doc(ngoId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return AnjumanModel.fromDoc(doc);
    });
  }

  Future<AnjumanModel?> getAnjuman(String ngoId) async {
    final doc = await _db.collection('NGOs').doc(ngoId).get();
    if (!doc.exists) return null;
    return AnjumanModel.fromDoc(doc);
  }

  // ===========================================================================
  // REGISTRATION REQUESTS (ANJUMAN ADMIN SIGNUP -> SUPER ADMIN APPROVAL)
  // ===========================================================================

  Future<String> submitAnjumanRegistrationRequest({
    required String anjumanName,
    required int totalMembers,
    required String contactNumber,
    required String operatingDuration,
    String anjumanEmail = '',
    required String applicantName,
    required String gender,
    required String dob,
    required String city,
    required String state,
    required String address,
    String alternateMobile = '',
  }) async {
    final ref = await _db.collection('RegistrationRequests').add({
      'anjumanName': anjumanName.trim(),
      'totalMembers': totalMembers,
      'contactNumber': contactNumber.trim(),
      'operatingDuration': operatingDuration.trim(),
      'requestedLicenseDuration': '1 Month',
      'anjumanEmail': anjumanEmail.trim(),
      'applicantName': applicantName.trim(),
      'gender': gender,
      'dob': dob.trim(),
      'city': city.trim(),
      'state': state.trim(),
      'address': address.trim(),
      'alternateMobile': alternateMobile.trim(),
      'status': 'Pending',
      'declineReason': '',
      'generatedNgoId': '',
      'generatedAdminUsername': '',
      'submittedAt': DateTime.now(),
      'reviewedAt': null,
      'reviewedBy': '',
    });
    return ref.id;
  }

  Stream<List<RegistrationRequestModel>> streamRegistrationRequests({String? status}) {
    Query query = _db.collection('RegistrationRequests');
    if (status != null && status.isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }
    return query.snapshots().map((snap) {
      final list = snap.docs.map(RegistrationRequestModel.fromDoc).toList();
      list.sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
      return list;
    });
  }

  /// Approves a pending Anjuman registration, creates the Anjuman with the
  /// selected license duration, initializes financial settings, generates
  /// Admin<ABBR>0000 + temporary password, provisions Firebase Auth, and sends credentials.
  Future<Map<String, dynamic>> approveRegistrationRequest({
    required String requestId,
    required String reviewedBy,
    int licenseAmount = 1,
    String licenseUnit = 'months',
  }) async {
    final reqRef = _db.collection('RegistrationRequests').doc(requestId);
    final reqSnap = await reqRef.get();
    if (!reqSnap.exists) throw 'Registration request not found.';
    final req = RegistrationRequestModel.fromDoc(reqSnap);
    if (req.status != 'Pending') {
      throw 'This request has already been ${req.status.toLowerCase()}.';
    }

    final baseAbbr = UsernameGenerator.buildAbbreviation(req.anjumanName);
    String ngoId = baseAbbr.toLowerCase();
    String abbr = baseAbbr;
    int adminNumeric = 0;

    // Ensure unique NGO doc ID and Admin username
    for (var attempt = 0; attempt < 50; attempt++) {
      final candidateNgoId = attempt == 0 ? baseAbbr.toLowerCase() : '${baseAbbr.toLowerCase()}$attempt';
      final candidateAdmin = UsernameGenerator.formatAdminUsername(baseAbbr, attempt);
      final ngoExists = (await _db.collection('NGOs').doc(candidateNgoId).get()).exists;
      final userExists = (await _db.collection('UserIndex').doc(candidateAdmin.toLowerCase()).get()).exists;
      if (!ngoExists && !userExists) {
        ngoId = candidateNgoId;
        adminNumeric = attempt;
        break;
      }
    }

    final adminUsername = UsernameGenerator.formatAdminUsername(abbr, adminNumeric);
    final tempPassword = UsernameGenerator.generateTemporaryPassword();
    final authEmail = AuthService.syntheticAuthEmail(adminUsername);

    // Provision Firebase Auth user on secondary app so Super Admin stays signed in.
    final uid = await _authService.provisionAuthUser(
      username: adminUsername,
      password: tempPassword,
    );

    final salt = PasswordSecurity.generateSalt();
    final passwordHash = PasswordSecurity.hashPassword(tempPassword, salt);
    final now = DateTime.now();
    final licenseLabel = SubscriptionHelper.formatDurationLabel(licenseAmount, licenseUnit);
    final expiryDate = SubscriptionHelper.addDuration(now, licenseAmount, licenseUnit);

    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final userRef = ngoRef.collection('Users').doc(adminUsername);
    final settingsRef = ngoRef.collection('Settings').doc('financial');
    final renewalRef = ngoRef.collection('SubscriptionRenewals').doc();
    final indexRef = _db.collection('UserIndex').doc(adminUsername.toLowerCase());
    final byUidRef = _db.collection('UsersByUid').doc(uid);

    await _db.runTransaction((tx) async {
      final freshReq = await tx.get(reqRef);
      if (freshReq['status'] != 'Pending') {
        throw 'Request was already processed.';
      }
      final freshNgo = await tx.get(ngoRef);
      if (freshNgo.exists) {
        throw 'Generated Anjuman ID already exists. Please retry.';
      }

      tx.set(ngoRef, {
        'ngoName': req.anjumanName,
        'shortCode': ngoId,
        'abbreviation': abbr,
        'adminUsername': adminUsername,
        'adminName': req.applicantName,
        'contactNumber': req.contactNumber,
        'email': req.anjumanEmail,
        'operatingDuration': req.operatingDuration,
        'city': req.city,
        'state': req.state,
        'address': req.address,
        'declaredMemberCount': req.totalMembers,
        'shareAmount': 1000.0,
        'availableBalance': 0.0,
        'totalRemainingLoan': 0.0,
        'status': 'Active',
        'isEnabled': true,
        'nextMemberNumber': 1,
        'createdAt': now,
        'subscriptionStartDate': now,
        'subscriptionExpiryDate': expiryDate,
        'licenseDuration': licenseLabel,
        'subscriptionStatus': 'Active',
        'lastRenewalDate': now,
      });

      tx.set(renewalRef, {
        'previousExpiryDate': null,
        'renewalDate': now,
        'durationAdded': licenseLabel,
        'newExpiryDate': expiryDate,
        'renewedBy': reviewedBy,
        'actionType': 'Initial License',
      });

      tx.set(settingsRef, FinancialSettingsModel.defaults().toMap());

      tx.set(userRef, {
        'username': adminUsername,
        'uid': uid,
        'ngoId': ngoId,
        'anjumanName': req.anjumanName,
        'name': req.applicantName,
        'role': 'ngo_admin',
        'contactNumber': req.contactNumber,
        'alternateMobile': req.alternateMobile,
        'email': req.anjumanEmail,
        'gender': req.gender,
        'dob': req.dob,
        'city': req.city,
        'state': req.state,
        'address': req.address,
        'status': 'Active',
        'mustChangePassword': true,
        'passwordHash': passwordHash,
        'passwordSalt': salt,
        'createdAt': now,
      });

      tx.set(indexRef, {
        'username': adminUsername,
        'uid': uid,
        'ngoId': ngoId,
        'role': 'ngo_admin',
        'authEmail': authEmail,
        'status': 'Active',
        'mustChangePassword': true,
        'createdAt': now,
      });

      tx.set(byUidRef, {
        'uid': uid,
        'username': adminUsername,
        'ngoId': ngoId,
        'role': 'ngo_admin',
      });

      tx.update(reqRef, {
        'status': 'Approved',
        'reviewedAt': now,
        'reviewedBy': reviewedBy,
        'generatedNgoId': ngoId,
        'generatedAdminUsername': adminUsername,
        'approvedLicenseDuration': licenseLabel,
        'subscriptionExpiryDate': expiryDate,
      });
    });

    final smsResult = await _smsService.sendCredentials(
      mobileNumber: req.contactNumber,
      recipientName: req.applicantName,
      username: adminUsername,
      temporaryPassword: tempPassword,
      anjumanName: req.anjumanName,
      email: req.anjumanEmail,
      ngoId: ngoId,
    );

    return {
      'ngoId': ngoId,
      'anjumanName': req.anjumanName,
      'adminUsername': adminUsername,
      'temporaryPassword': tempPassword,
      'contactNumber': req.contactNumber,
      'licenseDuration': licenseLabel,
      'expiryDate': expiryDate,
      'smsResult': smsResult,
    };
  }

  Future<void> declineRegistrationRequest({
    required String requestId,
    required String reviewedBy,
    String reason = '',
  }) async {
    await _db.collection('RegistrationRequests').doc(requestId).update({
      'status': 'Declined',
      'declineReason': reason.trim(),
      'reviewedAt': DateTime.now(),
      'reviewedBy': reviewedBy,
    });
  }

  // ===========================================================================
  // MEMBER SELF-REGISTRATION & ATOMIC USERNAME GENERATION
  // ===========================================================================

  Future<Map<String, dynamic>> registerMember({
    required String ngoId,
    required String fullName,
    required String contactNumber,
    String email = '',
    required String referenceMemberName,
    required String gender,
    required String dob,
    required String city,
    required String state,
    required String address,
    String alternateMobile = '',
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final tempPassword = UsernameGenerator.generateTemporaryPassword();
    final isSelfSignup = !_authService.hasCurrentUser;

    late String uid;
    late String authEmail;

    if (isSelfSignup) {
      final uniqueTag = AppFormatters.generateTransactionRef('USR').toLowerCase();
      authEmail = '$uniqueTag@anjuman.local';
      final created = await _authService.createPrimaryAuthUserForSelfSignup(
        authEmail: authEmail,
        password: tempPassword,
      );
      uid = created['uid']!;
    } else {
      final uniqueTag = AppFormatters.generateTransactionRef('USR').toLowerCase();
      authEmail = '$uniqueTag@anjuman.local';
      uid = await _authService.provisionAuthUser(
        username: uniqueTag,
        password: tempPassword,
        preferredEmail: authEmail,
      );
    }

    // Atomically reserve the next unique member number in a transaction
    late String memberUsername;
    late String memberId;
    late String anjumanName;

    try {
      await _db.runTransaction((tx) async {
        final ngoSnap = await tx.get(ngoRef);
        if (!ngoSnap.exists) throw 'Selected Anjuman does not exist.';
        final ngoData = ngoSnap.data()!;
        final status = (ngoData['status'] ?? 'Active').toString();
        if (status != 'Active' && status != 'Approved') {
          throw 'Selected Anjuman is not approved for registration.';
        }

        anjumanName = (ngoData['ngoName'] ?? ngoId).toString();
        final abbr = (ngoData['abbreviation'] ?? ngoId.toUpperCase()).toString();
        final nextNum = (ngoData['nextMemberNumber'] as num?)?.toInt() ?? 1;

        memberId = nextNum.toString().padLeft(4, '0');
        memberUsername = UsernameGenerator.formatMemberUsername(abbr, nextNum);
        tx.update(ngoRef, {'nextMemberNumber': nextNum + 1});
      });

      final salt = PasswordSecurity.generateSalt();
      final passwordHash = PasswordSecurity.hashPassword(tempPassword, salt);
      final now = DateTime.now();

      final batch = _db.batch();
      batch.set(ngoRef.collection('Users').doc(memberId), {
        'memberId': memberId,
        'userDocId': memberId,
        'usesMemberId': true,
        'username': memberUsername,
        'uid': uid,
        'ngoId': ngoId,
        'anjumanName': anjumanName,
        'name': fullName.trim(),
        'role': 'member',
        'contactNumber': contactNumber.trim(),
        'alternateMobile': alternateMobile.trim(),
        'email': email.trim(),
        'referenceMemberName': referenceMemberName.trim(),
        'gender': gender,
        'dob': dob.trim(),
        'city': city.trim(),
        'state': state.trim(),
        'address': address.trim(),
        'status': 'Active',
        'mustChangePassword': true,
        'passwordHash': passwordHash,
        'passwordSalt': salt,
        'totalSharesCount': 0,
        'totalShareAmount': 0.0,
        'totalEmiPaid': 0.0,
        'remainingLoanBalance': 0.0,
        'currentLoanStatus': 'None',
        'membershipStartDate': now,
        'createdAt': now,
      });

      batch.set(_db.collection('UserIndex').doc(memberUsername.toLowerCase()), {
        'username': memberUsername,
        'memberId': memberId,
        'userDocId': memberId,
        'usesMemberId': true,
        'uid': uid,
        'ngoId': ngoId,
        'role': 'member',
        'authEmail': authEmail,
        'status': 'Active',
        'mustChangePassword': true,
        'createdAt': now,
      });

      batch.set(_db.collection('UsersByUid').doc(uid), {
        'uid': uid,
        'username': memberUsername,
        'memberId': memberId,
        'userDocId': memberId,
        'ngoId': ngoId,
        'role': 'member',
      });

      batch.set(ngoRef.collection('UsernameHistory').doc(), {
        'username': memberUsername,
        'memberId': memberId,
        'memberName': fullName.trim(),
        'previousMemberId': '',
        'previousMemberName': '',
        'action': 'AssignedNew',
        'assignedBy': isSelfSignup ? 'SelfSignup' : 'Admin',
        'assignedAt': now,
      });

      await batch.commit();

      final smsResult = await _smsService.sendCredentials(
        mobileNumber: contactNumber.trim(),
        recipientName: fullName.trim(),
        username: memberUsername,
        temporaryPassword: tempPassword,
        anjumanName: anjumanName,
        email: email.trim(),
        ngoId: ngoId,
      );

      if (isSelfSignup) {
        await _authService.signOut();
      }

      return {
        'memberId': memberId,
        'username': memberUsername,
        'temporaryPassword': tempPassword,
        'anjumanName': anjumanName,
        'contactNumber': contactNumber.trim(),
        'smsResult': smsResult,
      };
    } catch (e) {
      if (isSelfSignup) {
        await _authService.signOut();
      }
      rethrow;
    }
  }

  // ===========================================================================
  // ADMIN FINANCIAL SETTINGS
  // ===========================================================================

  Future<FinancialSettingsModel> getFinancialSettings(String ngoId) async {
    final ngo = await getAnjuman(ngoId);
    final doc = await _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Settings')
        .doc('financial')
        .get();
    return FinancialSettingsModel.fromDoc(
      doc,
      fallbackShareAmount: ngo?.shareAmount ?? 1000,
    );
  }

  Stream<FinancialSettingsModel> streamFinancialSettings(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Settings')
        .doc('financial')
        .snapshots()
        .map((doc) => FinancialSettingsModel.fromDoc(doc));
  }

  Future<void> updateFinancialSettings({
    required String ngoId,
    required FinancialSettingsModel settings,
    required String updatedBy,
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final batch = _db.batch();
    batch.set(
      ngoRef.collection('Settings').doc('financial'),
      settings.toMap(),
      SetOptions(merge: true),
    );
    batch.update(ngoRef, {'shareAmount': settings.defaultShareAmount});
    batch.set(ngoRef.collection('AuditLogs').doc(), {
      'action': 'UpdateFinancialSettings',
      'performedBy': updatedBy,
      'details': settings.toMap(),
      'createdAt': DateTime.now(),
    });
    await batch.commit();
  }

  // ===========================================================================
  // MEMBERS MANAGEMENT
  // ===========================================================================

  Stream<List<UserModel>> streamMembers(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Users')
        .where('role', isEqualTo: 'member')
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map((d) => UserModel.fromDoc(d, ngoId: ngoId))
              .where((u) => u.status != 'Closed')
              .toList();
          list.sort((a, b) => a.username.compareTo(b.username));
          return list;
        });
  }

  Stream<List<ClosedMemberModel>> streamClosedMembers(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('ClosedMembers')
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map((d) => ClosedMemberModel.fromDoc(d, ngoId: ngoId))
              .toList();
          list.sort((a, b) => b.closureDate.compareTo(a.closureDate));
          return list;
        });
  }

  Stream<List<Map<String, dynamic>>> streamUsernameHistory(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('UsernameHistory')
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) {
            final data = Map<String, dynamic>.from(d.data());
            data['id'] = d.id;
            return data;
          }).toList();
          list.sort((a, b) {
            final da = parseFirestoreDate(a['assignedAt']);
            final db = parseFirestoreDate(b['assignedAt']);
            return db.compareTo(da);
          });
          return list;
        });
  }

  bool _matchesMemberData(
    Map<String, dynamic> data, {
    required String memberId,
    required String username,
  }) {
    final docMemberId = (data['memberId'] ?? '').toString().trim();
    if (docMemberId.isNotEmpty && memberId.isNotEmpty) {
      return docMemberId == memberId;
    }
    return docMemberId.isEmpty &&
        (data['memberUsername'] ?? '').toString() == username;
  }

  Future<DocumentSnapshot<Map<String, dynamic>>?> _resolveMemberDoc(
    String ngoId, {
    String userDocId = '',
    String memberId = '',
    String username = '',
    bool preferActive = false,
  }) async {
    final usersCol = _db.collection('NGOs').doc(ngoId).collection('Users');
    if (userDocId.isNotEmpty) {
      final s = await usersCol.doc(userDocId).get();
      if (s.exists) return s;
    }
    if (memberId.isNotEmpty) {
      final s = await usersCol.doc(memberId).get();
      if (s.exists) return s;
      final q = await usersCol.where('memberId', isEqualTo: memberId).limit(1).get();
      if (q.docs.isNotEmpty) return q.docs.first;
    }
    if (username.isNotEmpty) {
      if (preferActive) {
        final activeQ = await usersCol
            .where('username', isEqualTo: username)
            .where('status', isEqualTo: 'Active')
            .limit(1)
            .get();
        if (activeQ.docs.isNotEmpty) return activeQ.docs.first;
      }
      final q = await usersCol.where('username', isEqualTo: username).limit(1).get();
      if (q.docs.isNotEmpty) return q.docs.first;
      final legacy = await usersCol.doc(username).get();
      if (legacy.exists) return legacy;
    }
    return null;
  }

  Stream<UserModel?> streamMember(
    String ngoId,
    String username, {
    String userDocId = '',
    String memberId = '',
  }) {
    final usersCol = _db.collection('NGOs').doc(ngoId).collection('Users');
    if (userDocId.isNotEmpty) {
      return usersCol
          .doc(userDocId)
          .snapshots()
          .map((doc) => doc.exists ? UserModel.fromDoc(doc, ngoId: ngoId) : null);
    }
    if (memberId.isNotEmpty) {
      return usersCol
          .where('role', isEqualTo: 'member')
          .snapshots()
          .map((snap) {
            for (final d in snap.docs) {
              final m = UserModel.fromDoc(d, ngoId: ngoId);
              if (m.memberId == memberId) return m;
            }
            return null;
          });
    }
    return usersCol
        .doc(username)
        .snapshots()
        .map((doc) => doc.exists ? UserModel.fromDoc(doc, ngoId: ngoId) : null);
  }

  Future<UserModel?> getMember(
    String ngoId,
    String username, {
    String userDocId = '',
    String memberId = '',
  }) async {
    final doc = await _resolveMemberDoc(
      ngoId,
      userDocId: userDocId,
      memberId: memberId,
      username: username,
      preferActive: true,
    );
    if (doc == null || !doc.exists) return null;
    return UserModel.fromDoc(doc, ngoId: ngoId);
  }

  // ===========================================================================
  // MEMBER EXIT, SETTLEMENT, RECORD DELETION & USERNAME REUSE
  // ===========================================================================

  static const _ledgerFundAdjustmentTypes = [
    'Share Refund Out',
    'Other Dues In',
    'Archived Member Net Balance',
  ];

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _queryMemberCollectionDocs(
    CollectionReference<Map<String, dynamic>> col, {
    required String memberId,
    required String username,
    String usernameField = 'memberUsername',
    String memberIdField = 'memberId',
  }) async {
    final byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    if (memberId.isNotEmpty) {
      final snap = await col.where(memberIdField, isEqualTo: memberId).get();
      for (final d in snap.docs) {
        byId[d.id] = d;
      }
    }
    if (username.isNotEmpty) {
      final legacySnap =
          await col.where(usernameField, isEqualTo: username).get();
      for (final d in legacySnap.docs) {
        final data = d.data();
        final docMemId = (data[memberIdField] ?? '').toString().trim();
        if (docMemId.isEmpty ||
            (memberId.isNotEmpty && docMemId == memberId)) {
          byId[d.id] = d;
        }
      }
    }
    return byId.values.toList();
  }

  /// Calculates the authoritative financial position of an active member prior
  /// to membership closure and settlement.
  Future<Map<String, dynamic>> getMemberExitPosition(
    String ngoId,
    String username, {
    String userDocId = '',
    String memberId = '',
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final member = await getMember(
      ngoId,
      username,
      userDocId: userDocId,
      memberId: memberId,
    );
    if (member == null) {
      throw 'Member $username was not found.';
    }
    final settings = await getFinancialSettings(ngoId);
    final targetMemberId = member.memberId;

    final sharesDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Shares'),
      memberId: targetMemberId,
      username: member.username,
    );
    final paymentsDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('LoanPayments'),
      memberId: targetMemberId,
      username: member.username,
    );
    final loansDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Loans'),
      memberId: targetMemberId,
      username: member.username,
    );

    int totalSharesCount = 0;
    double totalShareAmount = 0;
    for (final d in sharesDocs) {
      final data = d.data();
      if ((data['status'] ?? 'Paid') == 'Reversed') continue;
      totalSharesCount++;
      totalShareAmount += (data['shareAmount'] as num?)?.toDouble() ?? 0;
    }

    double totalEmiPaid = 0;
    for (final d in paymentsDocs) {
      final data = d.data();
      if ((data['status'] ?? 'Paid') == 'Reversed') continue;
      totalEmiPaid += (data['emiPaid'] as num?)?.toDouble() ?? 0;
    }

    double originalLoanAmount = 0;
    double remainingLoanBalance = 0;
    double pendingEmiAmount = 0;
    int pendingLoanRequestsCount = 0;
    LoanModel? firstActiveLoan;

    final now = DateTime.now();
    for (final d in loansDocs) {
      final loan = LoanModel.fromDoc(d, ngoId: ngoId);
      if (loan.status == 'Active') {
        firstActiveLoan ??= loan;
        originalLoanAmount += loan.amount;
        remainingLoanBalance += loan.remainingBalance;
        pendingEmiAmount += LoanRules.calculateEmiDue(
          activeLoan: loan,
          targetMonth: now,
        ).totalDue;
      } else if (loan.status == 'Pending') {
        pendingLoanRequestsCount++;
      }
    }

    final refundableShareAmount =
        ((totalShareAmount *
                    (settings.shareRefundPercentage.clamp(0.0, 100.0) /
                        100.0)) *
                100)
            .roundToDouble() /
        100;

    return {
      'member': member,
      'settings': settings,
      'activeLoan': firstActiveLoan,
      'totalSharesCount': totalSharesCount,
      'totalShareAmount': (totalShareAmount * 100).roundToDouble() / 100,
      'totalEmiPaid': (totalEmiPaid * 100).roundToDouble() / 100,
      'originalLoanAmount': (originalLoanAmount * 100).roundToDouble() / 100,
      'remainingLoanBalance':
          (remainingLoanBalance * 100).roundToDouble() / 100,
      'pendingEmiAmount': (pendingEmiAmount * 100).roundToDouble() / 100,
      'refundableShareAmount': refundableShareAmount,
      'pendingLoanRequestsCount': pendingLoanRequestsCount,
    };
  }

  /// Settles a member's shares, active loans, and other dues atomically, closes
  /// their membership, deactivates login credentials, stamps permanent Member ID
  /// onto any legacy financial records, and creates a ClosedMembers entry.
  Future<ClosedMemberModel> closeMemberWithSettlement({
    required String ngoId,
    required String username,
    String userDocId = '',
    String memberId = '',
    required String reason,
    required DateTime paymentDate,
    double otherDues = 0,
    bool applyShareOffset = true,
    double finalLoanRepayment = 0,
    double otherDuesPaid = 0,
    double loanWriteOff = 0,
    String writeOffReason = '',
    required double shareRefundPaid,
    String remarks = '',
    required String performedBy,
  }) async {
    if (reason.trim().isEmpty) {
      throw 'Please provide a reason for closing this membership.';
    }
    if (loanWriteOff > 0 && writeOffReason.trim().isEmpty) {
      throw 'An authorised reason is required when recording a loan write-off.';
    }

    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final position = await getMemberExitPosition(
      ngoId,
      username,
      userDocId: userDocId,
      memberId: memberId,
    );
    final memberModel = position['member'] as UserModel;
    if (memberModel.status == 'Closed') {
      throw 'This membership is already closed.';
    }

    final resolvedMemberId = memberModel.memberId;
    final resolvedUsername = memberModel.username;
    final memberRef = ngoRef.collection('Users').doc(memberModel.docId);
    final userIndexRef =
        _db.collection('UserIndex').doc(resolvedUsername.toLowerCase());
    final settingsRef = ngoRef.collection('Settings').doc('financial');

    final currentFundBalance = await getFundBalance(ngoId);
    final sharesDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Shares'),
      memberId: resolvedMemberId,
      username: resolvedUsername,
    );
    final loansDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Loans'),
      memberId: resolvedMemberId,
      username: resolvedUsername,
    );
    final paymentsDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('LoanPayments'),
      memberId: resolvedMemberId,
      username: resolvedUsername,
    );
    final ledgerDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Ledger'),
      memberId: resolvedMemberId,
      username: resolvedUsername,
    );
    final notifDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Notifications'),
      memberId: resolvedMemberId,
      username: resolvedUsername,
      usernameField: 'recipientUsername',
      memberIdField: 'recipientMemberId',
    );

    final activeLoanRefs = loansDocs
        .where((d) => (d.data()['status'] ?? '') == 'Active')
        .map((d) => d.reference)
        .toList();
    final pendingLoanRefs = loansDocs
        .where((d) => (d.data()['status'] ?? '') == 'Pending')
        .map((d) => d.reference)
        .toList();

    final txRef = AppFormatters.generateTransactionRef('EXIT');
    final closureRef = ngoRef.collection('ClosedMembers').doc();
    final now = DateTime.now();
    final monthKey = AppFormatters.monthKey(paymentDate);
    final monthYear = AppFormatters.monthYearLabel(paymentDate);

    late ClosedMemberModel closedModel;

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final memberSnap = await tx.get(memberRef);
      final indexSnap = await tx.get(userIndexRef);
      final settingsSnap = await tx.get(settingsRef);

      final activeLoanSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final ref in activeLoanRefs) {
        activeLoanSnaps.add(await tx.get(ref));
      }
      final pendingLoanSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final ref in pendingLoanRefs) {
        pendingLoanSnaps.add(await tx.get(ref));
      }

      if (!ngoSnap.exists) throw 'Anjuman record not found.';
      if (!memberSnap.exists) throw 'Member record not found.';

      final mData = memberSnap.data()!;
      if ((mData['role'] ?? 'member') != 'member') {
        throw 'Only member accounts can be closed through this workflow.';
      }
      if ((mData['status'] ?? 'Active') == 'Closed') {
        throw 'Member $resolvedUsername is already closed.';
      }

      final settings = settingsSnap.exists
          ? FinancialSettingsModel.fromDoc(settingsSnap)
          : FinancialSettingsModel.defaults();

      double liveRemainingLoan = 0;
      double liveOriginalLoan = 0;
      for (final lSnap in activeLoanSnaps) {
        final lData = lSnap.data();
        if (lData != null && (lData['status'] ?? '') == 'Active') {
          liveOriginalLoan += (lData['amount'] as num?)?.toDouble() ?? 0;
          liveRemainingLoan +=
              (lData['remainingBalance'] as num?)?.toDouble() ?? 0;
        }
      }
      liveRemainingLoan = (liveRemainingLoan * 100).roundToDouble() / 100;
      liveOriginalLoan = (liveOriginalLoan * 100).roundToDouble() / 100;

      final totalShareAmt = (position['totalShareAmount'] as double?) ?? 0;
      final totalSharesCount = (position['totalSharesCount'] as int?) ?? 0;
      final totalEmiPaid = (position['totalEmiPaid'] as double?) ?? 0;

      final settlement = LoanRules.calculateExitSettlement(
        totalShareAmount: totalShareAmt,
        shareRefundPercentage: settings.shareRefundPercentage,
        remainingLoanBalance: liveRemainingLoan,
        otherDues: otherDues,
        allowShareLoanOffset: settings.allowShareLoanOffset,
        applyShareOffset: applyShareOffset,
        finalLoanRepayment: finalLoanRepayment,
        otherDuesPaid: otherDuesPaid,
        loanWriteOff: loanWriteOff,
        shareRefundPaid: shareRefundPaid,
      );

      if (settlement.hasOverpayment) {
        throw 'Entered payment or refund amounts exceed the allowable balance.';
      }
      if (!settlement.isFullySettled) {
        throw 'All outstanding loan dues, other dues, and share refunds must be settled before closing membership.';
      }

      final newBalance =
          ((currentFundBalance + settlement.netCashImpact) * 100)
              .roundToDouble() /
          100;
      if (settlement.netCashImpact < 0 && newBalance < -0.01) {
        throw 'Insufficient Anjuman available balance (${AppFormatters.currency(currentFundBalance)}) to pay share refund (${AppFormatters.currency(settlement.shareRefundPaid)}).';
      }

      final memberName = (mData['name'] ?? resolvedUsername).toString();

      // Ensure all legacy documents belonging to this member carry permanent memberId
      // before the username is released for reuse.
      for (final d in sharesDocs) {
        if ((d.data()['memberId'] ?? '').toString().trim().isEmpty) {
          tx.update(d.reference, {'memberId': resolvedMemberId});
        }
      }
      for (final d in paymentsDocs) {
        if ((d.data()['memberId'] ?? '').toString().trim().isEmpty) {
          tx.update(d.reference, {'memberId': resolvedMemberId});
        }
      }
      for (final d in loansDocs) {
        if ((d.data()['memberId'] ?? '').toString().trim().isEmpty) {
          tx.update(d.reference, {'memberId': resolvedMemberId});
        }
      }
      for (final d in ledgerDocs) {
        if ((d.data()['memberId'] ?? '').toString().trim().isEmpty) {
          tx.update(d.reference, {'memberId': resolvedMemberId});
        }
      }
      for (final d in notifDocs) {
        if ((d.data()['recipientMemberId'] ?? '').toString().trim().isEmpty) {
          tx.update(d.reference, {'recipientMemberId': resolvedMemberId});
        }
      }

      // Close active loan(s)
      for (final lSnap in activeLoanSnaps) {
        final lData = lSnap.data();
        if (lData == null || (lData['status'] ?? '') != 'Active') continue;
        final curPrincipalPaid =
            (lData['principalPaid'] as num?)?.toDouble() ?? 0;
        final curRem = (lData['remainingBalance'] as num?)?.toDouble() ?? 0;
        tx.update(lSnap.reference, {
          'memberId': resolvedMemberId,
          'remainingBalance': 0.0,
          'principalPaid':
              ((curPrincipalPaid + curRem) * 100).roundToDouble() / 100,
          'status': 'Completed',
          'completedAt': now,
          'closedWithSettlement': true,
          'settlementRef': txRef,
        });
      }

      // Cancel any pending loan requests
      for (final pSnap in pendingLoanSnaps) {
        final pData = pSnap.data();
        if (pData == null || (pData['status'] ?? '') != 'Pending') continue;
        tx.update(pSnap.reference, {
          'memberId': resolvedMemberId,
          'status': 'Cancelled',
          'rejectionReason': 'Membership closed before loan approval',
          'reviewedAt': now,
          'reviewedBy': performedBy,
        });
      }

      if (settlement.finalLoanRepayment > 0) {
        final primaryLoanId =
            activeLoanSnaps.isNotEmpty ? activeLoanSnaps.first.id : '';
        tx.set(ngoRef.collection('LoanPayments').doc(), {
          'loanId': primaryLoanId,
          'memberId': resolvedMemberId,
          'memberUsername': resolvedUsername,
          'memberName': memberName,
          'emiPaid': settlement.finalLoanRepayment,
          'principalComponent': settlement.finalLoanRepayment,
          'interestComponent': 0.0,
          'feeComponent': 0.0,
          'monthKey': monthKey,
          'monthYear': monthYear,
          'paymentDate': paymentDate,
          'remarks': remarks.trim().isNotEmpty
              ? 'Exit Settlement Repayment: ${remarks.trim()}'
              : 'Exit Settlement - Final Loan Repayment',
          'transactionRef': txRef,
          'settlementType': 'ExitLoanRepayment',
          'status': 'Paid',
          'recordedBy': performedBy,
          'createdAt': now,
        });

        tx.set(ngoRef.collection('Ledger').doc(), {
          'type': 'EMI In',
          'amount': settlement.finalLoanRepayment,
          'principalAmount': settlement.finalLoanRepayment,
          'interestAmount': 0.0,
          'feeAmount': 0.0,
          'memberId': resolvedMemberId,
          'memberUsername': resolvedUsername,
          'memberName': memberName,
          'loanId': primaryLoanId,
          'monthKey': monthKey,
          'monthYear': monthYear,
          'transactionRef': txRef,
          'status': 'Active',
          'remarks': 'Exit Settlement - Final Loan Repayment',
          'recordedBy': performedBy,
          'paymentDate': paymentDate,
          'createdAt': now,
        });
      }

      if (settlement.shareToLoanAdjustment > 0) {
        tx.set(ngoRef.collection('Ledger').doc(), {
          'type': 'Share-Loan Adjustment',
          'amount': 0.0,
          'principalAmount': settlement.shareToLoanAdjustment,
          'interestAmount': 0.0,
          'feeAmount': 0.0,
          'memberId': resolvedMemberId,
          'memberUsername': resolvedUsername,
          'memberName': memberName,
          'monthKey': monthKey,
          'monthYear': monthYear,
          'transactionRef': txRef,
          'status': 'Active',
          'remarks':
              'Offset ₹${settlement.shareToLoanAdjustment.toStringAsFixed(0)} refundable shares against loan balance',
          'recordedBy': performedBy,
          'paymentDate': paymentDate,
          'createdAt': now,
        });
      }

      if (settlement.loanWriteOff > 0) {
        tx.set(ngoRef.collection('Ledger').doc(), {
          'type': 'Loan Write-Off',
          'amount': 0.0,
          'principalAmount': settlement.loanWriteOff,
          'interestAmount': 0.0,
          'feeAmount': 0.0,
          'memberId': resolvedMemberId,
          'memberUsername': resolvedUsername,
          'memberName': memberName,
          'monthKey': monthKey,
          'monthYear': monthYear,
          'transactionRef': txRef,
          'status': 'Active',
          'remarks': 'Authorised loan write-off: ${writeOffReason.trim()}',
          'recordedBy': performedBy,
          'paymentDate': paymentDate,
          'createdAt': now,
        });
      }

      if (settlement.otherDuesPaid > 0) {
        tx.set(ngoRef.collection('Ledger').doc(), {
          'type': 'Other Dues In',
          'amount': settlement.otherDuesPaid,
          'principalAmount': 0.0,
          'interestAmount': 0.0,
          'feeAmount': settlement.otherDuesPaid,
          'memberId': resolvedMemberId,
          'memberUsername': resolvedUsername,
          'memberName': memberName,
          'monthKey': monthKey,
          'monthYear': monthYear,
          'transactionRef': txRef,
          'status': 'Active',
          'remarks': 'Exit Settlement - Other dues collected',
          'recordedBy': performedBy,
          'paymentDate': paymentDate,
          'createdAt': now,
        });
      }

      if (settlement.shareRefundPaid > 0) {
        tx.set(ngoRef.collection('Ledger').doc(), {
          'type': 'Share Refund Out',
          'amount': -settlement.shareRefundPaid,
          'principalAmount': 0.0,
          'interestAmount': 0.0,
          'feeAmount': 0.0,
          'memberId': resolvedMemberId,
          'memberUsername': resolvedUsername,
          'memberName': memberName,
          'monthKey': monthKey,
          'monthYear': monthYear,
          'transactionRef': txRef,
          'status': 'Active',
          'remarks': remarks.trim().isNotEmpty
              ? 'Exit Share Refund: ${remarks.trim()}'
              : 'Exit Settlement - Share refund paid to member',
          'recordedBy': performedBy,
          'paymentDate': paymentDate,
          'createdAt': now,
        });
      }

      final startDate = mData['membershipStartDate'] != null
          ? parseFirestoreDate(mData['membershipStartDate'])
          : parseFirestoreDate(mData['createdAt']);
      final settlementStatus = settlement.loanWriteOff > 0
          ? 'Settled with Write-Off'
          : 'Settled';

      closedModel = ClosedMemberModel(
        closureId: closureRef.id,
        ngoId: ngoId,
        memberId: resolvedMemberId,
        username: resolvedUsername,
        userDocId: memberRef.id,
        memberName: memberName,
        contactNumber: (mData['contactNumber'] ?? '').toString(),
        email: (mData['email'] ?? '').toString(),
        membershipStartDate: startDate,
        closureDate: now,
        reasonForLeaving: reason.trim(),
        totalSharesCount: totalSharesCount,
        totalShareAmount: totalShareAmt,
        refundableShareAmount: settlement.refundableShareAmount,
        originalLoanAmount: liveOriginalLoan,
        totalEmiPaid:
            ((totalEmiPaid + settlement.finalLoanRepayment) * 100)
                .roundToDouble() /
            100,
        remainingLoanAtExit: liveRemainingLoan,
        otherDues: settlement.otherDues,
        finalLoanRepayment: settlement.finalLoanRepayment,
        otherDuesPaid: settlement.otherDuesPaid,
        loanWriteOff: settlement.loanWriteOff,
        writeOffReason: writeOffReason.trim(),
        shareToLoanAdjustment: settlement.shareToLoanAdjustment,
        shareRefundPaid: settlement.shareRefundPaid,
        finalSettlementAmount: settlement.netCashImpact,
        settlementStatus: settlementStatus,
        financialRecordsStatus: 'Retained',
        reusedByUsername: '',
        reusedByMemberId: '',
        reassignedToName: '',
        remarks: remarks.trim(),
        closedBy: performedBy,
        transactionRef: txRef,
      );

      tx.set(closureRef, closedModel.toMap());

      tx.update(memberRef, {
        'memberId': resolvedMemberId,
        'status': 'Closed',
        'closedAt': now,
        'closureId': closureRef.id,
        'closureReason': reason.trim(),
        'remainingLoanBalance': 0.0,
        'currentLoanStatus': 'Closed',
      });

      if (indexSnap.exists) {
        final idxData = indexSnap.data()!;
        final idxMemId = (idxData['memberId'] ?? '').toString();
        if (idxMemId.isEmpty || idxMemId == resolvedMemberId) {
          tx.update(userIndexRef, {'status': 'Closed', 'closedAt': now});
        }
      }

      final oldUid = (mData['uid'] ?? '').toString();
      if (oldUid.isNotEmpty) {
        tx.delete(_db.collection('UsersByUid').doc(oldUid));
      }

      final existingRemLoan =
          (ngoSnap.data()!['totalRemainingLoan'] as num?)?.toDouble() ?? 0;
      tx.update(ngoRef, {
        'availableBalance': newBalance < 0 ? 0.0 : newBalance,
        'totalRemainingLoan': math.max(
          0.0,
          ((existingRemLoan - liveRemainingLoan) * 100).roundToDouble() / 100,
        ),
      });

      tx.set(ngoRef.collection('UsernameHistory').doc(), {
        'username': resolvedUsername,
        'memberId': resolvedMemberId,
        'memberName': memberName,
        'previousMemberId': resolvedMemberId,
        'previousMemberName': memberName,
        'closureId': closureRef.id,
        'action': 'ReleasedOnClosure',
        'assignedBy': performedBy,
        'assignedAt': now,
      });

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'CloseMembershipWithSettlement',
        'closureId': closureRef.id,
        'memberId': resolvedMemberId,
        'memberUsername': resolvedUsername,
        'memberName': memberName,
        'reason': reason.trim(),
        'settlementStatus': settlementStatus,
        'refundableShareAmount': settlement.refundableShareAmount,
        'remainingLoanAtExit': liveRemainingLoan,
        'shareToLoanAdjustment': settlement.shareToLoanAdjustment,
        'finalLoanRepayment': settlement.finalLoanRepayment,
        'loanWriteOff': settlement.loanWriteOff,
        'shareRefundPaid': settlement.shareRefundPaid,
        'netCashImpact': settlement.netCashImpact,
        'transactionRef': txRef,
        'performedBy': performedBy,
        'createdAt': now,
      });
    });

    return closedModel;
  }

  /// Permanently deletes only eligible member-specific financial records
  /// (Shares, Loans, LoanPayments, Notifications) belonging to the closed
  /// member's internal Member ID while preserving fund balance and never touching
  /// any new member who may have reused the same username.
  Future<int> deleteClosedMemberFinancialRecords({
    required String ngoId,
    required String closureId,
    required String performedBy,
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final closedRef = ngoRef.collection('ClosedMembers').doc(closureId);
    final closedPreSnap = await closedRef.get();
    if (!closedPreSnap.exists) {
      throw 'Closed member record was not found.';
    }
    final closedPre = ClosedMemberModel.fromDoc(closedPreSnap, ngoId: ngoId);
    if (!closedPre.isSettled) {
      throw 'Cannot delete financial records while financial settlement is incomplete.';
    }
    if (closedPre.isRecordsDeleted) {
      throw 'Financial records for ${closedPre.username} (ID ${closedPre.memberId}) have already been deleted.';
    }

    final closedMemberId = closedPre.memberId;
    final closedUsername = closedPre.username;
    final closedDoc = await _resolveMemberDoc(
      ngoId,
      userDocId: closedPre.userDocId,
      memberId: closedMemberId,
      username: closedUsername,
    );
    final userRef = closedDoc?.reference ??
        ngoRef.collection('Users').doc(
          closedPre.userDocId.isNotEmpty ? closedPre.userDocId : closedUsername,
        );

    final sharesDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Shares'),
      memberId: closedMemberId,
      username: closedUsername,
    );
    final loansDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Loans'),
      memberId: closedMemberId,
      username: closedUsername,
    );
    final paymentsDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('LoanPayments'),
      memberId: closedMemberId,
      username: closedUsername,
    );
    final notifsDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Notifications'),
      memberId: closedMemberId,
      username: closedUsername,
      usernameField: 'recipientUsername',
      memberIdField: 'recipientMemberId',
    );
    final ledgerDocs = await _queryMemberCollectionDocs(
      ngoRef.collection('Ledger'),
      memberId: closedMemberId,
      username: closedUsername,
    );

    double shareCashRemoved = 0;
    for (final d in sharesDocs) {
      if ((d.data()['status'] ?? 'Paid') != 'Reversed') {
        shareCashRemoved += (d.data()['shareAmount'] as num?)?.toDouble() ?? 0;
      }
    }
    double emiCashRemoved = 0;
    for (final d in paymentsDocs) {
      if ((d.data()['status'] ?? 'Paid') != 'Reversed') {
        emiCashRemoved += (d.data()['emiPaid'] as num?)?.toDouble() ?? 0;
      }
    }
    double loanCashRemoved = 0;
    for (final d in loansDocs) {
      final data = d.data();
      final st = (data['status'] ?? '').toString();
      if (st == 'Active') {
        throw 'Cannot delete financial records while an active loan still exists.';
      }
      if (st == 'Completed') {
        loanCashRemoved += (data['amount'] as num?)?.toDouble() ?? 0;
      }
    }

    final cashImpactRemoved =
        ((shareCashRemoved + emiCashRemoved - loanCashRemoved) * 100)
            .roundToDouble() /
        100;

    final now = DateTime.now();
    int totalAffected = 0;

    await _db.runTransaction((tx) async {
      final closedSnap = await tx.get(closedRef);
      final userSnap = await tx.get(userRef);

      if (!closedSnap.exists) {
        throw 'Closed member record no longer exists.';
      }
      final liveClosed = ClosedMemberModel.fromDoc(closedSnap, ngoId: ngoId);
      if (!liveClosed.isSettled) {
        throw 'Cannot delete financial records while financial settlement is incomplete.';
      }
      if (liveClosed.isRecordsDeleted) {
        throw 'Financial records have already been deleted.';
      }
      if (userSnap.exists) {
        final uData = userSnap.data()!;
        final uMemId = UserModel.extractMemberId(
          uData['memberId'],
          (uData['username'] ?? '').toString(),
        );
        if (uMemId == liveClosed.memberId &&
            (uData['status'] ?? 'Active') != 'Closed') {
          throw 'Cannot delete records belonging to an active member.';
        }
      }

      if (cashImpactRemoved.abs() > 0.001) {
        tx.set(ngoRef.collection('Ledger').doc(), {
          'type': 'Archived Member Net Balance',
          'amount': cashImpactRemoved,
          'principalAmount': 0.0,
          'interestAmount': 0.0,
          'feeAmount': 0.0,
          'memberId': 'ARCHIVED_$closureId',
          'memberUsername': 'ARCHIVED_$closureId',
          'memberName': 'Archived Former Member',
          'monthKey': AppFormatters.monthKey(now),
          'monthYear': AppFormatters.monthYearLabel(now),
          'transactionRef': AppFormatters.generateTransactionRef('ARC'),
          'status': 'Active',
          'anonymized': true,
          'remarks':
              'Preserves Anjuman fund balance after deleting financial records for ${liveClosed.username} (Member ID ${liveClosed.memberId})',
          'recordedBy': performedBy,
          'paymentDate': now,
          'createdAt': now,
        });
      }

      for (final d in sharesDocs) {
        tx.delete(d.reference);
        totalAffected++;
      }
      for (final d in loansDocs) {
        tx.delete(d.reference);
        totalAffected++;
      }
      for (final d in paymentsDocs) {
        tx.delete(d.reference);
        totalAffected++;
      }
      for (final d in notifsDocs) {
        tx.delete(d.reference);
        totalAffected++;
      }

      for (final d in ledgerDocs) {
        tx.update(d.reference, {
          'memberId': 'ARCHIVED_$closureId',
          'memberUsername': 'ARCHIVED_$closureId',
          'memberName': 'Former Member (Archived)',
          'anonymized': true,
          'archivedAt': now,
        });
      }

      tx.update(closedRef, {
        'financialRecordsStatus': 'Deleted',
        'recordsDeletedAt': now,
        'recordsDeletedBy': performedBy,
      });

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'DeleteClosedMemberFinancialRecords',
        'closureId': closureId,
        'memberId': liveClosed.memberId,
        'targetUsername': liveClosed.username,
        'targetMemberName': liveClosed.memberName,
        'deletedDocsCount': totalAffected,
        'anonymizedLedgerCount': ledgerDocs.length,
        'preservedCashImpact': cashImpactRemoved,
        'performedBy': performedBy,
        'createdAt': now,
      });
    });

    return totalAffected;
  }

  /// Registers a new member using a previously released username from a closed
  /// settled member, generating a brand-new unique internal Member ID, a fresh
  /// financial account, fresh login credentials, and preserving any retained old
  /// financial records separately under the original Member ID.
  Future<Map<String, dynamic>> registerMemberWithReusedUsername({
    required String ngoId,
    required String closureId,
    required String fullName,
    required String contactNumber,
    String email = '',
    required String referenceMemberName,
    required String gender,
    required String dob,
    required String city,
    required String state,
    required String address,
    String alternateMobile = '',
    required String performedBy,
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final closedRef = ngoRef.collection('ClosedMembers').doc(closureId);

    final closedPreSnap = await closedRef.get();
    if (!closedPreSnap.exists) {
      throw 'Selected closed member record was not found.';
    }
    final closedPre = ClosedMemberModel.fromDoc(closedPreSnap, ngoId: ngoId);
    if (!closedPre.isSettled) {
      throw 'Cannot reuse username ${closedPre.username}: previous financial settlement is incomplete.';
    }
    if (closedPre.isUsernameReused) {
      throw 'Username ${closedPre.username} (Member ID ${closedPre.memberId}) has already been reused.';
    }

    final reusedUsername = closedPre.username;
    final activeConflict = await ngoRef
        .collection('Users')
        .where('username', isEqualTo: reusedUsername)
        .where('status', isEqualTo: 'Active')
        .limit(1)
        .get();
    if (activeConflict.docs.isNotEmpty) {
      throw 'Username $reusedUsername is currently in use by an active member.';
    }

    final oldUserDoc = await _resolveMemberDoc(
      ngoId,
      userDocId: closedPre.userDocId,
      memberId: closedPre.memberId,
      username: reusedUsername,
    );

    final tempPassword = UsernameGenerator.generateTemporaryPassword();
    final uniqueTag = AppFormatters.generateTransactionRef('USR').toLowerCase();
    final newAuthEmail = '$uniqueTag@anjuman.local';
    final newUid = await _authService.provisionAuthUser(
      username: uniqueTag,
      password: tempPassword,
      preferredEmail: newAuthEmail,
    );

    final salt = PasswordSecurity.generateSalt();
    final passwordHash = PasswordSecurity.hashPassword(tempPassword, salt);
    final now = DateTime.now();
    final indexRef =
        _db.collection('UserIndex').doc(reusedUsername.toLowerCase());

    late String anjumanName;
    late String newMemberId;

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final closedSnap = await tx.get(closedRef);
      final existingIndexSnap = await tx.get(indexRef);
      final oldUserSnap =
          oldUserDoc != null ? await tx.get(oldUserDoc.reference) : null;

      if (!ngoSnap.exists) throw 'Anjuman record not found.';
      final ngoData = ngoSnap.data()!;
      final ngoStatus = (ngoData['status'] ?? 'Active').toString();
      if (ngoStatus != 'Active' && ngoStatus != 'Approved') {
        throw 'Anjuman is not active for member registration.';
      }
      anjumanName = (ngoData['ngoName'] ?? ngoId).toString();

      if (!closedSnap.exists) {
        throw 'Closed member archive record no longer exists.';
      }
      final liveClosed = ClosedMemberModel.fromDoc(closedSnap, ngoId: ngoId);
      if (!liveClosed.isSettled) {
        throw 'Cannot reuse username while financial settlement is incomplete.';
      }
      if (liveClosed.isUsernameReused) {
        throw 'Username ${liveClosed.username} has already been reused.';
      }

      if (existingIndexSnap.exists &&
          (existingIndexSnap.data()!['status'] ?? 'Active') == 'Active') {
        throw 'Username $reusedUsername is currently active and cannot be reused.';
      }

      // Generate a brand-new unique internal Member ID (never reuse old Member ID)
      final nextNum = (ngoData['nextMemberNumber'] as num?)?.toInt() ?? 1;
      newMemberId = nextNum.toString().padLeft(4, '0');
      tx.update(ngoRef, {'nextMemberNumber': nextNum + 1});

      final oldUid = oldUserSnap != null && oldUserSnap.exists
          ? (oldUserSnap.data()!['uid'] ?? '').toString()
          : (existingIndexSnap.exists
                ? (existingIndexSnap.data()!['uid'] ?? '').toString()
                : '');
      if (oldUid.isNotEmpty && oldUid != newUid) {
        tx.delete(_db.collection('UsersByUid').doc(oldUid));
      }

      final newUserRef = ngoRef.collection('Users').doc(newMemberId);
      tx.set(newUserRef, {
        'memberId': newMemberId,
        'userDocId': newMemberId,
        'usesMemberId': true,
        'username': reusedUsername,
        'uid': newUid,
        'ngoId': ngoId,
        'anjumanName': anjumanName,
        'name': fullName.trim(),
        'role': 'member',
        'contactNumber': contactNumber.trim(),
        'alternateMobile': alternateMobile.trim(),
        'email': email.trim(),
        'referenceMemberName': referenceMemberName.trim(),
        'gender': gender,
        'dob': dob.trim(),
        'city': city.trim(),
        'state': state.trim(),
        'address': address.trim(),
        'status': 'Active',
        'mustChangePassword': true,
        'passwordHash': passwordHash,
        'passwordSalt': salt,
        'totalSharesCount': 0,
        'totalShareAmount': 0.0,
        'totalEmiPaid': 0.0,
        'remainingLoanBalance': 0.0,
        'currentLoanStatus': 'None',
        'membershipStartDate': now,
        'reusedFromClosureId': closureId,
        'reusedFromMemberId': liveClosed.memberId,
        'createdAt': now,
      });

      tx.set(indexRef, {
        'username': reusedUsername,
        'memberId': newMemberId,
        'userDocId': newMemberId,
        'usesMemberId': true,
        'uid': newUid,
        'ngoId': ngoId,
        'role': 'member',
        'authEmail': newAuthEmail,
        'status': 'Active',
        'mustChangePassword': true,
        'createdAt': now,
      });

      tx.set(_db.collection('UsersByUid').doc(newUid), {
        'uid': newUid,
        'username': reusedUsername,
        'memberId': newMemberId,
        'userDocId': newMemberId,
        'ngoId': ngoId,
        'role': 'member',
      });

      tx.update(closedRef, {
        'reusedByUsername': reusedUsername,
        'reusedByMemberId': newMemberId,
        'reassignedToName': fullName.trim(),
        'reassignedAt': now,
        'reassignedBy': performedBy,
      });

      tx.set(ngoRef.collection('UsernameHistory').doc(), {
        'username': reusedUsername,
        'memberId': newMemberId,
        'memberName': fullName.trim(),
        'previousMemberId': liveClosed.memberId,
        'previousMemberName': liveClosed.memberName,
        'closureId': closureId,
        'action': 'ReusedReleasedUsername',
        'assignedBy': performedBy,
        'assignedAt': now,
      });

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'ReuseClosedMemberUsername',
        'closureId': closureId,
        'reusedUsername': reusedUsername,
        'previousMemberId': liveClosed.memberId,
        'newMemberId': newMemberId,
        'previousMemberName': liveClosed.memberName,
        'newMemberName': fullName.trim(),
        'performedBy': performedBy,
        'createdAt': now,
      });
    });

    final smsResult = await _smsService.sendCredentials(
      mobileNumber: contactNumber.trim(),
      recipientName: fullName.trim(),
      username: reusedUsername,
      temporaryPassword: tempPassword,
      anjumanName: anjumanName,
      email: email.trim(),
      ngoId: ngoId,
    );

    return {
      'username': reusedUsername,
      'memberId': newMemberId,
      'previousMemberId': closedPre.memberId,
      'temporaryPassword': tempPassword,
      'anjumanName': anjumanName,
      'contactNumber': contactNumber.trim(),
      'previousMemberName': closedPre.memberName,
      'smsResult': smsResult,
    };
  }

  // ===========================================================================
  // MONTHLY SHARE COLLECTION & REVERSALS
  // ===========================================================================

  Future<String> recordSharePayment({
    required String ngoId,
    required String memberUsername,
    required String memberName,
    String memberId = '',
    String userDocId = '',
    required double amount,
    required DateTime monthDate,
    required DateTime paymentDate,
    required String recordedBy,
    String remarks = '',
  }) async {
    if (amount <= 0) throw 'Share amount must be greater than zero.';
    final settings = await getFinancialSettings(ngoId);

    final monthKey = AppFormatters.monthKey(monthDate);
    final monthYear = AppFormatters.monthYearLabel(monthDate);
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final resolvedDoc = await _resolveMemberDoc(
      ngoId,
      userDocId: userDocId,
      memberId: memberId,
      username: memberUsername,
      preferActive: true,
    );
    if (resolvedDoc == null || !resolvedDoc.exists) {
      throw 'Member record not found.';
    }
    final resolvedUser = UserModel.fromDoc(resolvedDoc, ngoId: ngoId);
    final resolvedMemberId = resolvedUser.memberId;

    if (!settings.allowMultipleSharesPerMonth) {
      final existing = await _queryMemberCollectionDocs(
        ngoRef.collection('Shares'),
        memberId: resolvedMemberId,
        username: resolvedUser.username,
      );
      final duplicate = existing.any((d) {
        final data = d.data();
        return (data['status'] ?? 'Paid') == 'Paid' &&
            AppFormatters.matchesMonth(
              data['monthKey']?.toString(),
              data['monthYear']?.toString(),
              monthDate,
            );
      });
      if (duplicate) {
        throw 'Share contribution for $memberUsername in $monthYear is already recorded. Use an adjustment/reversal if a correction is needed.';
      }
    }

    final txRef = AppFormatters.generateTransactionRef('SHR');
    final now = DateTime.now();

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final memberRef = resolvedDoc.reference;
      final memberSnap = await tx.get(memberRef);
      if (!ngoSnap.exists || !memberSnap.exists) {
        throw 'Anjuman or member record not found.';
      }

      final currentBalance = (ngoSnap.data()?['availableBalance'] as num?)?.toDouble() ?? 0;
      final newBalance = currentBalance + amount;

      final currentShares = (memberSnap.data()?['totalSharesCount'] as num?)?.toInt() ?? 0;
      final currentShareAmt = (memberSnap.data()?['totalShareAmount'] as num?)?.toDouble() ?? 0;

      final shareDoc = ngoRef.collection('Shares').doc();
      tx.set(shareDoc, {
        'memberId': resolvedMemberId,
        'memberUsername': resolvedUser.username,
        'memberName': memberName,
        'monthKey': monthKey,
        'monthYear': monthYear,
        'shareAmount': amount,
        'status': 'Paid',
        'paymentDate': paymentDate,
        'paidAt': paymentDate,
        'remarks': remarks.trim(),
        'transactionRef': txRef,
        'recordedBy': recordedBy,
        'createdAt': now,
      });

      tx.set(ngoRef.collection('Ledger').doc(), {
        'type': 'Share In',
        'amount': amount,
        'principalAmount': 0.0,
        'interestAmount': 0.0,
        'feeAmount': 0.0,
        'memberId': resolvedMemberId,
        'memberUsername': resolvedUser.username,
        'memberName': memberName,
        'monthKey': monthKey,
        'monthYear': monthYear,
        'transactionRef': txRef,
        'status': 'Active',
        'remarks': remarks.trim(),
        'recordedBy': recordedBy,
        'balanceAfter': newBalance,
        'paymentDate': paymentDate,
        'createdAt': now,
      });

      tx.update(memberRef, {
        'totalSharesCount': currentShares + 1,
        'totalShareAmount': currentShareAmt + amount,
      });

      tx.update(ngoRef, {'availableBalance': newBalance});

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'RecordSharePayment',
        'transactionRef': txRef,
        'memberId': resolvedMemberId,
        'memberUsername': resolvedUser.username,
        'amount': amount,
        'monthKey': monthKey,
        'performedBy': recordedBy,
        'createdAt': now,
      });
    });

    return txRef;
  }

  // ===========================================================================
  // MONTHLY EMI COLLECTION (WITH PRINCIPAL / INTEREST / FEE SPLIT)
  // ===========================================================================

  Future<String> recordEmiPayment({
    required String ngoId,
    required String loanId,
    required String memberUsername,
    required String memberName,
    String memberId = '',
    String userDocId = '',
    required double totalReceived,
    double feeAmount = 0,
    required DateTime monthDate,
    required DateTime paymentDate,
    required String recordedBy,
    String remarks = '',
  }) async {
    if (totalReceived <= 0) throw 'EMI amount must be greater than zero.';
    final settings = await getFinancialSettings(ngoId);
    final monthKey = AppFormatters.monthKey(monthDate);
    final monthYear = AppFormatters.monthYearLabel(monthDate);
    final ngoRef = _db.collection('NGOs').doc(ngoId);

    if (!settings.allowMultipleEmiPerMonth) {
      final existing = await ngoRef
          .collection('LoanPayments')
          .where('loanId', isEqualTo: loanId)
          .get();
      final duplicate = existing.docs.any((d) {
        final data = d.data();
        return (data['status'] ?? 'Paid') == 'Paid' &&
            AppFormatters.matchesMonth(
              data['monthKey']?.toString(),
              data['monthYear']?.toString(),
              monthDate,
            );
      });
      if (duplicate) {
        throw 'EMI payment for $monthYear is already recorded for this loan.';
      }
    }

    final loanPreSnap = await ngoRef.collection('Loans').doc(loanId).get();
    final loanMemberId =
        (loanPreSnap.data()?['memberId'] ?? memberId).toString().trim();
    final resolvedDoc = await _resolveMemberDoc(
      ngoId,
      userDocId: userDocId,
      memberId: loanMemberId,
      username: memberUsername,
      preferActive: true,
    );
    if (resolvedDoc == null || !resolvedDoc.exists) {
      throw 'Member record not found.';
    }
    final resolvedMemberId = UserModel.extractMemberId(
      resolvedDoc.data()?['memberId'],
      memberUsername,
    );

    final txRef = AppFormatters.generateTransactionRef('EMI');
    final now = DateTime.now();

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final loanRef = ngoRef.collection('Loans').doc(loanId);
      final loanSnap = await tx.get(loanRef);
      final memberRef = resolvedDoc.reference;
      final memberSnap = await tx.get(memberRef);

      if (!ngoSnap.exists || !loanSnap.exists || !memberSnap.exists) {
        throw 'Required loan, member, or Anjuman record not found.';
      }

      final loanData = loanSnap.data()!;
      if (loanData['status'] != 'Active') {
        throw 'EMI can only be collected on Active loans.';
      }

      final remainingPrincipal = (loanData['remainingBalance'] as num).toDouble();
      if (totalReceived - feeAmount > remainingPrincipal + 0.01) {
        throw 'Payment exceeds remaining loan balance (${AppFormatters.currency(remainingPrincipal)}).';
      }

      final breakdown = LoanRules.allocatePayment(
        totalReceived: totalReceived,
        remainingPrincipal: remainingPrincipal,
        feeAmount: feeAmount,
      );

      final newRemainingPrincipal =
          ((remainingPrincipal - breakdown.principalComponent) * 100).roundToDouble() / 100;
      final loanCompleted = newRemainingPrincipal <= 0.01;
      final finalRemaining = loanCompleted ? 0.0 : newRemainingPrincipal;

      // Update EMI schedule: mark all remaining pending installments paid on foreclosure,
      // otherwise mark the matching/next pending installment.
      final rawSchedule = loanData['emiSchedule'];
      List<Map<String, dynamic>>? updatedSchedule;
      if (rawSchedule is List) {
        var marked = false;
        updatedSchedule = rawSchedule.whereType<Map<String, dynamic>>().map((item) {
          final copy = Map<String, dynamic>.from(item);
          if (loanCompleted) {
            if (copy['status'] == 'Pending') copy['status'] = 'Paid';
          } else if (!marked &&
              (copy['monthKey'] == monthKey || copy['status'] == 'Pending')) {
            copy['status'] = 'Paid';
            marked = true;
          }
          return copy;
        }).toList();
      }

      final ngoBalance = (ngoSnap.data()?['availableBalance'] as num?)?.toDouble() ?? 0;
      final newNgoBalance = ngoBalance + breakdown.totalPaid;
      final ngoTotalRemainingLoan =
          (ngoSnap.data()?['totalRemainingLoan'] as num?)?.toDouble() ?? 0;
      final newNgoRemainingLoan =
          (ngoTotalRemainingLoan - breakdown.principalComponent).clamp(0.0, double.infinity);

      final prevPrincipalPaid = (loanData['principalPaid'] as num?)?.toDouble() ?? 0;
      final prevFeePaid = (loanData['feePaid'] as num?)?.toDouble() ?? 0;

      tx.update(loanRef, {
        'remainingBalance': finalRemaining,
        'principalPaid': prevPrincipalPaid + breakdown.principalComponent,
        'interestPaid': 0.0,
        'feePaid': prevFeePaid + breakdown.feeComponent,
        'status': loanCompleted ? 'Completed' : 'Active',
        if (updatedSchedule != null) 'emiSchedule': updatedSchedule,
      });

      tx.set(ngoRef.collection('LoanPayments').doc(), {
        'loanId': loanId,
        'memberId': resolvedMemberId,
        'memberUsername': memberUsername,
        'memberName': memberName,
        'monthKey': monthKey,
        'monthYear': monthYear,
        'emiPaid': breakdown.totalPaid,
        'principalComponent': breakdown.principalComponent,
        'interestComponent': 0.0,
        'feeComponent': breakdown.feeComponent,
        'status': 'Paid',
        'paymentDate': paymentDate,
        'paidAt': paymentDate,
        'remarks': remarks.trim(),
        'transactionRef': txRef,
        'recordedBy': recordedBy,
        'createdAt': now,
      });

      tx.set(ngoRef.collection('Ledger').doc(), {
        'type': 'EMI In',
        'amount': breakdown.totalPaid,
        'principalAmount': breakdown.principalComponent,
        'interestAmount': 0.0,
        'feeAmount': breakdown.feeComponent,
        'memberId': resolvedMemberId,
        'memberUsername': memberUsername,
        'memberName': memberName,
        'monthKey': monthKey,
        'monthYear': monthYear,
        'transactionRef': txRef,
        'status': 'Active',
        'remarks': remarks.trim(),
        'recordedBy': recordedBy,
        'balanceAfter': newNgoBalance,
        'paymentDate': paymentDate,
        'createdAt': now,
      });

      final prevMemberEmi = (memberSnap.data()?['totalEmiPaid'] as num?)?.toDouble() ?? 0;
      final prevMemberLoanBal =
          (memberSnap.data()?['remainingLoanBalance'] as num?)?.toDouble() ?? remainingPrincipal;
      final newMemberLoanBal =
          (prevMemberLoanBal - breakdown.principalComponent).clamp(0.0, double.infinity);

      tx.update(memberRef, {
        'totalEmiPaid': prevMemberEmi + breakdown.totalPaid,
        'remainingLoanBalance': loanCompleted ? 0.0 : newMemberLoanBal,
        'currentLoanStatus': loanCompleted ? 'Completed' : 'Active',
      });

      tx.update(ngoRef, {
        'availableBalance': newNgoBalance,
        'totalRemainingLoan': newNgoRemainingLoan,
      });

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'RecordEmiPayment',
        'loanId': loanId,
        'transactionRef': txRef,
        'memberId': resolvedMemberId,
        'memberUsername': memberUsername,
        'totalPaid': breakdown.totalPaid,
        'principalComponent': breakdown.principalComponent,
        'feeComponent': breakdown.feeComponent,
        'performedBy': recordedBy,
        'createdAt': now,
      });
    });

    return txRef;
  }

  /// Authorised adjustment / reversal instead of silently overwriting financial entries.
  Future<void> reverseShareTransaction({
    required String ngoId,
    required String shareDocId,
    required String reason,
    required String reversedBy,
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final shareRef = ngoRef.collection('Shares').doc(shareDocId);
    final sharePreSnap = await shareRef.get();
    if (!sharePreSnap.exists) throw 'Record not found.';
    final preData = sharePreSnap.data()!;
    final preMemberId = (preData['memberId'] ?? '').toString();
    final preMemberUsername = (preData['memberUsername'] ?? '').toString();
    final resolvedDoc = await _resolveMemberDoc(
      ngoId,
      memberId: preMemberId,
      username: preMemberUsername,
      preferActive: true,
    );
    final memberRef = resolvedDoc?.reference ?? ngoRef.collection('Users').doc(preMemberUsername);

    final now = DateTime.now();
    final txRef = AppFormatters.generateTransactionRef('REV');

    await _db.runTransaction((tx) async {
      final shareSnap = await tx.get(shareRef);
      final ngoSnap = await tx.get(ngoRef);
      if (!shareSnap.exists || !ngoSnap.exists) throw 'Record not found.';
      final data = shareSnap.data()!;
      if (data['status'] == 'Reversed') throw 'Transaction already reversed.';

      final amount = (data['shareAmount'] as num).toDouble();
      final memberUsername = data['memberUsername'].toString();
      final targetMemberId = (data['memberId'] ?? preMemberId).toString();
      final memberSnap = await tx.get(memberRef);

      final currentBalance = (ngoSnap.data()?['availableBalance'] as num?)?.toDouble() ?? 0;
      final newBalance = currentBalance - amount;

      tx.update(shareRef, {
        'status': 'Reversed',
        'reversedAt': now,
        'reversedBy': reversedBy,
        'reversalReason': reason.trim(),
      });

      if (memberSnap.exists) {
        final cnt = (memberSnap.data()?['totalSharesCount'] as num?)?.toInt() ?? 0;
        final amt = (memberSnap.data()?['totalShareAmount'] as num?)?.toDouble() ?? 0;
        tx.update(memberRef, {
          'totalSharesCount': (cnt - 1).clamp(0, 1000000),
          'totalShareAmount': (amt - amount).clamp(0.0, double.infinity),
        });
      }

      tx.update(ngoRef, {'availableBalance': newBalance});

      tx.set(ngoRef.collection('Ledger').doc(), {
        'type': 'Reversal',
        'amount': -amount,
        'principalAmount': 0.0,
        'interestAmount': 0.0,
        'feeAmount': 0.0,
        'memberId': targetMemberId,
        'memberUsername': memberUsername,
        'memberName': (data['memberName'] ?? memberUsername).toString(),
        'monthKey': (data['monthKey'] ?? '').toString(),
        'monthYear': (data['monthYear'] ?? '').toString(),
        'transactionRef': txRef,
        'status': 'Active',
        'remarks': 'Reversal of ${data['transactionRef'] ?? shareDocId}: $reason',
        'recordedBy': reversedBy,
        'balanceAfter': newBalance,
        'paymentDate': now,
        'createdAt': now,
      });

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'ReverseShare',
        'targetDocId': shareDocId,
        'memberId': targetMemberId,
        'reason': reason,
        'performedBy': reversedBy,
        'createdAt': now,
      });
    });
  }

  // ===========================================================================
  // LOAN ELIGIBILITY, APPLICATION & TRANSACTIONAL APPROVAL
  // ===========================================================================

  Future<LoanEligibilityResult> evaluateMemberLoanEligibility({
    required String ngoId,
    required String username,
    String memberId = '',
    String userDocId = '',
    double? requestedAmount,
  }) async {
    final settings = await getFinancialSettings(ngoId);
    final availableBalance = await getFundBalance(ngoId);
    final member = await getMember(
      ngoId,
      username,
      userDocId: userDocId,
      memberId: memberId,
    );
    final resolvedMemberId = member?.memberId ?? memberId;
    final usesMemberId = (member?.usesMemberId ?? false) && resolvedMemberId.isNotEmpty;
    final loansCol = _db.collection('NGOs').doc(ngoId).collection('Loans');
    final loansSnap = usesMemberId
        ? await loansCol.where('memberId', isEqualTo: resolvedMemberId).get()
        : await loansCol.where('memberUsername', isEqualTo: username).get();

    int activeCount = 0;
    int pendingCount = 0;
    for (final d in loansSnap.docs) {
      final data = d.data();
      if (!_matchesMemberData(data, memberId: resolvedMemberId, username: username)) {
        continue;
      }
      final st = (data['status'] ?? '').toString();
      if (st == 'Active') activeCount++;
      if (st == 'Pending') pendingCount++;
    }

    return LoanRules.checkEligibility(
      settings: settings,
      anjumanAvailableBalance: availableBalance,
      memberActiveLoanCount: activeCount,
      memberPendingLoanCount: pendingCount,
      memberSharesCount: member?.totalSharesCount ?? 0,
      requestedAmount: requestedAmount,
    );
  }

  Future<String> requestLoan({
    required String ngoId,
    required String memberUsername,
    required String memberName,
    String memberId = '',
    String userDocId = '',
    required double amount,
    required int tenureMonths,
    String purpose = '',
  }) async {
    if (tenureMonths <= 0) throw 'Loan tenure must be at least 1 month.';
    final member = await getMember(
      ngoId,
      memberUsername,
      userDocId: userDocId,
      memberId: memberId,
    );
    if (member == null) throw 'Member record not found.';
    final resolvedMemberId = member.memberId;

    final eligibility = await evaluateMemberLoanEligibility(
      ngoId: ngoId,
      username: memberUsername,
      memberId: resolvedMemberId,
      userDocId: member.docId,
      requestedAmount: amount,
    );
    if (!eligibility.eligible) {
      throw eligibility.reasons.join(' ');
    }

    final settings = await getFinancialSettings(ngoId);
    final ngo = await getAnjuman(ngoId);
    final baseEmi = LoanRules.calculateMonthlyEmi(
      principal: amount,
      tenureMonths: tenureMonths,
      settings: settings,
    );

    final now = DateTime.now();
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final loanRef = ngoRef.collection('Loans').doc();

    await _db.runTransaction((tx) async {
      final loansCol = ngoRef.collection('Loans');
      final memberLoans = member.usesMemberId
          ? await loansCol.where('memberId', isEqualTo: resolvedMemberId).get()
          : await loansCol.where('memberUsername', isEqualTo: memberUsername).get();
      final activeOrPending = memberLoans.docs.where((d) {
        final data = d.data();
        if (!_matchesMemberData(data, memberId: resolvedMemberId, username: memberUsername)) {
          return false;
        }
        final s = data['status'];
        return s == 'Active' || s == 'Pending';
      }).length;
      if (activeOrPending >= settings.maxActiveLoansPerMember) {
        throw 'You already have an active or pending loan.';
      }

      tx.set(loanRef, {
        'ngoId': ngoId,
        'anjumanName': ngo?.ngoName ?? ngoId,
        'memberId': resolvedMemberId,
        'memberUsername': memberUsername,
        'memberName': memberName,
        'amount': amount,
        'remainingBalance': amount,
        'tenureMonths': tenureMonths,
        'baseEmi': baseEmi,
        'interestRatePercent': settings.interestRatePercent,
        'emiCalculationMode': settings.emiCalculationMode,
        'principalPaid': 0.0,
        'interestPaid': 0.0,
        'feePaid': 0.0,
        'status': 'Pending',
        'purpose': purpose.trim(),
        'declineReason': '',
        'requestedAt': now,
        'approvedAt': null,
        'disbursedAt': null,
      });

      tx.set(ngoRef.collection('Notifications').doc(), {
        'recipientRole': 'ngo_admin',
        'recipientUsername': ngo?.adminUsername ?? '',
        'title': 'New Loan Request',
        'message':
            '$memberName ($memberUsername) requested ${AppFormatters.currency(amount)} for $tenureMonths months.',
        'loanId': loanRef.id,
        'memberId': resolvedMemberId,
        'isRead': false,
        'createdAt': now,
      });
    });

    return loanRef.id;
  }

  Future<void> approveAndDisburseLoan({
    required String ngoId,
    required String loanId,
    required String approvedBy,
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final loanRef = ngoRef.collection('Loans').doc(loanId);
    final settings = await getFinancialSettings(ngoId);
    final computedBalance = await getFundBalance(ngoId);
    final loanPreSnap = await loanRef.get();
    if (!loanPreSnap.exists) throw 'Loan not found.';
    final preData = loanPreSnap.data()!;
    final preMemberId = (preData['memberId'] ?? '').toString().trim();
    final preUsername = (preData['memberUsername'] ?? '').toString();
    final resolvedDoc = await _resolveMemberDoc(
      ngoId,
      memberId: preMemberId,
      username: preUsername,
      preferActive: true,
    );
    final memberRef = resolvedDoc?.reference ?? ngoRef.collection('Users').doc(preUsername);

    final now = DateTime.now();
    final txRef = AppFormatters.generateTransactionRef('LN');

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final loanSnap = await tx.get(loanRef);
      final memberSnap = await tx.get(memberRef);
      if (!ngoSnap.exists || !loanSnap.exists) throw 'Loan or Anjuman not found.';

      final loanData = loanSnap.data()!;
      if (loanData['status'] != 'Pending') {
        throw 'Only Pending loan requests can be approved.';
      }

      final amount = (loanData['amount'] as num).toDouble();
      final tenure = (loanData['tenureMonths'] as num).toInt();
      final memberUsername = loanData['memberUsername'].toString();
      final resolvedMemberId = (loanData['memberId'] ?? '').toString().trim().isNotEmpty
          ? loanData['memberId'].toString().trim()
          : (memberSnap.exists
                ? UserModel.extractMemberId(memberSnap.data()!['memberId'], memberUsername)
                : preMemberId);
      final memberName = (loanData['memberName'] ?? memberUsername).toString();

      final currentBalance = computedBalance;
      if (settings.requireSufficientAnjumanBalance && amount > currentBalance) {
        throw 'Insufficient available balance (${AppFormatters.currency(currentBalance)}) to disburse ${AppFormatters.currency(amount)}.';
      }

      final schedule = LoanRules.generateSchedule(
        principal: amount,
        tenureMonths: tenure,
        settings: settings,
        startDate: now,
      );

      final newBalance = currentBalance - amount;
      final prevRemainingLoan =
          (ngoSnap.data()?['totalRemainingLoan'] as num?)?.toDouble() ?? 0;

      tx.update(loanRef, {
        'status': 'Active',
        if (resolvedMemberId.isNotEmpty) 'memberId': resolvedMemberId,
        'approvedAt': now,
        'disbursedAt': now,
        'approvedBy': approvedBy,
        'emiSchedule': schedule.map((e) => e.toMap()).toList(),
      });

      if (memberSnap.exists) {
        final prevMemLoan =
            (memberSnap.data()?['remainingLoanBalance'] as num?)?.toDouble() ?? 0;
        tx.update(memberRef, {
          'remainingLoanBalance': prevMemLoan + amount,
          'currentLoanStatus': 'Active',
        });
      }

      tx.update(ngoRef, {
        'availableBalance': newBalance,
        'totalRemainingLoan': prevRemainingLoan + amount,
      });

      tx.set(ngoRef.collection('Ledger').doc(), {
        'type': 'Loan Out',
        'amount': -amount,
        'principalAmount': amount,
        'interestAmount': 0.0,
        'feeAmount': 0.0,
        'memberId': resolvedMemberId,
        'memberUsername': memberUsername,
        'memberName': memberName,
        'monthKey': AppFormatters.monthKey(now),
        'monthYear': AppFormatters.monthYearLabel(now),
        'transactionRef': txRef,
        'status': 'Active',
        'remarks': 'Loan approved & disbursed ($tenure months)',
        'recordedBy': approvedBy,
        'balanceAfter': newBalance,
        'paymentDate': now,
        'createdAt': now,
      });

      tx.set(ngoRef.collection('Notifications').doc(), {
        'recipientRole': 'member',
        'recipientMemberId': resolvedMemberId,
        'recipientUsername': memberUsername,
        'title': 'Loan Approved',
        'message':
            'Your loan of ${AppFormatters.currency(amount)} has been approved and disbursed.',
        'loanId': loanId,
        'isRead': false,
        'createdAt': now,
      });

      tx.set(ngoRef.collection('AuditLogs').doc(), {
        'action': 'ApproveLoan',
        'loanId': loanId,
        'memberId': resolvedMemberId,
        'amount': amount,
        'transactionRef': txRef,
        'performedBy': approvedBy,
        'createdAt': now,
      });
    });
  }

  Future<void> declineLoan({
    required String ngoId,
    required String loanId,
    required String declinedBy,
    String reason = '',
  }) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final loanRef = ngoRef.collection('Loans').doc(loanId);
    final now = DateTime.now();

    await _db.runTransaction((tx) async {
      final loanSnap = await tx.get(loanRef);
      if (!loanSnap.exists) throw 'Loan not found.';
      if (loanSnap.data()?['status'] != 'Pending') {
        throw 'Only Pending loan requests can be declined.';
      }
      final memberUsername = loanSnap.data()!['memberUsername'].toString();
      final memberId = (loanSnap.data()!['memberId'] ?? '').toString();
      final amount = (loanSnap.data()!['amount'] as num).toDouble();

      tx.update(loanRef, {
        'status': 'Declined',
        'declineReason': reason.trim(),
        'declinedAt': now,
        'declinedBy': declinedBy,
      });

      tx.set(ngoRef.collection('Notifications').doc(), {
        'recipientRole': 'member',
        'recipientMemberId': memberId,
        'recipientUsername': memberUsername,
        'title': 'Loan Declined',
        'message': reason.trim().isNotEmpty
            ? 'Your loan request for ${AppFormatters.currency(amount)} was declined: $reason'
            : 'Your loan request for ${AppFormatters.currency(amount)} was declined.',
        'loanId': loanId,
        'isRead': false,
        'createdAt': now,
      });
    });
  }

  Stream<List<LoanModel>> streamLoans(
    String ngoId, {
    String? status,
    String? memberUsername,
    String? memberId,
    bool usesMemberId = false,
  }) {
    Query query = _db.collection('NGOs').doc(ngoId).collection('Loans');
    final cleanMemId = memberId?.trim() ?? '';
    final cleanUname = memberUsername?.trim() ?? '';
    if (usesMemberId && cleanMemId.isNotEmpty) {
      query = query.where('memberId', isEqualTo: cleanMemId);
    } else if (cleanUname.isNotEmpty) {
      query = query.where('memberUsername', isEqualTo: cleanUname);
    } else if (cleanMemId.isNotEmpty) {
      query = query.where('memberId', isEqualTo: cleanMemId);
    }
    if (status != null && status.isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }
    return query.snapshots().map((snap) {
      final list = snap.docs
          .map((d) => LoanModel.fromDoc(d, ngoId: ngoId))
          .where((l) {
            if (cleanMemId.isEmpty && cleanUname.isEmpty) return true;
            return l.matchesMember(memberId: cleanMemId, username: cleanUname);
          })
          .toList();
      list.sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
      return list;
    });
  }

  // ===========================================================================
  // HISTORIES, DASHBOARD SUMMARIES, BALANCES & REPORTS
  // ===========================================================================

  Stream<List<LedgerEntryModel>> streamMemberShares(
    String ngoId,
    String username, {
    String memberId = '',
    bool usesMemberId = false,
  }) {
    final col = _db.collection('NGOs').doc(ngoId).collection('Shares');
    final query = (usesMemberId && memberId.isNotEmpty)
        ? col.where('memberId', isEqualTo: memberId)
        : col.where('memberUsername', isEqualTo: username);
    return query.snapshots().map((snap) {
      final list = snap.docs
          .where((d) => _matchesMemberData(
                d.data(),
                memberId: memberId,
                username: username,
              ))
          .map((d) {
            final data = d.data();
            return LedgerEntryModel(
              id: d.id,
              type: 'Share In',
              amount: (data['shareAmount'] as num?)?.toDouble() ?? 0,
              principalAmount: 0,
              interestAmount: 0,
              feeAmount: 0,
              memberId: (data['memberId'] ?? '').toString(),
              memberUsername: (data['memberUsername'] ?? username).toString(),
              memberName: (data['memberName'] ?? username).toString(),
              monthKey: (data['monthKey'] ?? '').toString(),
              monthYear: (data['monthYear'] ?? '').toString(),
              transactionRef: (data['transactionRef'] ?? d.id).toString(),
              status: (data['status'] ?? 'Paid').toString(),
              remarks: (data['remarks'] ?? '').toString(),
              recordedBy: (data['recordedBy'] ?? '').toString(),
              paymentDate: parseFirestoreDate(data['paymentDate'] ?? data['paidAt']),
              createdAt: parseFirestoreDate(data['createdAt'] ?? data['paidAt']),
            );
          })
          .toList();
      list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      return list;
    });
  }

  Stream<List<LedgerEntryModel>> streamMemberLoanPayments(
    String ngoId,
    String username, {
    String memberId = '',
    bool usesMemberId = false,
  }) {
    final col = _db.collection('NGOs').doc(ngoId).collection('LoanPayments');
    final query = (usesMemberId && memberId.isNotEmpty)
        ? col.where('memberId', isEqualTo: memberId)
        : col.where('memberUsername', isEqualTo: username);
    return query.snapshots().map((snap) {
      final list = snap.docs
          .where((d) => _matchesMemberData(
                d.data(),
                memberId: memberId,
                username: username,
              ))
          .map((d) {
            final data = d.data();
            return LedgerEntryModel(
              id: d.id,
              type: 'EMI In',
              amount: (data['emiPaid'] as num?)?.toDouble() ?? 0,
              principalAmount: (data['principalComponent'] as num?)?.toDouble() ??
                  (data['emiPaid'] as num?)?.toDouble() ??
                  0,
              interestAmount: (data['interestComponent'] as num?)?.toDouble() ?? 0,
              feeAmount: (data['feeComponent'] as num?)?.toDouble() ?? 0,
              memberId: (data['memberId'] ?? '').toString(),
              memberUsername: (data['memberUsername'] ?? username).toString(),
              memberName: (data['memberName'] ?? username).toString(),
              monthKey: (data['monthKey'] ?? '').toString(),
              monthYear: (data['monthYear'] ?? '').toString(),
              transactionRef: (data['transactionRef'] ?? d.id).toString(),
              status: (data['status'] ?? 'Paid').toString(),
              remarks: (data['remarks'] ?? '').toString(),
              recordedBy: (data['recordedBy'] ?? '').toString(),
              paymentDate: parseFirestoreDate(data['paymentDate'] ?? data['paidAt']),
              createdAt: parseFirestoreDate(data['createdAt'] ?? data['paidAt']),
            );
          })
          .toList();
      list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      return list;
    });
  }

  Stream<List<LedgerEntryModel>> streamLedger(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Ledger')
        .snapshots()
        .map((snap) {
          final list = snap.docs.map(LedgerEntryModel.fromDoc).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  /// Authoritative fund balance derived from actual database collections
  /// without double-counting.
  Future<double> getFundBalance(String ngoId) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final shares = await ngoRef.collection('Shares').get();
    final payments = await ngoRef.collection('LoanPayments').get();
    final loans = await ngoRef
        .collection('Loans')
        .where('status', whereIn: ['Active', 'Completed'])
        .get();

    double totalIn = 0;
    for (final d in shares.docs) {
      if ((d.data()['status'] ?? 'Paid') != 'Reversed') {
        totalIn += (d.data()['shareAmount'] as num?)?.toDouble() ?? 0;
      }
    }
    for (final d in payments.docs) {
      if ((d.data()['status'] ?? 'Paid') != 'Reversed') {
        totalIn += (d.data()['emiPaid'] as num?)?.toDouble() ?? 0;
      }
    }
    double totalOut = 0;
    for (final d in loans.docs) {
      totalOut += (d.data()['amount'] as num?)?.toDouble() ?? 0;
    }
    final ledgerAdjSnap = await ngoRef
        .collection('Ledger')
        .where('type', whereIn: _ledgerFundAdjustmentTypes)
        .get();
    double netLedgerAdj = 0;
    for (final d in ledgerAdjSnap.docs) {
      netLedgerAdj += (d.data()['amount'] as num?)?.toDouble() ?? 0;
    }
    return ((totalIn - totalOut + netLedgerAdj) * 100).roundToDouble() / 100;
  }

  Future<Map<String, dynamic>> getAdminMonthlyDashboard(
    String ngoId,
    DateTime monthDate,
  ) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final sharesSnap = await ngoRef.collection('Shares').get();
    final paymentsSnap = await ngoRef.collection('LoanPayments').get();
    final loansSnap = await ngoRef.collection('Loans').get();
    final ledgerAdjSnap = await ngoRef
        .collection('Ledger')
        .where('type', whereIn: _ledgerFundAdjustmentTypes)
        .get();

    double totalSharesIn = 0;
    double monthSharesIn = 0;
    final paidShareMembers = <String>{};

    for (final d in sharesSnap.docs) {
      final data = d.data();
      if ((data['status'] ?? 'Paid') == 'Reversed') continue;
      final amt = (data['shareAmount'] as num?)?.toDouble() ?? 0;
      totalSharesIn += amt;
      if (AppFormatters.matchesMonth(
        data['monthKey']?.toString(),
        data['monthYear']?.toString(),
        monthDate,
      )) {
        monthSharesIn += amt;
        paidShareMembers.add(data['memberUsername'].toString());
      }
    }

    double totalEmiIn = 0;
    double monthEmiIn = 0;
    for (final d in paymentsSnap.docs) {
      final data = d.data();
      if ((data['status'] ?? 'Paid') == 'Reversed') continue;
      final amt = (data['emiPaid'] as num?)?.toDouble() ?? 0;
      totalEmiIn += amt;
      if (AppFormatters.matchesMonth(
        data['monthKey']?.toString(),
        data['monthYear']?.toString(),
        monthDate,
      )) {
        monthEmiIn += amt;
      }
    }

    double totalDisbursed = 0;
    double totalRemainingLoan = 0;
    double monthLoansGiven = 0;
    int pendingLoanCount = 0;

    for (final d in loansSnap.docs) {
      final data = d.data();
      final status = (data['status'] ?? '').toString();
      if (status == 'Pending') pendingLoanCount++;
      if (status == 'Active' || status == 'Completed') {
        final amt = (data['amount'] as num?)?.toDouble() ?? 0;
        totalDisbursed += amt;
        if (status == 'Active') {
          totalRemainingLoan += (data['remainingBalance'] as num?)?.toDouble() ?? 0;
        }
        final disbursedDate = parseFirestoreDate(
          data['disbursedAt'] ?? data['approvedAt'] ?? data['requestedAt'],
        );
        if (disbursedDate.year == monthDate.year &&
            disbursedDate.month == monthDate.month) {
          monthLoansGiven += amt;
        }
      }
    }

    double netLedgerAdj = 0;
    for (final d in ledgerAdjSnap.docs) {
      netLedgerAdj += (d.data()['amount'] as num?)?.toDouble() ?? 0;
    }

    final availableBalance =
        ((totalSharesIn + totalEmiIn - totalDisbursed + netLedgerAdj) * 100)
            .roundToDouble() /
        100;

    // Keep cached summary fields synchronized on NGO doc
    await ngoRef.update({
      'availableBalance': availableBalance,
      'totalRemainingLoan': totalRemainingLoan,
    });

    return {
      'availableBalance': availableBalance,
      'totalRemainingLoan': totalRemainingLoan,
      'monthLoansGiven': monthLoansGiven,
      'monthEmiReceived': monthEmiIn,
      'monthSharesReceived': monthSharesIn,
      'monthMembersPaidShare': paidShareMembers.length,
      'pendingLoanCount': pendingLoanCount,
    };
  }

  Future<Map<String, dynamic>> getMemberMonthlySummary(
    String ngoId,
    String username,
    DateTime monthDate, {
    String memberId = '',
    String userDocId = '',
  }) async {
    final settings = await getFinancialSettings(ngoId);
    final member = await getMember(
      ngoId,
      username,
      userDocId: userDocId,
      memberId: memberId,
    );
    final resolvedMemberId = member?.memberId ?? memberId;
    final usesMemberId =
        (member?.usesMemberId ?? false) && resolvedMemberId.isNotEmpty;

    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final sharesSnap = usesMemberId
        ? await ngoRef
            .collection('Shares')
            .where('memberId', isEqualTo: resolvedMemberId)
            .get()
        : await ngoRef
            .collection('Shares')
            .where('memberUsername', isEqualTo: username)
            .get();
    final paymentsSnap = usesMemberId
        ? await ngoRef
            .collection('LoanPayments')
            .where('memberId', isEqualTo: resolvedMemberId)
            .get()
        : await ngoRef
            .collection('LoanPayments')
            .where('memberUsername', isEqualTo: username)
            .get();
    final loansSnap = usesMemberId
        ? await ngoRef
            .collection('Loans')
            .where('memberId', isEqualTo: resolvedMemberId)
            .get()
        : await ngoRef
            .collection('Loans')
            .where('memberUsername', isEqualTo: username)
            .get();

    int totalSharesCount = 0;
    double totalShareAmount = 0;
    double monthShareAmount = 0;
    final shareEntries = <LedgerEntryModel>[];

    for (final d in sharesSnap.docs) {
      final data = d.data();
      if (!_matchesMemberData(data, memberId: resolvedMemberId, username: username)) {
        continue;
      }
      final status = (data['status'] ?? 'Paid').toString();
      if (status == 'Reversed') continue;
      final amt = (data['shareAmount'] as num?)?.toDouble() ?? 0;
      final paidAt = parseFirestoreDate(data['paymentDate'] ?? data['paidAt']);
      totalSharesCount++;
      totalShareAmount += amt;
      if (AppFormatters.matchesMonth(
        data['monthKey']?.toString(),
        data['monthYear']?.toString(),
        monthDate,
      )) {
        monthShareAmount += amt;
      }
      shareEntries.add(
        LedgerEntryModel(
          id: d.id,
          type: 'Share In',
          amount: amt,
          principalAmount: 0,
          interestAmount: 0,
          feeAmount: 0,
          memberId: (data['memberId'] ?? resolvedMemberId).toString(),
          memberUsername: username,
          memberName: (data['memberName'] ?? username).toString(),
          monthKey: (data['monthKey'] ?? '').toString(),
          monthYear: (data['monthYear'] ?? '').toString(),
          transactionRef: (data['transactionRef'] ?? d.id).toString(),
          status: status,
          remarks: (data['remarks'] ?? '').toString(),
          recordedBy: (data['recordedBy'] ?? '').toString(),
          paymentDate: paidAt,
          createdAt: paidAt,
        ),
      );
    }

    double totalEmiPaid = 0;
    double monthEmiPaid = 0;
    for (final d in paymentsSnap.docs) {
      final data = d.data();
      if (!_matchesMemberData(data, memberId: resolvedMemberId, username: username)) {
        continue;
      }
      if ((data['status'] ?? 'Paid') == 'Reversed') continue;
      final amt = (data['emiPaid'] as num?)?.toDouble() ?? 0;
      totalEmiPaid += amt;
      if (AppFormatters.matchesMonth(
        data['monthKey']?.toString(),
        data['monthYear']?.toString(),
        monthDate,
      )) {
        monthEmiPaid += amt;
      }
    }

    double remainingLoanBalance = 0;
    int activeLoans = 0;
    int pendingLoans = 0;
    LoanModel? firstActiveLoan;
    for (final d in loansSnap.docs) {
      final data = d.data();
      if (!_matchesMemberData(data, memberId: resolvedMemberId, username: username)) {
        continue;
      }
      final st = (data['status'] ?? '').toString();
      if (st == 'Active') {
        activeLoans++;
        remainingLoanBalance += (data['remainingBalance'] as num?)?.toDouble() ?? 0;
        firstActiveLoan ??= LoanModel.fromDoc(d, ngoId: ngoId);
      } else if (st == 'Pending') {
        pendingLoans++;
      }
    }

    final shareDue = LoanRules.calculateShareDue(
      memberJoinedAt: member?.createdAt ?? monthDate,
      targetMonth: monthDate,
      settings: settings,
      shareEntries: shareEntries,
    );
    final emiDue = LoanRules.calculateEmiDue(
      activeLoan: firstActiveLoan,
      targetMonth: monthDate,
    );

    return {
      'totalSharesCount': totalSharesCount,
      'totalShareAmount': totalShareAmount,
      'monthShareAmount': monthShareAmount,
      'totalEmiPaid': totalEmiPaid,
      'monthEmiPaid': monthEmiPaid,
      'remainingLoanBalance': remainingLoanBalance,
      'activeLoanCount': activeLoans,
      'pendingLoanCount': pendingLoans,
      'shareDue': shareDue,
      'emiDue': emiDue,
      'defaultShareAmount': settings.defaultShareAmount,
    };
  }

  /// Computes cumulative share dues (arrears + current month) for every active member of an Anjuman,
  /// keyed by permanent internal Member ID so reused usernames never inherit old dues.
  Future<Map<String, ShareDueSummary>> getAnjumanShareDues(
    String ngoId,
    DateTime monthDate,
  ) async {
    final settings = await getFinancialSettings(ngoId);
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final membersSnap = await ngoRef
        .collection('Users')
        .where('role', isEqualTo: 'member')
        .get();
    final sharesSnap = await ngoRef.collection('Shares').get();

    final sharesByMemberId = <String, List<LedgerEntryModel>>{};
    for (final d in sharesSnap.docs) {
      final data = d.data();
      final status = (data['status'] ?? 'Paid').toString();
      if (status == 'Reversed') continue;
      final uname = (data['memberUsername'] ?? '').toString();
      final memId = UserModel.extractMemberId(data['memberId'], uname);
      final paidAt = parseFirestoreDate(data['paymentDate'] ?? data['paidAt']);
      sharesByMemberId.putIfAbsent(memId, () => []).add(
            LedgerEntryModel(
              id: d.id,
              type: 'Share In',
              amount: (data['shareAmount'] as num?)?.toDouble() ?? 0,
              principalAmount: 0,
              interestAmount: 0,
              feeAmount: 0,
              memberId: memId,
              memberUsername: uname,
              memberName: (data['memberName'] ?? uname).toString(),
              monthKey: (data['monthKey'] ?? '').toString(),
              monthYear: (data['monthYear'] ?? '').toString(),
              transactionRef: (data['transactionRef'] ?? d.id).toString(),
              status: status,
              remarks: '',
              recordedBy: '',
              paymentDate: paidAt,
              createdAt: paidAt,
            ),
          );
    }

    final result = <String, ShareDueSummary>{};
    for (final mDoc in membersSnap.docs) {
      final m = UserModel.fromDoc(mDoc, ngoId: ngoId);
      if (m.status == 'Closed') continue;
      result[m.memberId] = LoanRules.calculateShareDue(
        memberJoinedAt: m.createdAt,
        targetMonth: monthDate,
        settings: settings,
        shareEntries: sharesByMemberId[m.memberId] ?? const [],
      );
    }
    return result;
  }

  Future<List<UserModel>> getDefaulters(String ngoId, DateTime monthDate) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final membersSnap = await ngoRef
        .collection('Users')
        .where('role', isEqualTo: 'member')
        .get();
    final sharesSnap = await ngoRef.collection('Shares').get();

    final paidMemberIds = <String>{};
    for (final d in sharesSnap.docs) {
      final data = d.data();
      if ((data['status'] ?? 'Paid') == 'Paid' &&
          AppFormatters.matchesMonth(
            data['monthKey']?.toString(),
            data['monthYear']?.toString(),
            monthDate,
          )) {
        final uname = (data['memberUsername'] ?? '').toString();
        paidMemberIds.add(UserModel.extractMemberId(data['memberId'], uname));
      }
    }

    return membersSnap.docs
        .map((d) => UserModel.fromDoc(d, ngoId: ngoId))
        .where((m) => m.status != 'Closed' && !paidMemberIds.contains(m.memberId))
        .toList();
  }

  Stream<List<Map<String, dynamic>>> streamNotifications(
    String ngoId, {
    String? recipientRole,
    String? recipientUsername,
    String? recipientMemberId,
    bool usesMemberId = false,
  }) {
    Query query = _db.collection('NGOs').doc(ngoId).collection('Notifications');
    if (recipientRole != null) {
      query = query.where('recipientRole', isEqualTo: recipientRole);
    }
    final cleanMemId = recipientMemberId?.trim() ?? '';
    final cleanUname = recipientUsername?.trim() ?? '';
    if (usesMemberId && cleanMemId.isNotEmpty) {
      query = query.where('recipientMemberId', isEqualTo: cleanMemId);
    } else if (cleanUname.isNotEmpty) {
      query = query.where('recipientUsername', isEqualTo: cleanUname);
    }
    return query.snapshots().map((snap) {
      final list = snap.docs
          .where((d) {
            if (cleanMemId.isEmpty) return true;
            final data = (d.data() as Map<String, dynamic>?) ?? {};
            final recMemId = (data['recipientMemberId'] ?? '').toString().trim();
            if (recMemId.isNotEmpty) return recMemId == cleanMemId;
            return (data['recipientUsername'] ?? '').toString() == cleanUname;
          })
          .map((d) {
            final m = Map<String, dynamic>.from(d.data() as Map<String, dynamic>);
            m['id'] = d.id;
            return m;
          })
          .toList();
      list.sort((a, b) => parseFirestoreDate(b['createdAt'])
          .compareTo(parseFirestoreDate(a['createdAt'])));
      return list;
    });
  }

  // ===========================================================================
  // SUPER ADMIN MANAGEMENT & LEGACY DATA MIGRATION
  // ===========================================================================

  Stream<List<Map<String, dynamic>>> streamAllUserIndex() {
    return _db.collection('UserIndex').snapshots().map((snap) {
      final list = snap.docs.map((d) {
        final m = Map<String, dynamic>.from(d.data());
        m['id'] = d.id;
        return m;
      }).toList();
      list.sort((a, b) =>
          (a['username'] ?? '').toString().compareTo((b['username'] ?? '').toString()));
      return list;
    });
  }

  Future<void> toggleAnjumanStatus({
    required String ngoId,
    required String newStatus,
    required String updatedBy,
  }) async {
    final enabled = newStatus == 'Active' || newStatus == 'Approved';
    await setAnjumanEnabled(ngoId: ngoId, enabled: enabled, updatedBy: updatedBy);
  }

  Future<void> setAnjumanEnabled({
    required String ngoId,
    required bool enabled,
    required String updatedBy,
  }) async {
    await _db.collection('NGOs').doc(ngoId).update({
      'status': enabled ? 'Active' : 'Suspended',
      'isEnabled': enabled,
      'updatedBy': updatedBy,
      'updatedAt': DateTime.now(),
    });
  }

  /// Renews an Anjuman's subscription (Super Admin only).
  /// Preserves remaining days if active, or starts from now if expired.
  Future<DateTime> renewAnjumanSubscription({
    required String ngoId,
    required int amount,
    required String unit,
    required String renewedBy,
  }) async {
    if (amount <= 0) throw 'License duration must be greater than zero.';
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final renewalRef = ngoRef.collection('SubscriptionRenewals').doc();
    final now = DateTime.now();
    late DateTime newExpiry;

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ngoRef);
      if (!snap.exists) throw 'Anjuman not found.';
      final anjuman = AnjumanModel.fromDoc(snap);
      final prevExpiry = anjuman.subscriptionExpiryDate;
      newExpiry = SubscriptionHelper.calculateRenewalExpiry(
        existingExpiry: prevExpiry,
        amount: amount,
        unit: unit,
        now: now,
      );
      final durationLabel = SubscriptionHelper.formatDurationLabel(amount, unit);

      tx.update(ngoRef, {
        'subscriptionStartDate': anjuman.subscriptionStartDate ?? now,
        'subscriptionExpiryDate': newExpiry,
        'licenseDuration': durationLabel,
        'subscriptionStatus': 'Active',
        'lastRenewalDate': now,
        'updatedBy': renewedBy,
        'updatedAt': now,
      });

      tx.set(renewalRef, {
        'previousExpiryDate': prevExpiry,
        'renewalDate': now,
        'durationAdded': durationLabel,
        'newExpiryDate': newExpiry,
        'renewedBy': renewedBy,
        'actionType': 'Renewal',
      });
    });

    return newExpiry;
  }

  Stream<List<SubscriptionRenewalModel>> streamSubscriptionRenewals(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('SubscriptionRenewals')
        .snapshots()
        .map((snap) {
          final list = snap.docs.map(SubscriptionRenewalModel.fromDoc).toList();
          list.sort((a, b) => b.renewalDate.compareTo(a.renewalDate));
          return list;
        });
  }

  Stream<List<UserModel>> streamAllAnjumanUsers(String ngoId) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Users')
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) => UserModel.fromDoc(d, ngoId: ngoId)).toList();
          list.sort((a, b) => a.username.compareTo(b.username));
          return list;
        });
  }

  Future<void> toggleUserStatus({
    required String ngoId,
    required String username,
    required String newStatus,
    required String updatedBy,
  }) async {
    final batch = _db.batch();
    batch.update(_db.collection('UserIndex').doc(username.toLowerCase()), {
      'status': newStatus,
    });
    if (ngoId.isNotEmpty) {
      batch.update(
        _db.collection('NGOs').doc(ngoId).collection('Users').doc(username),
        {'status': newStatus, 'updatedBy': updatedBy},
      );
    }
    await batch.commit();
  }

  /// Non-destructively migrates legacy NGOs & Users (that lack UserIndex or
  /// Settings/financial) into the new Anjuman Management System schema without deleting data.
  Future<int> migrateLegacyData() async {
    int migratedUsers = 0;
    final ngosSnap = await _db.collection('NGOs').get();

    for (final ngoDoc in ngosSnap.docs) {
      final ngoId = ngoDoc.id;
      final ngoData = ngoDoc.data();
      final settingsRef = ngoDoc.reference.collection('Settings').doc('financial');
      if (!(await settingsRef.get()).exists) {
        final legacyShare = (ngoData['shareAmount'] as num?)?.toDouble() ?? 1000.0;
        await settingsRef.set(
          FinancialSettingsModel.defaults(shareAmount: legacyShare).toMap(),
        );
      }

      if (!ngoData.containsKey('abbreviation')) {
        await ngoDoc.reference.update({
          'abbreviation': ngoId.toUpperCase(),
          'adminUsername': ngoData['adminUsername'] ?? '${ngoId}admin',
        });
      }

      final usersSnap = await ngoDoc.reference.collection('Users').get();
      for (final userDoc in usersSnap.docs) {
        final u = userDoc.data();
        final username = (u['username'] ?? userDoc.id).toString();
        final indexRef = _db.collection('UserIndex').doc(username.toLowerCase());
        if (!(await indexRef.get()).exists) {
          final legacyPass = (u['password'] ?? '').toString();
          String uid = (u['uid'] ?? '').toString();
          if (uid.isEmpty && legacyPass.length >= 6) {
            try {
              uid = await _authService.provisionAuthUser(
                username: username,
                password: legacyPass,
              );
            } catch (_) {}
          }
          await indexRef.set({
            'username': username,
            'uid': uid,
            'ngoId': ngoId,
            'role': (u['role'] ?? 'member').toString(),
            'authEmail': AuthService.syntheticAuthEmail(username),
            'status': (u['status'] ?? 'Active').toString(),
            'mustChangePassword': u['mustChangePassword'] == true,
            'createdAt': u['createdAt'] ?? DateTime.now(),
          });
          if (uid.isNotEmpty) {
            await _db.collection('UsersByUid').doc(uid).set({
              'uid': uid,
              'username': username,
              'ngoId': ngoId,
              'role': (u['role'] ?? 'member').toString(),
            });
            await userDoc.reference.update({'uid': uid});
          }
          migratedUsers++;
        }
      }
    }
    return migratedUsers;
  }
}
