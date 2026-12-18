import 'dart:math';
import '../models/financial_settings_model.dart';
import '../models/loan_model.dart';
import '../models/transaction_model.dart';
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

class EmiAllocation {
  final double totalPaid;
  final double principalComponent;
  final double feeComponent;

  const EmiAllocation({
    required this.totalPaid,
    required this.principalComponent,
    required this.feeComponent,
  });
}

class ShareDueSummary {
  final double previousArrears;
  final double currentMonthDue;
  final double totalDue;

  const ShareDueSummary({
    required this.previousArrears,
    required this.currentMonthDue,
    required this.totalDue,
  });

  static const zero = ShareDueSummary(
    previousArrears: 0,
    currentMonthDue: 0,
    totalDue: 0,
  );
}

class EmiDueSummary {
  final double previousArrears;
  final double currentMonthDue;
  final double totalDue;
  final double suggestedCollectAmount;

  const EmiDueSummary({
    required this.previousArrears,
    required this.currentMonthDue,
    required this.totalDue,
    required this.suggestedCollectAmount,
  });

  static const zero = EmiDueSummary(
    previousArrears: 0,
    currentMonthDue: 0,
    totalDue: 0,
    suggestedCollectAmount: 0,
  );
}

class ExitSettlementSummary {
  final double totalShareAmount;
  final double refundableShareAmount;
  final double remainingLoanBalance;
  final double otherDues;
  final double shareToLoanAdjustment;
  final double loanAfterAdjustment;
  final double finalLoanRepayment;
  final double otherDuesPaid;
  final double loanWriteOff;
  final double netRefundPayable;
  final double shareRefundPaid;
  final double unsettledLoanBalance;
  final double unsettledOtherDues;
  final double unpaidRefundBalance;
  final double netCashImpact;
  final bool hasOverpayment;
  final bool isFullySettled;

  const ExitSettlementSummary({
    required this.totalShareAmount,
    required this.refundableShareAmount,
    required this.remainingLoanBalance,
    required this.otherDues,
    required this.shareToLoanAdjustment,
    required this.loanAfterAdjustment,
    required this.finalLoanRepayment,
    required this.otherDuesPaid,
    required this.loanWriteOff,
    required this.netRefundPayable,
    required this.shareRefundPaid,
    required this.unsettledLoanBalance,
    required this.unsettledOtherDues,
    required this.unpaidRefundBalance,
    required this.netCashImpact,
    required this.hasOverpayment,
    required this.isFullySettled,
  });

  double get totalRemainingUnsettled =>
      ((unsettledLoanBalance + unsettledOtherDues + unpaidRefundBalance) * 100)
          .roundToDouble() /
      100;
}

/// Interest-free Anjuman loan and share rules: pooled member shares are
/// distributed among members without interest and repaid purely toward principal.
class LoanRules {
  /// Calculates monthly interest-free EMI: either fixed default EMI (if configured)
  /// or principal divided equally across tenure months.
  static double calculateMonthlyEmi({
    required double principal,
    required int tenureMonths,
    required FinancialSettingsModel settings,
  }) {
    if (principal <= 0 || tenureMonths <= 0) return 0;
    if (settings.emiCalculationMode == 'fixed_emi' &&
        settings.defaultEmiAmount > 0) {
      return min(settings.defaultEmiAmount, principal);
    }
    return _round2(principal / tenureMonths);
  }

  /// Generates an interest-free EMI repayment schedule.
  static List<EmiScheduleInstallment> generateSchedule({
    required double principal,
    required int tenureMonths,
    required FinancialSettingsModel settings,
    required DateTime startDate,
  }) {
    if (principal <= 0 || tenureMonths <= 0) return [];
    final schedule = <EmiScheduleInstallment>[];
    var remaining = principal;

    for (var i = 1; i <= tenureMonths; i++) {
      final dueMonth = DateTime(
        startDate.year,
        startDate.month + i,
        min(settings.emiDueDay.clamp(1, 28), 28),
      );
      var principalPart = i == tenureMonths
          ? _round2(remaining)
          : _round2(principal / tenureMonths);
      if (principalPart > remaining) principalPart = _round2(remaining);
      if (principalPart < 0) principalPart = 0;
      remaining = _round2(remaining - principalPart);

      schedule.add(
        EmiScheduleInstallment(
          installmentNumber: i,
          monthKey: AppFormatters.monthKey(dueMonth),
          dueDate: dueMonth,
          emiAmount: principalPart,
          principalComponent: principalPart,
          interestComponent: 0,
          status: 'Pending',
        ),
      );
    }
    return schedule;
  }

