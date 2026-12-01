import 'package:cloud_firestore/cloud_firestore.dart';

class FirestoreService {
  final _db = FirebaseFirestore.instance;

  Future<bool> isShortCodeAvailable(String code) async {
    code = code.toLowerCase().trim();
    var doc = await _db.collection('NGOs').doc(code).get();
    return !doc.exists;
  }

  Future<void> createNGO({
    required String ngoName,
    required String shortCode,
    required double shareAmount,
    required String adminName,
    required String adminPassword,
  }) async {
    shortCode = shortCode.toLowerCase().trim();
    if (!await isShortCodeAvailable(shortCode)) {
      throw 'Short name already utilized. Please try another.';
    }
    String adminUsername = '${shortCode}admin';
    await _db.collection('NGOs').doc(shortCode).set({
      'ngoName': ngoName,
      'shortCode': shortCode,
      'shareAmount': shareAmount,
      'status': 'Active',
      'nextMemberNumber': 1,
      'createdAt': DateTime.now(),
    });
    await _db.collection('NGOs').doc(shortCode).collection('Users').doc(adminUsername).set({
      'username': adminUsername,
      'name': adminName,
      'role': 'ngo_admin',
      'password': adminPassword,
      'createdAt': DateTime.now(),
    });
  }

  Future<Map<String, dynamic>> login({
    required String selectedNgoId,
    required String username,
    required String password,
  }) async {
    username = username.toLowerCase().trim();
    var doc = await _db.collection('NGOs').doc(selectedNgoId).collection('Users').doc(username).get();
    if (!doc.exists) throw 'No user registered with this NGO';
    if (doc['password'] != password) throw 'Wrong password';
    return doc.data()!;
  }

  Future<String> addMember({
    required String ngoId,
    required String memberName,
    required String memberPassword,
  }) async {
    var ngoRef = _db.collection('NGOs').doc(ngoId);
    var ngoDoc = await ngoRef.get();
    int nextNum = ngoDoc['nextMemberNumber'];
    String username = '$ngoId${nextNum.toString().padLeft(3, '0')}';
    await ngoRef.collection('Users').doc(username).set({
      'username': username,
      'name': memberName,
      'role': 'member',
      'password': memberPassword,
      'createdAt': DateTime.now(),
    });
    await ngoRef.update({'nextMemberNumber': nextNum + 1});
    return username;
  }

  Future<void> changePassword({
    required String ngoId,
    required String username,
    required String oldPassword,
    required String newPassword,
  }) async {
    var ref = _db.collection('NGOs').doc(ngoId).collection('Users').doc(username);
    var doc = await ref.get();
    if (doc['password'] != oldPassword) throw 'Old password is wrong';
    await ref.update({'password': newPassword});
  }

  Future<void> resetPassword({
    required String ngoId,
    required String username,
    required String newPassword,
  }) async {
    await _db.collection('NGOs').doc(ngoId).collection('Users').doc(username).update({'password': newPassword});
  }

  Stream<QuerySnapshot> getNGOs() {
    return _db.collection('NGOs').where('status', isEqualTo: 'Active').snapshots();
  }

  Future<void> updateShareAmount(String ngoId, double newAmount) async {
    await _db.collection('NGOs').doc(ngoId).update({'shareAmount': newAmount});
  }

  Future<double> getShareAmount(String ngoId) async {
    var doc = await _db.collection('NGOs').doc(ngoId).get();
    return (doc['shareAmount'] as num).toDouble();
  }

  Future<String> requestLoan({
    required String ngoId,
    required String memberUsername,
    required double amount,
    required int tenureMonths,
  }) async {
    double emi = amount / tenureMonths;
    var ref = await _db.collection('NGOs').doc(ngoId).collection('Loans').add({
      'memberUsername': memberUsername,
      'amount': amount,
      'remainingBalance': amount,
      'tenureMonths': tenureMonths,
      'baseEmi': emi,
      'status': 'Pending',
      'requestedAt': DateTime.now(),
      'approvedAt': null,
      'disbursedAt': null,
    });
    return ref.id;
  }

  Future<void> approveAndDisburseLoan(String ngoId, String loanId) async {
    await _db.collection('NGOs').doc(ngoId).collection('Loans').doc(loanId).update({
      'status': 'Active',
      'approvedAt': DateTime.now(),
      'disbursedAt': DateTime.now(),
    });
  }

