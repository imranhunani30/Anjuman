import 'package:cloud_firestore/cloud_firestore.dart';
import 'anjuman_model.dart';

class UserModel {
  final String docId;
  final String memberId;
  final String username;
  final bool usesMemberId;
  final String uid;
  final String ngoId;
  final String anjumanName;
  final String role; // 'super_admin' | 'ngo_admin' | 'member'
  final String name;
  final String contactNumber;
  final String alternateMobile;
  final String email;
  final String referenceMemberName;
  final String gender;
  final String dob;
  final String city;
  final String state;
  final String address;
  final String status; // 'Active' | 'Suspended'
  final bool mustChangePassword;
  final int totalSharesCount;
  final double totalShareAmount;
  final double totalEmiPaid;
  final double remainingLoanBalance;
  final String currentLoanStatus;
  final DateTime createdAt;

  const UserModel({
    this.docId = '',
    this.memberId = '',
    required this.username,
    this.usesMemberId = false,
    required this.uid,
    required this.ngoId,
    required this.anjumanName,
    required this.role,
    required this.name,
    required this.contactNumber,
    required this.alternateMobile,
    required this.email,
    required this.referenceMemberName,
    required this.gender,
    required this.dob,
    required this.city,
    required this.state,
    required this.address,
    required this.status,
    required this.mustChangePassword,
    required this.totalSharesCount,
    required this.totalShareAmount,
    required this.totalEmiPaid,
    required this.remainingLoanBalance,
    required this.currentLoanStatus,
    required this.createdAt,
  });

  static String extractMemberId(dynamic rawId, String username) {
    final s = rawId?.toString().trim() ?? '';
    if (s.isNotEmpty) return s;
    final match = RegExp(r'(\d+)$').firstMatch(username);
    return match != null ? match.group(1)! : username;
  }

  factory UserModel.fromMap(Map<String, dynamic> d, {String? idFallback, String? ngoFallback}) {
    final uname = (d['username'] ?? idFallback ?? '').toString();
    final mId = extractMemberId(d['memberId'], uname);
    final docIdVal = (idFallback ?? uname).toString();
    return UserModel(
      docId: docIdVal,
      memberId: mId,
      username: uname,
      usesMemberId: d['usesMemberId'] == true || (docIdVal.isNotEmpty && docIdVal != uname),
      uid: (d['uid'] ?? '').toString(),
      ngoId: (d['ngoId'] ?? ngoFallback ?? '').toString(),
      anjumanName: (d['anjumanName'] ?? '').toString(),
      role: (d['role'] ?? 'member').toString(),
      name: (d['name'] ?? '').toString(),
      contactNumber: (d['contactNumber'] ?? '').toString(),
      alternateMobile: (d['alternateMobile'] ?? '').toString(),
      email: (d['email'] ?? '').toString(),
      referenceMemberName: (d['referenceMemberName'] ?? '').toString(),
      gender: (d['gender'] ?? '').toString(),
      dob: (d['dob'] ?? '').toString(),
      city: (d['city'] ?? '').toString(),
      state: (d['state'] ?? '').toString(),
      address: (d['address'] ?? '').toString(),
      status: (d['status'] ?? 'Active').toString(),
      mustChangePassword: d['mustChangePassword'] == true,
      totalSharesCount: (d['totalSharesCount'] as num?)?.toInt() ?? 0,
      totalShareAmount: (d['totalShareAmount'] as num?)?.toDouble() ?? 0,
      totalEmiPaid: (d['totalEmiPaid'] as num?)?.toDouble() ?? 0,
      remainingLoanBalance: (d['remainingLoanBalance'] as num?)?.toDouble() ?? 0,
      currentLoanStatus: (d['currentLoanStatus'] ?? 'None').toString(),
      createdAt: parseFirestoreDate(d['createdAt']),
    );
  }

  factory UserModel.fromDoc(DocumentSnapshot doc, {String? ngoId}) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return UserModel.fromMap(data, idFallback: doc.id, ngoFallback: ngoId);
  }
}
