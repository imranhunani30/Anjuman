import 'package:cloud_firestore/cloud_firestore.dart';
import 'anjuman_model.dart';

class EmiScheduleInstallment {
  final int installmentNumber;
  final String monthKey;
  final DateTime dueDate;
  final double emiAmount;
  final double principalComponent;
  final double interestComponent;
  final String status; // 'Pending' | 'Paid'

  const EmiScheduleInstallment({
    required this.installmentNumber,
    required this.monthKey,
    required this.dueDate,
    required this.emiAmount,
    required this.principalComponent,
    required this.interestComponent,
    required this.status,
  });

  factory EmiScheduleInstallment.fromMap(Map<String, dynamic> d) {
    return EmiScheduleInstallment(
      installmentNumber: (d['installmentNumber'] as num?)?.toInt() ?? 1,
      monthKey: (d['monthKey'] ?? '').toString(),
      dueDate: parseFirestoreDate(d['dueDate']),
      emiAmount: (d['emiAmount'] as num?)?.toDouble() ?? 0,
      principalComponent: (d['principalComponent'] as num?)?.toDouble() ?? 0,
      interestComponent: (d['interestComponent'] as num?)?.toDouble() ?? 0,
      status: (d['status'] ?? 'Pending').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'installmentNumber': installmentNumber,
        'monthKey': monthKey,
        'dueDate': dueDate,
        'emiAmount': emiAmount,
        'principalComponent': principalComponent,
        'interestComponent': interestComponent,
        'status': status,
      };
}

class LoanModel {
  final String id;
  final String ngoId;
  final String anjumanName;
  final String memberId;
  final String memberUsername;
  final String memberName;
  final double amount;
  final double remainingBalance;
  final int tenureMonths;
  final double baseEmi;
  final double interestRatePercent;
  final String emiCalculationMode;
  final double principalPaid;
  final double interestPaid;
  final double feePaid;
  final String status; // 'Pending' | 'Active' | 'Completed' | 'Declined'
  final String purpose;
  final String declineReason;
  final DateTime requestedAt;
  final DateTime? approvedAt;
  final DateTime? disbursedAt;
  final List<EmiScheduleInstallment> schedule;

  const LoanModel({
    required this.id,
    required this.ngoId,
    required this.anjumanName,
    this.memberId = '',
    required this.memberUsername,
    required this.memberName,
    required this.amount,
    required this.remainingBalance,
    required this.tenureMonths,
    required this.baseEmi,
    required this.interestRatePercent,
    required this.emiCalculationMode,
    required this.principalPaid,
    required this.interestPaid,
    required this.feePaid,
    required this.status,
    required this.purpose,
    required this.declineReason,
    required this.requestedAt,
    this.approvedAt,
    this.disbursedAt,
    this.schedule = const [],
  });

  bool matchesMember({required String memberId, required String username}) {
    if (this.memberId.isNotEmpty && memberId.isNotEmpty) {
      return this.memberId == memberId;
    }
    return this.memberId.isEmpty && memberUsername == username;
  }

  factory LoanModel.fromDoc(DocumentSnapshot doc, {String? ngoId}) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    final rawSchedule = d['emiSchedule'];
    final scheduleList = rawSchedule is List
        ? rawSchedule
            .whereType<Map<String, dynamic>>()
            .map(EmiScheduleInstallment.fromMap)
            .toList()
        : <EmiScheduleInstallment>[];

    return LoanModel(
      id: doc.id,
      ngoId: (d['ngoId'] ?? ngoId ?? '').toString(),
      anjumanName: (d['anjumanName'] ?? '').toString(),
      memberId: (d['memberId'] ?? '').toString(),
      memberUsername: (d['memberUsername'] ?? '').toString(),
      memberName: (d['memberName'] ?? d['memberUsername'] ?? '').toString(),
      amount: (d['amount'] as num?)?.toDouble() ?? 0,
      remainingBalance: (d['remainingBalance'] as num?)?.toDouble() ?? 0,
      tenureMonths: (d['tenureMonths'] as num?)?.toInt() ?? 12,
      baseEmi: (d['baseEmi'] as num?)?.toDouble() ?? 0,
      interestRatePercent: (d['interestRatePercent'] as num?)?.toDouble() ?? 0,
      emiCalculationMode: (d['emiCalculationMode'] ?? 'tenure').toString(),
      principalPaid: (d['principalPaid'] as num?)?.toDouble() ?? 0,
      interestPaid: (d['interestPaid'] as num?)?.toDouble() ?? 0,
      feePaid: (d['feePaid'] as num?)?.toDouble() ?? 0,
      status: (d['status'] ?? 'Pending').toString(),
      purpose: (d['purpose'] ?? '').toString(),
      declineReason: (d['declineReason'] ?? '').toString(),
      requestedAt: parseFirestoreDate(d['requestedAt']),
      approvedAt: d['approvedAt'] != null ? parseFirestoreDate(d['approvedAt']) : null,
      disbursedAt: d['disbursedAt'] != null ? parseFirestoreDate(d['disbursedAt']) : null,
      schedule: scheduleList,
    );
  }
}