  /// Allocates an interest-free EMI payment directly to principal (after any optional fee).
  static EmiAllocation allocatePayment({
    required double totalReceived,
    required double remainingPrincipal,
    double feeAmount = 0,
  }) {
    final safeFee = feeAmount < 0 ? 0.0 : feeAmount;
    var availableAfterFee = totalReceived - safeFee;
    if (availableAfterFee < 0) availableAfterFee = 0;

    final principalPaid = min(_round2(availableAfterFee), _round2(remainingPrincipal));
    return EmiAllocation(
      totalPaid: _round2(totalReceived),
      principalComponent: _round2(principalPaid),
      feeComponent: _round2(safeFee),
    );
  }

  /// Computes cumulative share due up to [targetMonth], including unpaid
  /// previous months plus the current month's share amount.
  static ShareDueSummary calculateShareDue({
    required DateTime memberJoinedAt,
    required DateTime targetMonth,
    required FinancialSettingsModel settings,
    required List<LedgerEntryModel> shareEntries,
  }) {
    final startMonth = DateTime(memberJoinedAt.year, memberJoinedAt.month, 1);
    final endMonth = DateTime(targetMonth.year, targetMonth.month, 1);
    if (endMonth.isBefore(startMonth)) return ShareDueSummary.zero;

    final activeShares =
        shareEntries.where((s) => s.status != 'Reversed').toList();
    final effectiveMonth = DateTime(
      settings.shareEffectiveDate.year,
      settings.shareEffectiveDate.month,
      1,
    );

    double expectedPast = 0;
    double expectedCurrent = 0;
    var cursor = startMonth;

    while (!cursor.isAfter(endMonth)) {
      final isCurrent =
          cursor.year == endMonth.year && cursor.month == endMonth.month;
      var monthExpected = settings.defaultShareAmount;

      // Preserve amounts already paid in past months before a rate change
      if (cursor.isBefore(effectiveMonth)) {
        final paidInMonth = activeShares
            .where((s) => AppFormatters.matchesMonth(s.monthKey, s.monthYear, cursor))
            .fold<double>(0, (sum, s) => sum + s.amount);
        if (paidInMonth > 0) {
          monthExpected = paidInMonth;
        }
      }

      if (isCurrent) {
        expectedCurrent = monthExpected;
      } else {
        expectedPast += monthExpected;
      }
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }

    final totalPaidUpToEnd = activeShares.where((s) {
      final entryMonth =
          AppFormatters.parseMonthDate(s.monthKey, s.monthYear, s.paymentDate);
      return !entryMonth.isAfter(endMonth);
    }).fold<double>(0, (sum, s) => sum + s.amount);

    final totalExpected = expectedPast + expectedCurrent;
    final totalDue = max(0.0, _round2(totalExpected - totalPaidUpToEnd));
    final currentMonthDue = min(totalDue, _round2(expectedCurrent));
    final previousArrears = max(0.0, _round2(totalDue - currentMonthDue));

    return ShareDueSummary(
      previousArrears: previousArrears,
      currentMonthDue: currentMonthDue,
      totalDue: totalDue,
    );
  }

  /// Computes cumulative overdue + current-month EMI due for an active loan.
  static EmiDueSummary calculateEmiDue({
    required LoanModel? activeLoan,
    required DateTime targetMonth,
  }) {
    if (activeLoan == null ||
        activeLoan.status != 'Active' ||
        activeLoan.remainingBalance <= 0) {
      return EmiDueSummary.zero;
    }

    final endMonth = DateTime(targetMonth.year, targetMonth.month, 1);
    final baseEmi = activeLoan.baseEmi > 0
        ? activeLoan.baseEmi
        : _round2(activeLoan.amount / max(1, activeLoan.tenureMonths));

    double expectedPast = 0;
    double expectedCurrent = 0;

    if (activeLoan.schedule.isNotEmpty) {
      for (final inst in activeLoan.schedule) {
        final instMonth =
            AppFormatters.parseMonthDate(inst.monthKey, null, inst.dueDate);
        if (instMonth.isBefore(endMonth)) {
          expectedPast += inst.principalComponent;
        } else if (instMonth.year == endMonth.year &&
            instMonth.month == endMonth.month) {
          expectedCurrent += inst.principalComponent;
        }
      }
    } else {
      final disbursed = activeLoan.disbursedAt ??
          activeLoan.approvedAt ??
          activeLoan.requestedAt;
      var cursor = DateTime(disbursed.year, disbursed.month + 1, 1);
      var count = 0;
      while (!cursor.isAfter(endMonth) && count < activeLoan.tenureMonths) {
        if (cursor.year == endMonth.year && cursor.month == endMonth.month) {
          expectedCurrent += baseEmi;
        } else {
          expectedPast += baseEmi;
        }
        count++;
        cursor = DateTime(cursor.year, cursor.month + 1, 1);
      }
    }

    final totalExpected = min(activeLoan.amount, expectedPast + expectedCurrent);
    final totalDue = min(
      activeLoan.remainingBalance,
      max(0.0, _round2(totalExpected - activeLoan.principalPaid)),
    );
    final pastArrears = min(
      totalDue,
      max(0.0, _round2(expectedPast - activeLoan.principalPaid)),
    );
    final currentMonthDue = max(0.0, _round2(totalDue - pastArrears));
    final suggested = totalDue > 0
        ? totalDue
        : min(baseEmi, activeLoan.remainingBalance);

    return EmiDueSummary(
      previousArrears: pastArrears,
      currentMonthDue: currentMonthDue,
      totalDue: totalDue,
      suggestedCollectAmount: _round2(suggested),
    );
  }

