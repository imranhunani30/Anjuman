import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/anjuman_model.dart';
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

        memberUsername = UsernameGenerator.formatMemberUsername(abbr, nextNum);
        tx.update(ngoRef, {'nextMemberNumber': nextNum + 1});
      });

      final salt = PasswordSecurity.generateSalt();
      final passwordHash = PasswordSecurity.hashPassword(tempPassword, salt);
      final now = DateTime.now();

      final batch = _db.batch();
      batch.set(ngoRef.collection('Users').doc(memberUsername), {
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
        'createdAt': now,
      });

      batch.set(_db.collection('UserIndex').doc(memberUsername.toLowerCase()), {
        'username': memberUsername,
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
        'ngoId': ngoId,
        'role': 'member',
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
          final list = snap.docs.map((d) => UserModel.fromDoc(d, ngoId: ngoId)).toList();
          list.sort((a, b) => a.username.compareTo(b.username));
          return list;
        });
  }

  Stream<UserModel?> streamMember(String ngoId, String username) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Users')
        .doc(username)
        .snapshots()
        .map((doc) => doc.exists ? UserModel.fromDoc(doc, ngoId: ngoId) : null);
  }

  Future<UserModel?> getMember(String ngoId, String username) async {
    final doc = await _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Users')
        .doc(username)
        .get();
    if (!doc.exists) return null;
    return UserModel.fromDoc(doc, ngoId: ngoId);
  }

  // ===========================================================================
  // MONTHLY SHARE COLLECTION & REVERSALS
  // ===========================================================================

  Future<String> recordSharePayment({
    required String ngoId,
    required String memberUsername,
    required String memberName,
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

    if (!settings.allowMultipleSharesPerMonth) {
      final existing = await ngoRef
          .collection('Shares')
          .where('memberUsername', isEqualTo: memberUsername)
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
        throw 'Share contribution for $memberUsername in $monthYear is already recorded. Use an adjustment/reversal if a correction is needed.';
      }
    }

    final txRef = AppFormatters.generateTransactionRef('SHR');
    final now = DateTime.now();

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final memberRef = ngoRef.collection('Users').doc(memberUsername);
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
        'memberUsername': memberUsername,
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
        'memberUsername': memberUsername,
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
        'memberUsername': memberUsername,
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

    final txRef = AppFormatters.generateTransactionRef('EMI');
    final now = DateTime.now();

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final loanRef = ngoRef.collection('Loans').doc(loanId);
      final loanSnap = await tx.get(loanRef);
      final memberRef = ngoRef.collection('Users').doc(memberUsername);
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
      final memberRef = ngoRef.collection('Users').doc(memberUsername);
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
    double? requestedAmount,
  }) async {
    final settings = await getFinancialSettings(ngoId);
    final availableBalance = await getFundBalance(ngoId);
    final member = await getMember(ngoId, username);
    final loansSnap = await _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Loans')
        .where('memberUsername', isEqualTo: username)
        .get();

    int activeCount = 0;
    int pendingCount = 0;
    for (final d in loansSnap.docs) {
      final st = (d.data()['status'] ?? '').toString();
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
    required double amount,
    required int tenureMonths,
    String purpose = '',
  }) async {
    if (tenureMonths <= 0) throw 'Loan tenure must be at least 1 month.';
    final eligibility = await evaluateMemberLoanEligibility(
      ngoId: ngoId,
      username: memberUsername,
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
      final memberLoans = await ngoRef
          .collection('Loans')
          .where('memberUsername', isEqualTo: memberUsername)
          .get();
      final activeOrPending = memberLoans.docs.where((d) {
        final s = d.data()['status'];
        return s == 'Active' || s == 'Pending';
      }).length;
      if (activeOrPending >= settings.maxActiveLoansPerMember) {
        throw 'You already have an active or pending loan.';
      }

      tx.set(loanRef, {
        'ngoId': ngoId,
        'anjumanName': ngo?.ngoName ?? ngoId,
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
    final now = DateTime.now();
    final txRef = AppFormatters.generateTransactionRef('LN');

    await _db.runTransaction((tx) async {
      final ngoSnap = await tx.get(ngoRef);
      final loanSnap = await tx.get(loanRef);
      if (!ngoSnap.exists || !loanSnap.exists) throw 'Loan or Anjuman not found.';

      final loanData = loanSnap.data()!;
      if (loanData['status'] != 'Pending') {
        throw 'Only Pending loan requests can be approved.';
      }

      final amount = (loanData['amount'] as num).toDouble();
      final tenure = (loanData['tenureMonths'] as num).toInt();
      final memberUsername = loanData['memberUsername'].toString();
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

      final memberRef = ngoRef.collection('Users').doc(memberUsername);
      final memberSnap = await tx.get(memberRef);

      tx.update(loanRef, {
        'status': 'Active',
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
      final amount = (loanSnap.data()!['amount'] as num).toDouble();

      tx.update(loanRef, {
        'status': 'Declined',
        'declineReason': reason.trim(),
        'declinedAt': now,
        'declinedBy': declinedBy,
      });

      tx.set(ngoRef.collection('Notifications').doc(), {
        'recipientRole': 'member',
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
  }) {
    Query query = _db.collection('NGOs').doc(ngoId).collection('Loans');
    if (memberUsername != null && memberUsername.isNotEmpty) {
      query = query.where('memberUsername', isEqualTo: memberUsername);
    }
    if (status != null && status.isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }
    return query.snapshots().map((snap) {
      final list = snap.docs.map((d) => LoanModel.fromDoc(d, ngoId: ngoId)).toList();
      list.sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
      return list;
    });
  }

  // ===========================================================================
  // HISTORIES, DASHBOARD SUMMARIES, BALANCES & REPORTS
  // ===========================================================================

  Stream<List<LedgerEntryModel>> streamMemberShares(String ngoId, String username) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('Shares')
        .where('memberUsername', isEqualTo: username)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) {
            final data = d.data();
            return LedgerEntryModel(
              id: d.id,
              type: 'Share In',
              amount: (data['shareAmount'] as num?)?.toDouble() ?? 0,
              principalAmount: 0,
              interestAmount: 0,
              feeAmount: 0,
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
          }).toList();
          list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
          return list;
        });
  }

  Stream<List<LedgerEntryModel>> streamMemberLoanPayments(String ngoId, String username) {
    return _db
        .collection('NGOs')
        .doc(ngoId)
        .collection('LoanPayments')
        .where('memberUsername', isEqualTo: username)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map((d) {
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
          }).toList();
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
    return ((totalIn - totalOut) * 100).roundToDouble() / 100;
  }

  Future<Map<String, dynamic>> getAdminMonthlyDashboard(
    String ngoId,
    DateTime monthDate,
  ) async {
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final sharesSnap = await ngoRef.collection('Shares').get();
    final paymentsSnap = await ngoRef.collection('LoanPayments').get();
    final loansSnap = await ngoRef.collection('Loans').get();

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

    final availableBalance =
        ((totalSharesIn + totalEmiIn - totalDisbursed) * 100).roundToDouble() / 100;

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
    DateTime monthDate,
  ) async {
    final settings = await getFinancialSettings(ngoId);
    final member = await getMember(ngoId, username);
    final ngoRef = _db.collection('NGOs').doc(ngoId);
    final sharesSnap = await ngoRef
        .collection('Shares')
        .where('memberUsername', isEqualTo: username)
        .get();
    final paymentsSnap = await ngoRef
        .collection('LoanPayments')
        .where('memberUsername', isEqualTo: username)
        .get();
    final loansSnap = await ngoRef
        .collection('Loans')
        .where('memberUsername', isEqualTo: username)
        .get();

    int totalSharesCount = 0;
    double totalShareAmount = 0;
    double monthShareAmount = 0;
    final shareEntries = <LedgerEntryModel>[];

    for (final d in sharesSnap.docs) {
      final data = d.data();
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

  /// Computes cumulative share dues (arrears + current month) for every member of an Anjuman.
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

    final sharesByUser = <String, List<LedgerEntryModel>>{};
    for (final d in sharesSnap.docs) {
      final data = d.data();
      final status = (data['status'] ?? 'Paid').toString();
      if (status == 'Reversed') continue;
      final uname = (data['memberUsername'] ?? '').toString();
      final paidAt = parseFirestoreDate(data['paymentDate'] ?? data['paidAt']);
      sharesByUser.putIfAbsent(uname, () => []).add(
            LedgerEntryModel(
              id: d.id,
              type: 'Share In',
              amount: (data['shareAmount'] as num?)?.toDouble() ?? 0,
              principalAmount: 0,
              interestAmount: 0,
              feeAmount: 0,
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
      result[m.username] = LoanRules.calculateShareDue(
        memberJoinedAt: m.createdAt,
        targetMonth: monthDate,
        settings: settings,
        shareEntries: sharesByUser[m.username] ?? const [],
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

    final paidSet = <String>{};
    for (final d in sharesSnap.docs) {
      final data = d.data();
      if ((data['status'] ?? 'Paid') == 'Paid' &&
          AppFormatters.matchesMonth(
            data['monthKey']?.toString(),
            data['monthYear']?.toString(),
            monthDate,
          )) {
        paidSet.add(data['memberUsername'].toString());
      }
    }

    return membersSnap.docs
        .map((d) => UserModel.fromDoc(d, ngoId: ngoId))
        .where((m) => !paidSet.contains(m.username))
        .toList();
  }

  Stream<List<Map<String, dynamic>>> streamNotifications(
    String ngoId, {
    String? recipientRole,
    String? recipientUsername,
  }) {
    Query query = _db.collection('NGOs').doc(ngoId).collection('Notifications');
    if (recipientRole != null) {
      query = query.where('recipientRole', isEqualTo: recipientRole);
    }
    if (recipientUsername != null) {
      query = query.where('recipientUsername', isEqualTo: recipientUsername);
    }
    return query.snapshots().map((snap) {
      final list = snap.docs.map((d) {
        final m = Map<String, dynamic>.from(d.data() as Map<String, dynamic>);
        m['id'] = d.id;
        return m;
      }).toList();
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
