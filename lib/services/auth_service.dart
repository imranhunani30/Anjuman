import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/anjuman_model.dart';
import '../models/user_model.dart';
import '../utils/username_generator.dart';

class AuthSession {
  final String uid;
  final String memberId;
  final String userDocId;
  final String username;
  final String name;
  final String role; // 'super_admin' | 'ngo_admin' | 'member'
  final String ngoId;
  final String anjumanName;
  final bool mustChangePassword;
  final bool usesMemberId;

  const AuthSession({
    required this.uid,
    this.memberId = '',
    this.userDocId = '',
    required this.username,
    required this.name,
    required this.role,
    required this.ngoId,
    required this.anjumanName,
    required this.mustChangePassword,
    this.usesMemberId = false,
  });
}

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static const String superAdminEmail = String.fromEnvironment(
    'SUPER_ADMIN_EMAIL',
    defaultValue: 'imranhunani30@gmail.com',
  );

  static String syntheticAuthEmail(String username) =>
      '${username.toLowerCase().trim()}@anjuman.local';

  /// Unified login using only username (or Super Admin email) + password.
  /// Automatically identifies user role and Anjuman from UserIndex / Firebase Auth.
  Future<AuthSession> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    final input = usernameOrEmail.trim();
    if (input.isEmpty || password.isEmpty) {
      throw 'Please enter both username and password.';
    }

    // 1. Direct email login (primarily for Super Admin)
    if (input.contains('@')) {
      final cred = await _auth.signInWithEmailAndPassword(
        email: input,
        password: password,
      );
      final user = cred.user!;
      if (input.toLowerCase() == superAdminEmail.toLowerCase()) {
        await _ensureSuperAdminMappings(user);
        return AuthSession(
          uid: user.uid,
          username: 'superadmin',
          name: 'Super Admin',
          role: 'super_admin',
          ngoId: '',
          anjumanName: 'Platform Administration',
          mustChangePassword: false,
        );
      }
      final byUid = await _db.collection('UsersByUid').doc(user.uid).get();
      if (!byUid.exists) {
        throw 'Account profile is not linked to any Anjuman.';
      }
      return _buildSessionFromMapping(user.uid, byUid.data()!);
    }

    // 2. Username-based lookup via UserIndex
    final key = input.toLowerCase();
    final indexDoc = await _db.collection('UserIndex').doc(key).get();

    if (!indexDoc.exists) {
      throw 'Account not found. Please check your username or sign up.';
    }

    final idx = indexDoc.data()!;
    final idxStatus = (idx['status'] ?? 'Active').toString();
    if (idxStatus == 'Suspended') {
      throw 'Your account has been suspended. Please contact your administrator.';
    }
    if (idxStatus == 'Closed') {
      throw 'Your membership has been closed and your account has been deactivated. Please contact your Anjuman Admin.';
    }

    final authEmail = (idx['authEmail'] ?? syntheticAuthEmail(key)).toString();
    final cred = await _auth.signInWithEmailAndPassword(
      email: authEmail,
      password: password,
    );

    return _buildSessionFromMapping(cred.user!.uid, idx);
  }

  Future<AuthSession> _buildSessionFromMapping(
    String uid,
    Map<String, dynamic> mapping,
  ) async {
    final role = (mapping['role'] ?? 'member').toString();
    final username = (mapping['username'] ?? '').toString();
    final ngoId = (mapping['ngoId'] ?? '').toString();

    if (role == 'super_admin') {
      return AuthSession(
        uid: uid,
        username: username.isEmpty ? 'superadmin' : username,
        name: 'Super Admin',
        role: 'super_admin',
        ngoId: '',
        anjumanName: 'Platform Administration',
        mustChangePassword: false,
      );
    }

    final ngoDoc = await _db.collection('NGOs').doc(ngoId).get();
    if (!ngoDoc.exists) {
      await _auth.signOut();
      throw 'Associated Anjuman record was not found.';
    }
    final ngo = AnjumanModel.fromDoc(ngoDoc);
    if (!ngo.isAccountEnabled) {
      await _auth.signOut();
      throw 'Your Anjuman account has temporarily been disabled. Please contact the platform administrator for assistance.';
    }
    if (ngo.isExpired()) {
      await _auth.signOut();
      throw 'Your Anjuman subscription has expired. Please contact the platform administrator to renew your subscription and continue using the application.';
    }

    final usersCol = _db.collection('NGOs').doc(ngoId).collection('Users');
    final mappedDocId = (mapping['userDocId'] ?? mapping['memberId'] ?? '').toString();
    DocumentSnapshot<Map<String, dynamic>>? userDoc;

    if (mappedDocId.isNotEmpty) {
      final snap = await usersCol.doc(mappedDocId).get();
      if (snap.exists) userDoc = snap;
    }
    if (userDoc == null && username.isNotEmpty) {
      final snap = await usersCol.doc(username).get();
      if (snap.exists) userDoc = snap;
    }
    if (userDoc == null) {
      final q = await usersCol.where('uid', isEqualTo: uid).limit(1).get();
      if (q.docs.isNotEmpty) userDoc = q.docs.first;
    }

    if (userDoc == null || !userDoc.exists) {
      await _auth.signOut();
      throw 'User profile missing inside Anjuman.';
    }

    final userData = userDoc.data()!;
    final userStatus = (userData['status'] ?? 'Active').toString();
    if (userStatus == 'Suspended') {
      await _auth.signOut();
      throw 'Your account is suspended.';
    }
    if (userStatus == 'Closed') {
      await _auth.signOut();
      throw 'Your membership has been closed and your account has been deactivated.';
    }

    final resolvedRole = (userData['role'] ?? role).toString();
    final resolvedMemberId = resolvedRole == 'member'
        ? UserModel.extractMemberId(userData['memberId'], username)
        : '';
    final usesMemberId = userData['usesMemberId'] == true ||
        (userDoc.id.isNotEmpty && userDoc.id != username);

    return AuthSession(
      uid: uid,
      memberId: resolvedMemberId,
      userDocId: userDoc.id,
      username: username,
      name: (userData['name'] ?? username).toString(),
      role: resolvedRole,
      ngoId: ngoId,
      anjumanName: (ngoDoc.data()?['ngoName'] ?? ngoId).toString(),
      mustChangePassword: userData['mustChangePassword'] == true,
      usesMemberId: usesMemberId,
    );
  }

  Future<void> _ensureSuperAdminMappings(User user) async {
    await _db.collection('UsersByUid').doc(user.uid).set({
      'uid': user.uid,
      'username': 'superadmin',
      'ngoId': '',
      'role': 'super_admin',
      'updatedAt': DateTime.now(),
    }, SetOptions(merge: true));

    await _db.collection('UserIndex').doc('superadmin').set({
      'uid': user.uid,
      'username': 'superadmin',
      'ngoId': '',
      'role': 'super_admin',
      'authEmail': user.email ?? superAdminEmail,
      'status': 'Active',
      'updatedAt': DateTime.now(),
    }, SetOptions(merge: true));
  }

  bool get hasCurrentUser => _auth.currentUser != null;

  /// Creates a Firebase Auth account on the primary instance when no user is
  /// currently signed in (e.g. Member self-signup), so subsequent Firestore
  /// writes execute under the new user's authenticated UID.
  Future<Map<String, String>> createPrimaryAuthUserForSelfSignup({
    required String authEmail,
    required String password,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: authEmail,
      password: password,
    );
    return {
      'uid': cred.user!.uid,
      'authEmail': authEmail,
    };
  }

  /// Creates a Firebase Auth account using a secondary FirebaseApp so the
  /// currently logged-in user (e.g. Super Admin) is never signed out.
  Future<String> provisionAuthUser({
    required String username,
    required String password,
    String? preferredEmail,
  }) async {
    FirebaseApp secondaryApp;
    try {
      secondaryApp = Firebase.app('ProvisioningApp');
    } catch (_) {
      secondaryApp = await Firebase.initializeApp(
        name: 'ProvisioningApp',
        options: Firebase.app().options,
      );
    }

    final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
    final authEmail = (preferredEmail != null && preferredEmail.trim().isNotEmpty)
        ? preferredEmail.trim()
        : syntheticAuthEmail(username);

    try {
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: authEmail,
        password: password,
      );
      return cred.user!.uid;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use' && authEmail != syntheticAuthEmail(username)) {
        // Fallback to synthetic internal email if user's personal email is already in Auth
        final cred = await secondaryAuth.createUserWithEmailAndPassword(
          email: syntheticAuthEmail(username),
          password: password,
        );
        return cred.user!.uid;
      }
      throw e.message ?? 'Failed to provision user authentication account.';
    } finally {
      await secondaryAuth.signOut();
    }
  }

  Future<void> changeCurrentUserPassword({
    required String ngoId,
    required String username,
    String? userDocId,
    required String oldPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw 'No active authenticated session.';
    }
    if (newPassword.length < 6) {
      throw 'New password must be at least 6 characters.';
    }

    final cred = EmailAuthProvider.credential(
      email: user.email!,
      password: oldPassword,
    );
    await user.reauthenticateWithCredential(cred);
    await user.updatePassword(newPassword);

    final salt = PasswordSecurity.generateSalt();
    final hash = PasswordSecurity.hashPassword(newPassword, salt);

    if (ngoId.isNotEmpty) {
      final usersCol = _db.collection('NGOs').doc(ngoId).collection('Users');
      String resolvedDocId = (userDocId ?? '').trim();
      if (resolvedDocId.isEmpty) {
        final uidMap = await _db.collection('UsersByUid').doc(user.uid).get();
        resolvedDocId =
            (uidMap.data()?['userDocId'] ?? uidMap.data()?['memberId'] ?? '')
                .toString();
      }
      var targetRef = usersCol.doc(
        resolvedDocId.isNotEmpty ? resolvedDocId : username,
      );
      if (!(await targetRef.get()).exists && resolvedDocId != username) {
        targetRef = usersCol.doc(username);
      }
      await targetRef.update({
        'mustChangePassword': false,
        'passwordHash': hash,
        'passwordSalt': salt,
        'passwordUpdatedAt': DateTime.now(),
      });
    }
    await _db.collection('UserIndex').doc(username.toLowerCase()).update({
      'mustChangePassword': false,
    });
  }

  Future<void> sendPasswordResetForEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }
}
