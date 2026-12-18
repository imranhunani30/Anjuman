import 'package:cloud_firestore/cloud_firestore.dart';

DateTime parseFirestoreDate(dynamic value, {DateTime? fallback}) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  return fallback ?? DateTime.now();
}

class AnjumanModel {
  final String id;
  final String ngoName;
  final String shortCode;
  final String abbreviation;
  final String adminUsername;
  final String adminName;
  final String contactNumber;
  final String email;
  final String operatingDuration;
  final int declaredMemberCount;
  final double shareAmount;
  final double availableBalance;
  final double totalRemainingLoan;
  final int nextMemberNumber;
  final String status;
  final DateTime createdAt;

  const AnjumanModel({
    required this.id,
    required this.ngoName,
    required this.shortCode,
    required this.abbreviation,
    required this.adminUsername,
    required this.adminName,
    required this.contactNumber,
    required this.email,
    required this.operatingDuration,
    required this.declaredMemberCount,
    required this.shareAmount,
    required this.availableBalance,
    required this.totalRemainingLoan,
    required this.nextMemberNumber,
    required this.status,
    required this.createdAt,
  });

  factory AnjumanModel.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    final shortCode = (d['shortCode'] ?? doc.id).toString();
    return AnjumanModel(
      id: doc.id,
      ngoName: (d['ngoName'] ?? '').toString(),
      shortCode: shortCode,
      abbreviation: (d['abbreviation'] ?? shortCode.toUpperCase()).toString(),
      adminUsername: (d['adminUsername'] ?? '${shortCode}admin').toString(),
      adminName: (d['adminName'] ?? '').toString(),
      contactNumber: (d['contactNumber'] ?? '').toString(),
      email: (d['email'] ?? '').toString(),
      operatingDuration: (d['operatingDuration'] ?? '').toString(),
      declaredMemberCount: (d['declaredMemberCount'] as num?)?.toInt() ?? 0,
      shareAmount: (d['shareAmount'] as num?)?.toDouble() ?? 1000,
      availableBalance: (d['availableBalance'] as num?)?.toDouble() ?? 0,
      totalRemainingLoan: (d['totalRemainingLoan'] as num?)?.toDouble() ?? 0,
      nextMemberNumber: (d['nextMemberNumber'] as num?)?.toInt() ?? 1,
      status: (d['status'] ?? 'Active').toString(),
      createdAt: parseFirestoreDate(d['createdAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'ngoName': ngoName,
        'shortCode': shortCode,
        'abbreviation': abbreviation,
        'adminUsername': adminUsername,
        'adminName': adminName,
        'contactNumber': contactNumber,
        'email': email,
        'operatingDuration': operatingDuration,
        'declaredMemberCount': declaredMemberCount,
        'shareAmount': shareAmount,
        'availableBalance': availableBalance,
        'totalRemainingLoan': totalRemainingLoan,
        'nextMemberNumber': nextMemberNumber,
        'status': status,
        'createdAt': createdAt,
      };
}
