import 'dart:math';
import '../models/financial_settings_model.dart';
import '../models/loan_model.dart';
import '../utils/username_generator.dart';

class LoanEligibilityResult {
  final bool eligible;
  final List<String> reasons;
  final double maxPermittedAmount;

  const LoanEligibilityResult({
    required this.eligible,
    required this.reasons,
    required this.maxPermittedAmount,
  });
}

class EmiBreakdown {
  final double totalPaid;
  final double principalComponent;
  final double interestComponent;
  final double feeComponent;

  const EmiBreakdown({
    required this.totalPaid,
    required this.principalComponent,
    required this.interestComponent,
    required this.feeComponent,
  });
}

class LoanCalculator {
  /// Calculates monthly EMI based on Anjuman financial settings.
  static double calculateMonthlyEmi({
    required double principal,
    required int tenureMonths,
    required FinancialSettingsModel settings,
  }) {
    if (principal <= 0 || tenureMonths <= 0) return 0;
    final mode = settings.emiCalculationMode;
    final annualRate = settings.interestRatePercent;

    if (mode == 'fixed_emi' && settings.defaultEmiAmount > 0) {
      return settings.defaultEmiAmount;
    }
    if (annualRate <= 0 || mode == 'tenure') {
      return _round2(principal / tenureMonths);
    }
    if (mode == 'flat_interest') {
      final totalInterest = principal * (annualRate / 100.0) * (tenureMonths / 12.0);
      return _round2((principal + totalInterest) / tenureMonths);
    }

    // Reducing balance EMI formula: P * r * (1+r)^n / ((1+r)^n - 1)
    final r = annualRate / 12.0 / 100.0;
    final factor = pow(1 + r, tenureMonths).toDouble();
    final emi = principal * r * factor / (factor - 1);
    return _round2(emi);
  }

  /// Generates a complete EMI repayment schedule using the loan terms agreed at approval.
  static List<EmiScheduleInstallment> generateSchedule({
    required double principal,
    required int tenureMonths,
    required FinancialSettingsModel settings,
    required DateTime startDate,
  }) {
    if (principal <= 0 || tenureMonths <= 0) return [];
    final emi = calculateMonthlyEmi(
      principal: principal,
      tenureMonths: tenureMonths,
      settings: settings,
    );
    final annualRate = settings.interestRatePercent;
    final mode = settings.emiCalculationMode;
    final monthlyRate = annualRate > 0 ? annualRate / 12.0 / 100.0 : 0.0;

    final schedule = <EmiScheduleInstallment>[];
    var remaining = principal;

    for (var i = 1; i <= tenureMonths; i++) {
      final dueMonth = DateTime(
        startDate.year,
        startDate.month + i,
        min(settings.emiDueDay.clamp(1, 28), 28),
      );
      double interestPart = 0;
      double principalPart = 0;

      if (annualRate <= 0 || mode == 'tenure') {
        principalPart = i == tenureMonths ? _round2(remaining) : _round2(principal / tenureMonths);
        interestPart = 0;
      } else if (mode == 'flat_interest') {
        interestPart = _round2((principal * (annualRate / 100.0)) / 12.0);
        principalPart = i == tenureMonths ? _round2(remaining) : _round2(emi - interestPart);
      } else {
        interestPart = _round2(remaining * monthlyRate);
        principalPart = i == tenureMonths ? _round2(remaining) : _round2(emi - interestPart);
      }

      if (principalPart > remaining) principalPart = _round2(remaining);
      if (principalPart < 0) principalPart = 0;
      remaining = _round2(remaining - principalPart);

      schedule.add(
        EmiScheduleInstallment(
          installmentNumber: i,
          monthKey: AppFormatters.monthKey(dueMonth),
          dueDate: dueMonth,
          emiAmount: _round2(principalPart + interestPart),
          principalComponent: principalPart,
          interestComponent: interestPart,
          status: 'Pending',
        ),
      );
    }
    return schedule;
  }