  /// Evaluates whether a member is eligible to apply for an interest-free loan
  /// from the Anjuman's pooled balance.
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

  /// Computes member exit settlement across Cases A (loan only), B (shares only),
  /// and C (both loan and refundable shares with optional share-to-loan offset).
  static ExitSettlementSummary calculateExitSettlement({
    required double totalShareAmount,
    required double shareRefundPercentage,
    required double remainingLoanBalance,
    double otherDues = 0,
    bool allowShareLoanOffset = true,
    bool applyShareOffset = true,
    double finalLoanRepayment = 0,
    double otherDuesPaid = 0,
    double loanWriteOff = 0,
    double? shareRefundPaid,
  }) {
    final safeShares = max(0.0, _round2(totalShareAmount));
    final safePct = shareRefundPercentage.clamp(0.0, 100.0);
    final refundableShares = _round2(safeShares * (safePct / 100.0));
    final safeLoan = max(0.0, _round2(remainingLoanBalance));
    final safeOtherDues = max(0.0, _round2(otherDues));

    final adjustment = (allowShareLoanOffset && applyShareOffset)
        ? _round2(min(refundableShares, safeLoan))
        : 0.0;
    final loanAfterAdj = max(0.0, _round2(safeLoan - adjustment));
    final netRefundPayable = max(0.0, _round2(refundableShares - adjustment));

    final safeLoanRepay = max(0.0, _round2(finalLoanRepayment));
    final safeOtherPaid = max(0.0, _round2(otherDuesPaid));
    final safeWriteOff = max(0.0, _round2(loanWriteOff));
    final actualRefundPaid = max(
      0.0,
      _round2(shareRefundPaid ?? netRefundPayable),
    );

    final unsettledLoan = max(
      0.0,
      _round2(loanAfterAdj - safeLoanRepay - safeWriteOff),
    );
    final unsettledOther = max(0.0, _round2(safeOtherDues - safeOtherPaid));
    final unpaidRefund = max(0.0, _round2(netRefundPayable - actualRefundPaid));

    final hasOverpayment =
        (safeLoanRepay + safeWriteOff) > (loanAfterAdj + 0.01) ||
        safeOtherPaid > (safeOtherDues + 0.01) ||
        actualRefundPaid > (netRefundPayable + 0.01);

    final settled =
        !hasOverpayment &&
        unsettledLoan <= 0.01 &&
        unsettledOther <= 0.01 &&
        unpaidRefund <= 0.01;

    final netCashImpact = _round2(
      safeLoanRepay + safeOtherPaid - actualRefundPaid,
    );

    return ExitSettlementSummary(
      totalShareAmount: safeShares,
      refundableShareAmount: refundableShares,
      remainingLoanBalance: safeLoan,
      otherDues: safeOtherDues,
      shareToLoanAdjustment: adjustment,
      loanAfterAdjustment: loanAfterAdj,
      finalLoanRepayment: safeLoanRepay,
      otherDuesPaid: safeOtherPaid,
      loanWriteOff: safeWriteOff,
      netRefundPayable: netRefundPayable,
      shareRefundPaid: actualRefundPaid,
      unsettledLoanBalance: unsettledLoan,
      unsettledOtherDues: unsettledOther,
      unpaidRefundBalance: unpaidRefund,
      netCashImpact: netCashImpact,
      hasOverpayment: hasOverpayment,
      isFullySettled: settled,
    );
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
