import 'package:flutter_test/flutter_test.dart';
import 'package:ngo_app/models/anjuman_model.dart';
import 'package:ngo_app/models/closed_member_model.dart';
import 'package:ngo_app/models/financial_settings_model.dart';
import 'package:ngo_app/models/loan_model.dart';
import 'package:ngo_app/models/transaction_model.dart';
import 'package:ngo_app/models/user_model.dart';
import 'package:ngo_app/services/loan_rules.dart';
import 'package:ngo_app/utils/username_generator.dart';

void main() {
  group('UsernameGenerator', () {
    test('generates AEAB abbreviation for Anjuman-e-Amanat Bilasudi', () {
      expect(
        UsernameGenerator.buildAbbreviation('Anjuman-e-Amanat Bilasudi'),
        'AEAB',
      );
    });

    test('formats admin and member usernames consistently', () {
      expect(UsernameGenerator.formatAdminUsername('AEAB', 0), 'AdminAEAB0000');
      expect(UsernameGenerator.formatMemberUsername('AEAB', 1), 'AEAB0001');
      expect(UsernameGenerator.formatMemberUsername('AEAB', 42), 'AEAB0042');
    });

    test('generates unique secure temporary passwords', () {
      final p1 = UsernameGenerator.generateTemporaryPassword();
      final p2 = UsernameGenerator.generateTemporaryPassword();
      expect(p1.length, 10);
      expect(p1 == p2, isFalse);
    });

    test('hashes and verifies password with salt', () {
      final salt = PasswordSecurity.generateSalt();
      final hash = PasswordSecurity.hashPassword('Temp@1234', salt);
      expect(PasswordSecurity.verifyPassword('Temp@1234', salt, hash), isTrue);
      expect(PasswordSecurity.verifyPassword('WrongPass', salt, hash), isFalse);
    });

    test('matches both normalized monthKey and legacy monthYear labels', () {
      final nov = DateTime(2026, 11, 1);
      expect(AppFormatters.matchesMonth('2026-11', 'Nov-2026', nov), isTrue);
      expect(AppFormatters.matchesMonth(null, 'Nov-2026', nov), isTrue);
      expect(AppFormatters.matchesMonth('2026-12', 'Dec-2026', nov), isFalse);
    });
  });

  group('LoanRules (Interest-Free Pooled Fund)', () {
    final settings = FinancialSettingsModel(
      defaultShareAmount: 1000,
      shareEffectiveDate: DateTime(2026, 1, 1),
      emiCalculationMode: 'tenure',
      defaultRepaymentMonths: 12,
      minLoanAmount: 5000,
      maxLoanAmount: 50000,
      maxActiveLoansPerMember: 1,
      minSharesRequiredForLoan: 3,
      requireSufficientAnjumanBalance: true,
    );

    test('allocates EMI payment directly to principal without interest', () {
      final allocation = LoanRules.allocatePayment(
        totalReceived: 2000,
        remainingPrincipal: 10000,
      );
      expect(allocation.principalComponent, 2000);
      expect(allocation.feeComponent, 0);
    });

    test('blocks eligibility when active loan exists or pooled balance insufficient', () {
      final blockedByActive = LoanRules.checkEligibility(
        settings: settings,
        anjumanAvailableBalance: 100000,
        memberActiveLoanCount: 1,
        memberPendingLoanCount: 0,
        memberSharesCount: 5,
        requestedAmount: 20000,
      );
      expect(blockedByActive.eligible, isFalse);

      final blockedByBalance = LoanRules.checkEligibility(
        settings: settings,
        anjumanAvailableBalance: 10000,
        memberActiveLoanCount: 0,
        memberPendingLoanCount: 0,
        memberSharesCount: 5,
        requestedAmount: 20000,
      );
      expect(blockedByBalance.eligible, isFalse);

      final allowed = LoanRules.checkEligibility(
        settings: settings,
        anjumanAvailableBalance: 40000,
        memberActiveLoanCount: 0,
        memberPendingLoanCount: 0,
        memberSharesCount: 5,
        requestedAmount: 20000,
      );
      expect(allowed.eligible, isTrue);
    });

    test('generates interest-free repayment schedule matching principal sum', () {
      final schedule = LoanRules.generateSchedule(
        principal: 12000,
        tenureMonths: 12,
        settings: settings,
        startDate: DateTime(2026, 1, 1),
      );
      expect(schedule.length, 12);
      expect(schedule.first.emiAmount, 1000);
      expect(schedule.first.interestComponent, 0);
      final totalPrincipal = schedule.fold<double>(
        0,
        (sum, item) => sum + item.principalComponent,
      );
      expect(totalPrincipal.round(), 12000);
    });

    test('distributes 40000 across 20 months into 2000 monthly interest-free EMI', () {
      final emi = LoanRules.calculateMonthlyEmi(
        principal: 40000,
        tenureMonths: 20,
        settings: settings,
      );
      expect(emi, 2000);
    });

    test('accumulates unpaid past month share with current month (1000 + 1000 = 2000)', () {
      final dueUnpaid = LoanRules.calculateShareDue(
        memberJoinedAt: DateTime(2026, 11, 5),
        targetMonth: DateTime(2026, 12, 1),
        settings: settings,
        shareEntries: const [],
      );
      expect(dueUnpaid.previousArrears, 1000);
      expect(dueUnpaid.currentMonthDue, 1000);
      expect(dueUnpaid.totalDue, 2000);

      final dueAfterCatchUp = LoanRules.calculateShareDue(
        memberJoinedAt: DateTime(2026, 11, 5),
        targetMonth: DateTime(2026, 12, 1),
        settings: settings,
        shareEntries: [
          LedgerEntryModel(
            id: 's1',
            type: 'Share In',
            amount: 2000,
            principalAmount: 0,
            interestAmount: 0,
            feeAmount: 0,
            memberUsername: 'AEAB0001',
            memberName: 'Member One',
            monthKey: '2026-12',
            monthYear: 'Dec-2026',
            transactionRef: 'SHR-1',
            status: 'Paid',
            remarks: '',
            recordedBy: 'AdminAEAB0000',
            paymentDate: DateTime(2026, 12, 10),
            createdAt: DateTime(2026, 12, 10),
          ),
        ],
      );
      expect(dueAfterCatchUp.totalDue, 0);
    });

    test('calculates cumulative EMI due and full foreclosure payoff', () {
      final schedule = LoanRules.generateSchedule(
        principal: 40000,
        tenureMonths: 20,
        settings: settings,
        startDate: DateTime(2026, 10, 1),
      );
      final loan = LoanModel(
        id: 'l1',
        ngoId: 'aeab',
        anjumanName: 'Anjuman',
        memberUsername: 'AEAB0001',
        memberName: 'Member One',
        amount: 40000,
        remainingBalance: 10000,
        tenureMonths: 20,
        baseEmi: 2000,
        interestRatePercent: 0,
        emiCalculationMode: 'tenure',
        principalPaid: 30000, // 15 installments paid
        interestPaid: 0,
        feePaid: 0,
        status: 'Active',
        purpose: '',
        declineReason: '',
        requestedAt: DateTime(2026, 10, 1),
        schedule: schedule,
      );
      // 17th scheduled installment month = Mar 2028 (16 past + 1 current = 34000 expected - 30000 paid = 4000 due)
      final emiDue = LoanRules.calculateEmiDue(
        activeLoan: loan,
        targetMonth: DateTime(2028, 3, 1),
      );
      expect(emiDue.previousArrears, 2000);
      expect(emiDue.currentMonthDue, 2000);
      expect(emiDue.totalDue, 4000);

      final foreclose = LoanRules.allocatePayment(
        totalReceived: 10000,
        remainingPrincipal: loan.remainingBalance,
      );
      expect(foreclose.principalComponent, 10000);
    });
  });

  group('SubscriptionHelper', () {
    test('calculates exact 1 Year expiry (18 Dec 2025 -> 18 Dec 2026)', () {
      final start = DateTime(2025, 12, 18);
      final expiry = SubscriptionHelper.addDuration(start, 1, 'years');
      expect(expiry, DateTime(2026, 12, 18));
    });

    test('preserves remaining days on active renewal and starts from now when expired', () {
      final activeRenewal = SubscriptionHelper.calculateRenewalExpiry(
        existingExpiry: DateTime(2026, 12, 31),
        amount: 1,
        unit: 'years',
        now: DateTime(2026, 12, 18),
      );
      expect(activeRenewal, DateTime(2027, 12, 31));

      final expiredRenewal = SubscriptionHelper.calculateRenewalExpiry(
        existingExpiry: DateTime(2026, 12, 10),
        amount: 1,
        unit: 'years',
        now: DateTime(2026, 12, 18),
      );
      expect(expiredRenewal, DateTime(2027, 12, 18));
    });

    test('computes dynamic remaining days and effective display status', () {
      final now = DateTime(2026, 12, 18);
      final expiringSoon = AnjumanModel(
        id: 'a1',
        ngoName: 'Anjuman A',
        shortCode: 'a1',
        abbreviation: 'AA',
        adminUsername: 'AdminAA0000',
        adminName: 'Admin',
        contactNumber: '9999999999',
        email: '',
        operatingDuration: '1 Year',
        declaredMemberCount: 10,
        shareAmount: 1000,
        availableBalance: 0,
        totalRemainingLoan: 0,
        nextMemberNumber: 1,
        status: 'Active',
        isEnabled: true,
        createdAt: DateTime(2025, 12, 18),
        subscriptionExpiryDate: DateTime(2026, 12, 31),
      );
      expect(expiringSoon.remainingSubscriptionDays(now: now), 13);
      expect(expiringSoon.effectiveDisplayStatus(now: now), 'Expiring Soon');
      expect(expiringSoon.isExpiringSoon(now: now), isTrue);

      final disabled = AnjumanModel(
        id: 'a2',
        ngoName: 'Anjuman B',
        shortCode: 'a2',
        abbreviation: 'AB',
        adminUsername: 'AdminAB0000',
        adminName: 'Admin',
        contactNumber: '9999999999',
        email: '',
        operatingDuration: '1 Year',
        declaredMemberCount: 10,
        shareAmount: 1000,
        availableBalance: 0,
        totalRemainingLoan: 0,
        nextMemberNumber: 1,
        status: 'Suspended',
        isEnabled: false,
        createdAt: DateTime(2025, 12, 18),
        subscriptionExpiryDate: DateTime(2027, 12, 31),
      );
      expect(disabled.effectiveDisplayStatus(now: now), 'Disabled');
    });
  });

  group('Member Exit Settlement & ID Extraction', () {
    test('Case A: loan-only exit requires final loan repayment', () {
      final unsettled = LoanRules.calculateExitSettlement(
        totalShareAmount: 0,
        shareRefundPercentage: 100,
        remainingLoanBalance: 6000,
        finalLoanRepayment: 0,
        shareRefundPaid: 0,
      );
      expect(unsettled.isFullySettled, isFalse);
      expect(unsettled.unsettledLoanBalance, 6000);

      final settled = LoanRules.calculateExitSettlement(
        totalShareAmount: 0,
        shareRefundPercentage: 100,
        remainingLoanBalance: 6000,
        finalLoanRepayment: 6000,
        shareRefundPaid: 0,
      );
      expect(settled.isFullySettled, isTrue);
      expect(settled.netCashImpact, 6000);
    });

    test('Case B: share-only exit applies refund percentage policy', () {
      final settled = LoanRules.calculateExitSettlement(
        totalShareAmount: 10000,
        shareRefundPercentage: 90,
        remainingLoanBalance: 0,
        shareRefundPaid: 9000,
      );
      expect(settled.refundableShareAmount, 9000);
      expect(settled.netRefundPayable, 9000);
      expect(settled.isFullySettled, isTrue);
      expect(settled.netCashImpact, -9000);
    });

    test('Case C: offsets 10000 refundable shares against 6000 loan yielding 4000 refund', () {
      final summary = LoanRules.calculateExitSettlement(
        totalShareAmount: 10000,
        shareRefundPercentage: 100,
        remainingLoanBalance: 6000,
        allowShareLoanOffset: true,
        applyShareOffset: true,
        finalLoanRepayment: 0,
        shareRefundPaid: 4000,
      );
      expect(summary.refundableShareAmount, 10000);
      expect(summary.shareToLoanAdjustment, 6000);
      expect(summary.loanAfterAdjustment, 0);
      expect(summary.netRefundPayable, 4000);
      expect(summary.isFullySettled, isTrue);
      expect(summary.netCashImpact, -4000);
    });

    test('blocks overpayment and extracts Member ID consistently', () {
      final overpaid = LoanRules.calculateExitSettlement(
        totalShareAmount: 5000,
        shareRefundPercentage: 100,
        remainingLoanBalance: 0,
        shareRefundPaid: 6000,
      );
      expect(overpaid.hasOverpayment, isTrue);
      expect(overpaid.isFullySettled, isFalse);

      expect(UserModel.extractMemberId('101', 'AEAB0001'), '101');
      expect(UserModel.extractMemberId('', 'AEAB0001'), '0001');
    });

    test('isolates financial records by internal Member ID when username is reused', () {
      final memberAShare = LedgerEntryModel(
        id: 's1',
        type: 'Share In',
        amount: 1000,
        principalAmount: 0,
        interestAmount: 0,
        feeAmount: 0,
        memberId: '0001',
        memberUsername: 'AEAB0001',
        memberName: 'Member A',
        monthKey: '2026-01',
        monthYear: 'Jan 2026',
        transactionRef: 'SHR1',
        status: 'Paid',
        remarks: '',
        recordedBy: 'AdminAEAB0000',
        paymentDate: DateTime(2026, 1, 10),
        createdAt: DateTime(2026, 1, 10),
      );
      expect(memberAShare.matchesMember(memberId: '0001', username: 'AEAB0001'), isTrue);
      expect(memberAShare.matchesMember(memberId: '0004', username: 'AEAB0001'), isFalse);

      final closedRetained = ClosedMemberModel(
        closureId: 'c1',
        ngoId: 'aeab',
        memberId: '0001',
        username: 'AEAB0001',
        memberName: 'Member A',
        contactNumber: '9999999999',
        email: '',
        membershipStartDate: DateTime(2025, 1, 1),
        closureDate: DateTime(2026, 12, 1),
        reasonForLeaving: 'Voluntary Withdrawal',
        totalSharesCount: 12,
        totalShareAmount: 12000,
        refundableShareAmount: 12000,
        originalLoanAmount: 0,
        totalEmiPaid: 0,
        remainingLoanAtExit: 0,
        otherDues: 0,
        finalLoanRepayment: 0,
        otherDuesPaid: 0,
        loanWriteOff: 0,
        writeOffReason: '',
        shareToLoanAdjustment: 0,
        shareRefundPaid: 12000,
        finalSettlementAmount: -12000,
        settlementStatus: 'Settled',
        financialRecordsStatus: 'Retained',
        closedBy: 'AdminAEAB0000',
        transactionRef: 'EXIT1',
      );
      expect(closedRetained.isEligibleForReuse, isTrue);
      expect(closedRetained.isUsernameReused, isFalse);

      final closedReused = ClosedMemberModel(
        closureId: 'c1',
        ngoId: 'aeab',
        memberId: '0001',
        username: 'AEAB0001',
        memberName: 'Member A',
        contactNumber: '9999999999',
        email: '',
        membershipStartDate: DateTime(2025, 1, 1),
        closureDate: DateTime(2026, 12, 1),
        reasonForLeaving: 'Voluntary Withdrawal',
        totalSharesCount: 12,
        totalShareAmount: 12000,
        refundableShareAmount: 12000,
        originalLoanAmount: 0,
        totalEmiPaid: 0,
        remainingLoanAtExit: 0,
        otherDues: 0,
        finalLoanRepayment: 0,
        otherDuesPaid: 0,
        loanWriteOff: 0,
        writeOffReason: '',
        shareToLoanAdjustment: 0,
        shareRefundPaid: 12000,
        finalSettlementAmount: -12000,
        settlementStatus: 'Settled',
        financialRecordsStatus: 'Retained',
        reusedByUsername: 'AEAB0001',
        reusedByMemberId: '0004',
        reassignedToName: 'Member C',
        closedBy: 'AdminAEAB0000',
        transactionRef: 'EXIT1',
      );
      expect(closedReused.isEligibleForReuse, isFalse);
      expect(closedReused.isUsernameReused, isTrue);
    });
  });
}