  /// Splits an EMI cash payment into Fee, Interest, and Principal so that
  /// remaining principal is reduced strictly by the principal component.
  static EmiBreakdown splitPayment({
    required double totalReceived,
    required double remainingPrincipal,
    required double annualInterestRatePercent,
    required String emiCalculationMode,
    double originalPrincipal = 0,
    double feeAmount = 0,
  }) {
    final safeFee = feeAmount < 0 ? 0.0 : feeAmount;
    var availableAfterFee = totalReceived - safeFee;
    if (availableAfterFee < 0) availableAfterFee = 0;

    double interestDue = 0;
    if (annualInterestRatePercent > 0 && emiCalculationMode != 'tenure') {
      if (emiCalculationMode == 'flat_interest' && originalPrincipal > 0) {
        interestDue = _round2((originalPrincipal * (annualInterestRatePercent / 100.0)) / 12.0);
      } else {
        interestDue = _round2(remainingPrincipal * (annualInterestRatePercent / 12.0 / 100.0));
      }
    }

    final interestPaid = min(availableAfterFee, interestDue);
    var principalPaid = _round2(availableAfterFee - interestPaid);
    if (principalPaid > remainingPrincipal) {
      principalPaid = _round2(remainingPrincipal);
    }

    return EmiBreakdown(
      totalPaid: _round2(totalReceived),
      principalComponent: _round2(principalPaid),
      interestComponent: _round2(interestPaid),
      feeComponent: _round2(safeFee),
    );
  }

  /// Evaluates whether a member is eligible to apply for a loan under current Anjuman settings.
  static LoanEligibilityResult checkEligibility({
    required FinancialSettingsModel settings,
    required double anjumanAvailableBalance,
    required int memberActiveLoanCount,
    required int memberPendingLoanCount,
    required int memberSharesCount,
    double? requestedAmount,
  }) {
    final reasons = <String>[];

    if (memberActiveLoanCount >= settings.maxActiveLoansPerMember) {
      reasons.add(
        'Active loan limit reached ($memberActiveLoanCount of ${settings.maxActiveLoansPerMember} allowed).',
      );
    }
    if (memberPendingLoanCount > 0) {
      reasons.add('You already have a pending loan application under review.');
    }
    if (memberSharesCount < settings.minSharesRequiredForLoan) {
      reasons.add(
        'Minimum ${settings.minSharesRequiredForLoan} share contributions required (current: $memberSharesCount).',
      );
    }
    if (settings.requireSufficientAnjumanBalance &&
        anjumanAvailableBalance < settings.minLoanAmount) {
      reasons.add(
        'Anjuman available balance (${AppFormatters.currency(anjumanAvailableBalance)}) is below minimum loan amount (${AppFormatters.currency(settings.minLoanAmount)}).',
      );
    }

    final maxByBalance = settings.requireSufficientAnjumanBalance
        ? min(settings.maxLoanAmount, max(0.0, anjumanAvailableBalance))
        : settings.maxLoanAmount;

    if (requestedAmount != null) {
      if (requestedAmount <= 0) {
        reasons.add('Loan amount must be greater than zero.');
      } else {
        if (requestedAmount < settings.minLoanAmount) {
          reasons.add(
            'Requested amount is below minimum limit (${AppFormatters.currency(settings.minLoanAmount)}).',
          );
        }
        if (requestedAmount > settings.maxLoanAmount) {
          reasons.add(
            'Requested amount exceeds maximum limit (${AppFormatters.currency(settings.maxLoanAmount)}).',
          );
        }
        if (settings.requireSufficientAnjumanBalance &&
            requestedAmount > anjumanAvailableBalance) {
          reasons.add(
            'Requested amount exceeds available Anjuman balance (${AppFormatters.currency(anjumanAvailableBalance)}).',
          );
        }
      }
    }

    return LoanEligibilityResult(
      eligible: reasons.isEmpty,
      reasons: reasons,
      maxPermittedAmount: _round2(maxByBalance),
    );
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
