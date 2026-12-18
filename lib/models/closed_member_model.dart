import 'package:cloud_firestore/cloud_firestore.dart';
import 'anjuman_model.dart';

class ClosedMemberModel {
  final String closureId;
  final String ngoId;
  final String memberId;
  final String username;
  final String userDocId;
  final String memberName;
  final String contactNumber;
  final String email;
  final DateTime membershipStartDate;
  final DateTime closureDate;
  final String reasonForLeaving;
  final int totalSharesCount;
  final double totalShareAmount;
  final double refundableShareAmount;
  final double originalLoanAmount;
  final double totalEmiPaid;
  final double remainingLoanAtExit;
  final double otherDues;
  final double finalLoanRepayment;
  final double otherDuesPaid;
  final double loanWriteOff;
  final String writeOffReason;
  final double shareToLoanAdjustment;
  final double shareRefundPaid;
  final double finalSettlementAmount;
  final String settlementStatus; // 'Settled' | 'Settled with Write-Off'
  final String financialRecordsStatus; // 'Retained' | 'Deleted'
  final DateTime? recordsDeletedAt;
  final String recordsDeletedBy;
  final String reusedByUsername;
  final String reusedByMemberId;
  final String reassignedToName;
  final DateTime? reassignedAt;
  final String reassignedBy;
  final String remarks;
  final String closedBy;
  final String transactionRef;

  const ClosedMemberModel({
    required this.closureId,
    required this.ngoId,
    required this.memberId,
    required this.username,
    this.userDocId = '',
    required this.memberName,
    required this.contactNumber,
    required this.email,
    required this.membershipStartDate,
    required this.closureDate,
    required this.reasonForLeaving,
    required this.totalSharesCount,
    required this.totalShareAmount,
    required this.refundableShareAmount,
    required this.originalLoanAmount,
    required this.totalEmiPaid,
    required this.remainingLoanAtExit,
    required this.otherDues,
    required this.finalLoanRepayment,
    required this.otherDuesPaid,
    required this.loanWriteOff,
    required this.writeOffReason,
    required this.shareToLoanAdjustment,
    required this.shareRefundPaid,
    required this.finalSettlementAmount,
    required this.settlementStatus,
    required this.financialRecordsStatus,
    this.recordsDeletedAt,
    this.recordsDeletedBy = '',
    this.reusedByUsername = '',
    this.reusedByMemberId = '',
    this.reassignedToName = '',
    this.reassignedAt,
    this.reassignedBy = '',
    this.remarks = '',
    required this.closedBy,
    required this.transactionRef,
  });

  bool get isRecordsDeleted => financialRecordsStatus == 'Deleted';
  bool get isSettled =>
      settlementStatus == 'Settled' ||
      settlementStatus == 'Settled with Write-Off';
  bool get isUsernameReused =>
      reusedByMemberId.isNotEmpty ||
      reusedByUsername.isNotEmpty ||
      reassignedToName.isNotEmpty;
  bool get isReassigned => isUsernameReused;
  bool get isEligibleForReuse => isSettled && !isUsernameReused;

  Map<String, dynamic> toMap() => {
    'closureId': closureId,
    'ngoId': ngoId,
    'memberId': memberId,
    'username': username,
    'userDocId': userDocId,
    'memberName': memberName,
    'contactNumber': contactNumber,
    'email': email,
    'membershipStartDate': membershipStartDate,
    'closureDate': closureDate,
    'reasonForLeaving': reasonForLeaving,
    'totalSharesCount': totalSharesCount,
    'totalShareAmount': totalShareAmount,
    'refundableShareAmount': refundableShareAmount,
    'originalLoanAmount': originalLoanAmount,
    'totalEmiPaid': totalEmiPaid,
    'remainingLoanAtExit': remainingLoanAtExit,
    'otherDues': otherDues,
    'finalLoanRepayment': finalLoanRepayment,
    'otherDuesPaid': otherDuesPaid,
    'loanWriteOff': loanWriteOff,
    'writeOffReason': writeOffReason,
    'shareToLoanAdjustment': shareToLoanAdjustment,
    'shareRefundPaid': shareRefundPaid,
    'finalSettlementAmount': finalSettlementAmount,
    'settlementStatus': settlementStatus,
    'financialRecordsStatus': financialRecordsStatus,
    if (recordsDeletedAt != null) 'recordsDeletedAt': recordsDeletedAt,
    'recordsDeletedBy': recordsDeletedBy,
    'reusedByUsername': reusedByUsername,
    'reusedByMemberId': reusedByMemberId,
    'reassignedToName': reassignedToName,
    if (reassignedAt != null) 'reassignedAt': reassignedAt,
    'reassignedBy': reassignedBy,
    'remarks': remarks,
    'closedBy': closedBy,
    'transactionRef': transactionRef,
  };

