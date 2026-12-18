import 'package:cloud_firestore/cloud_firestore.dart';
import 'anjuman_model.dart';

class LedgerEntryModel {
  final String id;
  final String type; // 'Share In' | 'EMI In' | 'Loan Out' | 'Adjustment' | 'Reversal' | 'Collection In'
  final double amount;
  final double principalAmount;
  final double interestAmount;
  final double feeAmount;
  final String memberId;
  final String memberUsername;
  final String memberName;
  final String monthKey;
  final String monthYear;
  final String transactionRef;
  final String status; // 'Active' | 'Reversed'
  final String remarks;
  final String recordedBy;
  final DateTime paymentDate;
  final DateTime createdAt;

  const LedgerEntryModel({
    required this.id,
    required this.type,
    required this.amount,
    required this.principalAmount,
    required this.interestAmount,
    required this.feeAmount,
    this.memberId = '',
    required this.memberUsername,
    required this.memberName,
    required this.monthKey,
    required this.monthYear,
    required this.transactionRef,
    required this.status,
    required this.remarks,
    required this.recordedBy,
    required this.paymentDate,
    required this.createdAt,
  });

  bool matchesMember({required String memberId, required String username}) {
    if (this.memberId.isNotEmpty && memberId.isNotEmpty) {
      return this.memberId == memberId;
    }
    return this.memberId.isEmpty && memberUsername == username;
  }

  factory LedgerEntryModel.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    final created = parseFirestoreDate(d['createdAt'] ?? d['paidAt']);
    final monthYear = (d['monthYear'] ?? '').toString();
    final monthKey = (d['monthKey'] ?? '').toString();
    return LedgerEntryModel(
      id: doc.id,
      type: (d['type'] ?? 'Collection In').toString(),
      amount: (d['amount'] as num?)?.toDouble() ?? 0,
      principalAmount: (d['principalAmount'] as num?)?.toDouble() ?? 0,
      interestAmount: (d['interestAmount'] as num?)?.toDouble() ?? 0,
      feeAmount: (d['feeAmount'] as num?)?.toDouble() ?? 0,
      memberId: (d['memberId'] ?? '').toString(),
      memberUsername: (d['memberUsername'] ?? '').toString(),
      memberName: (d['memberName'] ?? d['memberUsername'] ?? '').toString(),
      monthKey: monthKey,
      monthYear: monthYear,
      transactionRef: (d['transactionRef'] ?? doc.id).toString(),
      status: (d['status'] ?? 'Active').toString(),
      remarks: (d['remarks'] ?? '').toString(),
      recordedBy: (d['recordedBy'] ?? '').toString(),
      paymentDate: parseFirestoreDate(d['paymentDate'] ?? d['paidAt'] ?? created),
      createdAt: created,
    );
  }
}
