import 'package:cloud_firestore/cloud_firestore.dart';
import 'anjuman_model.dart';

class FinancialSettingsModel {
  // Share settings
  final double defaultShareAmount;
  final String shareFrequency; // 'Monthly' | 'Quarterly'
  final DateTime shareEffectiveDate;
  final bool isShareMandatory;
  final bool allowPartialOrExtraShare;
  final bool allowMultipleSharesPerMonth;
  final double shareRefundPercentage;
  final bool allowShareLoanOffset;

  // Loan EMI settings
  final double defaultEmiAmount;
  final String emiCalculationMode; // 'tenure' | 'fixed_emi'
  final String emiFrequency; // 'Monthly'
  final int defaultRepaymentMonths;
  final double interestRatePercent;
  final int emiDueDay;
  final bool allowMultipleEmiPerMonth;

  // Loan amount & eligibility settings
  final double defaultLoanAmount;
  final bool lockLoanAmountToDefault;
  final double minLoanAmount;
  final double maxLoanAmount;
  final int maxActiveLoansPerMember;
  final int minSharesRequiredForLoan;
  final bool requireSufficientAnjumanBalance;

  const FinancialSettingsModel({
    this.defaultShareAmount = 1000,
    this.shareFrequency = 'Monthly',
    required this.shareEffectiveDate,
    this.isShareMandatory = true,
    this.allowPartialOrExtraShare = true,
    this.allowMultipleSharesPerMonth = false,
    this.shareRefundPercentage = 100.0,
    this.allowShareLoanOffset = true,
    this.defaultEmiAmount = 0,
    this.emiCalculationMode = 'tenure',
    this.emiFrequency = 'Monthly',
    this.defaultRepaymentMonths = 12,
    this.interestRatePercent = 0,
    this.emiDueDay = 10,
    this.allowMultipleEmiPerMonth = true,
    this.defaultLoanAmount = 10000,
    this.lockLoanAmountToDefault = false,
    this.minLoanAmount = 1000,
    this.maxLoanAmount = 50000,
    this.maxActiveLoansPerMember = 1,
    this.minSharesRequiredForLoan = 0,
    this.requireSufficientAnjumanBalance = true,
  });

  factory FinancialSettingsModel.defaults({double shareAmount = 1000}) {
    return FinancialSettingsModel(
      defaultShareAmount: shareAmount,
      shareEffectiveDate: DateTime.now(),
    );
  }

  factory FinancialSettingsModel.fromDoc(
    DocumentSnapshot doc, {
    double fallbackShareAmount = 1000,
  }) {
    if (!doc.exists || doc.data() == null) {
      return FinancialSettingsModel.defaults(shareAmount: fallbackShareAmount);
    }
    final d = doc.data() as Map<String, dynamic>;
    return FinancialSettingsModel(
      defaultShareAmount: (d['defaultShareAmount'] as num?)?.toDouble() ?? fallbackShareAmount,
      shareFrequency: (d['shareFrequency'] ?? 'Monthly').toString(),
      shareEffectiveDate: parseFirestoreDate(d['shareEffectiveDate']),
      isShareMandatory: d['isShareMandatory'] ?? true,
      allowPartialOrExtraShare: d['allowPartialOrExtraShare'] ?? true,
      allowMultipleSharesPerMonth: d['allowMultipleSharesPerMonth'] ?? false,
      shareRefundPercentage: (d['shareRefundPercentage'] as num?)?.toDouble() ?? 100.0,
      allowShareLoanOffset: d['allowShareLoanOffset'] ?? true,
      defaultEmiAmount: (d['defaultEmiAmount'] as num?)?.toDouble() ?? 0,
      emiCalculationMode: (d['emiCalculationMode'] ?? 'tenure').toString(),
      emiFrequency: (d['emiFrequency'] ?? 'Monthly').toString(),
      defaultRepaymentMonths: (d['defaultRepaymentMonths'] as num?)?.toInt() ?? 12,
      interestRatePercent: (d['interestRatePercent'] as num?)?.toDouble() ?? 0,
      emiDueDay: (d['emiDueDay'] as num?)?.toInt() ?? 10,
      allowMultipleEmiPerMonth: d['allowMultipleEmiPerMonth'] ?? true,
      defaultLoanAmount: (d['defaultLoanAmount'] as num?)?.toDouble() ?? 10000,
      lockLoanAmountToDefault: d['lockLoanAmountToDefault'] == true,
      minLoanAmount: (d['minLoanAmount'] as num?)?.toDouble() ?? 1000,
      maxLoanAmount: (d['maxLoanAmount'] as num?)?.toDouble() ?? 50000,
      maxActiveLoansPerMember: (d['maxActiveLoansPerMember'] as num?)?.toInt() ?? 1,
      minSharesRequiredForLoan: (d['minSharesRequiredForLoan'] as num?)?.toInt() ?? 0,
      requireSufficientAnjumanBalance: d['requireSufficientAnjumanBalance'] ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
        'defaultShareAmount': defaultShareAmount,
        'shareFrequency': shareFrequency,
        'shareEffectiveDate': shareEffectiveDate,
        'isShareMandatory': isShareMandatory,
        'allowPartialOrExtraShare': allowPartialOrExtraShare,
        'allowMultipleSharesPerMonth': allowMultipleSharesPerMonth,
        'shareRefundPercentage': shareRefundPercentage,
        'allowShareLoanOffset': allowShareLoanOffset,
        'defaultEmiAmount': defaultEmiAmount,
        'emiCalculationMode': emiCalculationMode,
        'emiFrequency': emiFrequency,
        'defaultRepaymentMonths': defaultRepaymentMonths,
        'interestRatePercent': interestRatePercent,
        'emiDueDay': emiDueDay,
        'allowMultipleEmiPerMonth': allowMultipleEmiPerMonth,
        'defaultLoanAmount': defaultLoanAmount,
        'lockLoanAmountToDefault': lockLoanAmountToDefault,
        'minLoanAmount': minLoanAmount,
        'maxLoanAmount': maxLoanAmount,
        'maxActiveLoansPerMember': maxActiveLoansPerMember,
        'minSharesRequiredForLoan': minSharesRequiredForLoan,
        'requireSufficientAnjumanBalance': requireSufficientAnjumanBalance,
        'updatedAt': DateTime.now(),
      };
}