  factory ClosedMemberModel.fromDoc(DocumentSnapshot doc, {String? ngoId}) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    final closureId = (d['closureId'] ?? doc.id).toString();
    final uname = (d['username'] ?? '').toString();
    final mId = (d['memberId'] ?? '').toString();
    return ClosedMemberModel(
      closureId: closureId,
      ngoId: (d['ngoId'] ?? ngoId ?? '').toString(),
      memberId: mId,
      username: uname,
      userDocId: (d['userDocId'] ?? uname).toString(),
      memberName: (d['memberName'] ?? d['name'] ?? uname).toString(),
      contactNumber: (d['contactNumber'] ?? '').toString(),
      email: (d['email'] ?? '').toString(),
      membershipStartDate: parseFirestoreDate(d['membershipStartDate']),
      closureDate: parseFirestoreDate(d['closureDate']),
      reasonForLeaving: (d['reasonForLeaving'] ?? '').toString(),
      totalSharesCount: (d['totalSharesCount'] as num?)?.toInt() ?? 0,
      totalShareAmount: (d['totalShareAmount'] as num?)?.toDouble() ?? 0,
      refundableShareAmount:
          (d['refundableShareAmount'] as num?)?.toDouble() ?? 0,
      originalLoanAmount: (d['originalLoanAmount'] as num?)?.toDouble() ?? 0,
      totalEmiPaid: (d['totalEmiPaid'] as num?)?.toDouble() ?? 0,
      remainingLoanAtExit: (d['remainingLoanAtExit'] as num?)?.toDouble() ?? 0,
      otherDues: (d['otherDues'] as num?)?.toDouble() ?? 0,
      finalLoanRepayment:
          (d['finalLoanRepayment'] ?? d['loanRepaymentReceived'] as num?)
                  ?.toDouble() ??
              0,
      otherDuesPaid: (d['otherDuesPaid'] as num?)?.toDouble() ?? 0,
      loanWriteOff:
          (d['loanWriteOff'] ?? d['writeOffAmount'] as num?)?.toDouble() ?? 0,
      writeOffReason: (d['writeOffReason'] ?? '').toString(),
      shareToLoanAdjustment:
          (d['shareToLoanAdjustment'] ?? d['adjustmentAmount'] as num?)
                  ?.toDouble() ??
              0,
      shareRefundPaid: (d['shareRefundPaid'] as num?)?.toDouble() ?? 0,
      finalSettlementAmount:
          (d['finalSettlementAmount'] ?? d['netSettlementAmount'] as num?)
                  ?.toDouble() ??
              0,
      settlementStatus: (d['settlementStatus'] ?? 'Settled').toString(),
      financialRecordsStatus:
          (d['financialRecordsStatus'] ?? 'Retained').toString(),
      recordsDeletedAt: parseOptionalFirestoreDate(d['recordsDeletedAt']),
      recordsDeletedBy: (d['recordsDeletedBy'] ?? '').toString(),
      reusedByUsername:
          (d['reusedByUsername'] ?? d['reassignedToUsername'] ?? '').toString(),
      reusedByMemberId: (d['reusedByMemberId'] ?? '').toString(),
      reassignedToName: (d['reassignedToName'] ?? '').toString(),
      reassignedAt: parseOptionalFirestoreDate(d['reassignedAt']),
      reassignedBy: (d['reassignedBy'] ?? '').toString(),
      remarks: (d['remarks'] ?? '').toString(),
      closedBy: (d['closedBy'] ?? '').toString(),
      transactionRef: (d['transactionRef'] ?? '').toString(),
    );
  }
}