  Future<void> recordCollection({
    required String ngoId,
    required String memberUsername,
    required String loanId,
    required double shareAmount,
    required double totalReceived,
    required String monthYear,
  }) async {
    double emiPaid = totalReceived - shareAmount;
    if (emiPaid < 0) emiPaid = 0;
    DateTime now = DateTime.now();
    await _db.collection('NGOs').doc(ngoId).collection('Shares').add({
      'memberUsername': memberUsername,
      'monthYear': monthYear,
      'shareAmount': shareAmount,
      'status': 'Paid',
      'paidAt': now,
    });
    if (loanId.isNotEmpty && emiPaid > 0) {
      var loanRef = _db.collection('NGOs').doc(ngoId).collection('Loans').doc(loanId);
      var loanDoc = await loanRef.get();
      double remaining = (loanDoc['remainingBalance'] as num).toDouble();
      double baseEmi = (loanDoc['baseEmi'] as num).toDouble();
      int monthsLeft = (remaining / baseEmi).ceil();
      double newRemaining = remaining - emiPaid;
      if (newRemaining <= 0) {
        await loanRef.update({'remainingBalance': 0, 'status': 'Completed'});
      } else {
        int newMonthsLeft = monthsLeft - 1;
        if (newMonthsLeft < 1) newMonthsLeft = 1;
        double newEmi = newRemaining / newMonthsLeft;
        await loanRef.update({'remainingBalance': newRemaining, 'baseEmi': newEmi});
      }
      await _db.collection('NGOs').doc(ngoId).collection('LoanPayments').add({
        'loanId': loanId,
        'memberUsername': memberUsername,
        'monthYear': monthYear,
        'emiPaid': emiPaid,
        'sharePaid': shareAmount,
        'totalReceived': totalReceived,
        'paidAt': now,
      });
    }
    await _db.collection('NGOs').doc(ngoId).collection('Ledger').add({
      'type': 'Collection In',
      'amount': totalReceived,
      'memberUsername': memberUsername,
      'createdAt': now,
    });
  }

  Future<double> getFundBalance(String ngoId) async {
    var shares = await _db.collection('NGOs').doc(ngoId).collection('Shares').get();
    double totalIn = 0;
    for (var d in shares.docs) { totalIn += (d['shareAmount'] as num).toDouble(); }
    var payments = await _db.collection('NGOs').doc(ngoId).collection('LoanPayments').get();
    for (var d in payments.docs) { totalIn += (d['emiPaid'] as num).toDouble(); }
    var loans = await _db.collection('NGOs').doc(ngoId).collection('Loans').where('status', whereIn: ['Active', 'Completed']).get();
    double totalOut = 0;
    for (var d in loans.docs) { totalOut += (d['amount'] as num).toDouble(); }
    return totalIn - totalOut;
  }

  Future<Map<String, dynamic>> getMemberSummary(String ngoId, String username) async {
    var shares = await _db.collection('NGOs').doc(ngoId).collection('Shares').where('memberUsername', isEqualTo: username).get();
    double totalSharePaid = 0;
    for (var d in shares.docs) totalSharePaid += (d['shareAmount'] as num).toDouble();
    var payments = await _db.collection('NGOs').doc(ngoId).collection('LoanPayments').where('memberUsername', isEqualTo: username).get();
    double totalEmiPaid = 0;
    for (var d in payments.docs) totalEmiPaid += (d['emiPaid'] as num).toDouble();
    var loans = await _db.collection('NGOs').doc(ngoId).collection('Loans').where('memberUsername', isEqualTo: username).get();
    double activeLoanBalance = 0;
    int activeLoanCount = 0;
    for (var d in loans.docs) {
      if (d['status'] == 'Active') {
        activeLoanBalance += (d['remainingBalance'] as num).toDouble();
        activeLoanCount++;
      }
    }
    return {
      'totalSharePaid': totalSharePaid,
      'totalEmiPaid': totalEmiPaid,
      'activeLoanBalance': activeLoanBalance,
      'activeLoanCount': activeLoanCount,
      'sharesCount': shares.docs.length,
    };
  }

  Future<List<String>> getDefaulters(String ngoId, String monthYear) async {
    var allUsers = await _db.collection('NGOs').doc(ngoId).collection('Users').where('role', isEqualTo: 'member').get();
    var paidShares = await _db.collection('NGOs').doc(ngoId).collection('Shares').where('monthYear', isEqualTo: monthYear).get();
    Set<String> paidUsernames = paidShares.docs.map((d) => d['memberUsername'].toString()).toSet();
    List<String> defaulters = [];
    for (var u in allUsers.docs) {
      if (!paidUsernames.contains(u['username'])) {
        defaulters.add('${u['username']} - ${u['name']}');
      }
    }
    return defaulters;
  }

  Future<Map<String, dynamic>> getMonthlyReport(String ngoId, String monthYear) async {
    var payments = await _db.collection('NGOs').doc(ngoId).collection('LoanPayments').where('monthYear', isEqualTo: monthYear).get();
    var shares = await _db.collection('NGOs').doc(ngoId).collection('Shares').where('monthYear', isEqualTo: monthYear).get();
    double totalShare = 0, totalEmi = 0;
    for (var d in shares.docs) totalShare += (d['shareAmount'] as num).toDouble();
    for (var d in payments.docs) totalEmi += (d['emiPaid'] as num).toDouble();
    return {
      'totalShareCollected': totalShare,
      'totalEmiCollected': totalEmi,
      'totalCollected': totalShare + totalEmi,
      'membersPaid': shares.docs.length,
    };
  }

  Stream<QuerySnapshot> getMemberHistory(String ngoId, String username) {
    return _db.collection('NGOs').doc(ngoId).collection('Shares')
      .where('memberUsername', isEqualTo: username)
      .orderBy('paidAt', descending: true).snapshots();
  }
}