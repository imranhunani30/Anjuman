import 'package:flutter_test/flutter_test.dart';
import 'package:ngo_app/models/financial_settings_model.dart';
import 'package:ngo_app/services/loan_calculator.dart';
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

  group('LoanCalculator', () {
    final settings = FinancialSettingsModel(
      defaultShareAmount: 500,
      shareEffectiveDate: DateTime(2026, 1, 1),
      emiCalculationMode: 'reducing_interest',
      interestRatePercent: 12,
      defaultRepaymentMonths: 12,
      minLoanAmount: 5000,
      maxLoanAmount: 50000,
      maxActiveLoansPerMember: 1,
      minSharesRequiredForLoan: 3,
      requireSufficientAnjumanBalance: true,
    );

    test('splits EMI payment into interest, fee, and principal components', () {
      final breakdown = LoanCalculator.splitPayment(
        totalReceived: 2200,
        remainingPrincipal: 10000,
        annualInterestRatePercent: 12,
        emiCalculationMode: 'reducing_interest',
        feeAmount: 50,
      );
      expect(breakdown.feeComponent, 50);
      expect(breakdown.interestComponent, 100);
      expect(breakdown.principalComponent, 2050);
    });

    test('blocks eligibility when active loan exists or balance insufficient', () {
      final blockedByActive = LoanCalculator.checkEligibility(
        settings: settings,
        anjumanAvailableBalance: 100000,
        memberActiveLoanCount: 1,
        memberPendingLoanCount: 0,
        memberSharesCount: 5,
        requestedAmount: 20000,
      );
      expect(blockedByActive.eligible, isFalse);

      final blockedByBalance = LoanCalculator.checkEligibility(
        settings: settings,
        anjumanAvailableBalance: 10000,
        memberActiveLoanCount: 0,
        memberPendingLoanCount: 0,
        memberSharesCount: 5,
        requestedAmount: 20000,
      );
      expect(blockedByBalance.eligible, isFalse);

      final allowed = LoanCalculator.checkEligibility(
        settings: settings,
        anjumanAvailableBalance: 40000,
        memberActiveLoanCount: 0,
        memberPendingLoanCount: 0,
        memberSharesCount: 5,
        requestedAmount: 20000,
      );
      expect(allowed.eligible, isTrue);
    });

    test('generates full repayment schedule matching principal sum', () {
      final schedule = LoanCalculator.generateSchedule(
        principal: 12000,
        tenureMonths: 12,
        settings: settings,
        startDate: DateTime(2026, 1, 1),
      );
      expect(schedule.length, 12);
      final totalPrincipal = schedule.fold<double>(
        0,
        (sum, item) => sum + item.principalComponent,
      );
      expect(totalPrincipal.round(), 12000);
    });
  });
}
