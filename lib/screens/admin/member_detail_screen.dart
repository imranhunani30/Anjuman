import 'package:flutter/material.dart';
import '../../models/financial_settings_model.dart';
import '../../models/loan_model.dart';
import '../../models/transaction_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/loan_rules.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import 'member_exit_settlement_screen.dart';

class MemberDetailScreen extends StatefulWidget {
  final AuthSession session;
  final String memberUsername;
  final String memberId;
  final String userDocId;
  final bool usesMemberId;

  const MemberDetailScreen({
    super.key,
    required this.session,
    required this.memberUsername,
    this.memberId = '',
    this.userDocId = '',
    this.usesMemberId = false,
  });

  @override
  State<MemberDetailScreen> createState() => _MemberDetailScreenState();
}

class _MemberDetailScreenState extends State<MemberDetailScreen> {
  final _service = FirestoreService();

  Future<void> _openRecordShareDialog(
    UserModel member,
    FinancialSettingsModel settings,
  ) async {
    DateTime monthDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
    DateTime paymentDate = DateTime.now();
    final shares = await _service
        .streamMemberShares(widget.session.ngoId, member.username)
        .first;
    var due = LoanRules.calculateShareDue(
      memberJoinedAt: member.createdAt,
      targetMonth: monthDate,
      settings: settings,
      shareEntries: shares,
    );
    final initialAmount =
        due.totalDue > 0 ? due.totalDue : settings.defaultShareAmount;
    final amountCtrl = TextEditingController(
      text: initialAmount.toStringAsFixed(0),
    );
    final remarksCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    if (!mounted) {
      amountCtrl.dispose();
      remarksCtrl.dispose();
      return;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Record Monthly Share — ${member.name}'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Payment Month & Year',
                      style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                  const SizedBox(height: 4),
                  MonthYearSelector(
                    selectedMonth: monthDate,
                    label: AppFormatters.fullMonthYear(monthDate),
                    onChanged: (d) {
                      due = LoanRules.calculateShareDue(
                        memberJoinedAt: member.createdAt,
                        targetMonth: d,
                        settings: settings,
                        shareEntries: shares,
                      );
                      final nextAmt = due.totalDue > 0
                          ? due.totalDue
                          : settings.defaultShareAmount;
                      amountCtrl.text = nextAmt.toStringAsFixed(0);
                      setLocal(() => monthDate = d);
                    },
                  ),
                  if (due.totalDue > 0) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.pendingAmber.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Total Share Due: ${AppFormatters.currency(due.totalDue)}'
                        '${due.previousArrears > 0 ? '\n(${AppFormatters.currency(due.previousArrears)} old + ${AppFormatters.currency(due.currentMonthDue)} current)' : ''}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.pendingAmber,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Share Amount Received (₹) *',
                      helperText:
                          'Monthly Rate: ${AppFormatters.currency(settings.defaultShareAmount)} (digits editable)',
                    ),
                    validator: (v) {
                      final n = double.tryParse(v?.trim() ?? '');
                      if (n == null || n <= 0) return 'Enter a valid amount > 0';
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Payment Date'),
                    subtitle: Text(AppFormatters.dateShort(paymentDate)),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: paymentDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                      );
                      if (picked != null) setLocal(() => paymentDate = picked);
                    },
                  ),
                  TextFormField(
                    controller: remarksCtrl,
                    decoration: const InputDecoration(labelText: 'Remarks (Optional)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                try {
                  final ref = await _service.recordSharePayment(
                    ngoId: widget.session.ngoId,
                    memberUsername: member.username,
                    memberName: member.name,
                    memberId: member.memberId,
                    userDocId: member.docId,
                    amount: double.parse(amountCtrl.text.trim()),
                    monthDate: monthDate,
                    paymentDate: paymentDate,
                    recordedBy: widget.session.username,
                    remarks: remarksCtrl.text,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Share recorded (Ref: $ref)'),
                      backgroundColor: AppTheme.approveGreen,
                    ),
                  );
                } catch (e) {
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
                  );
                }
              },
              child: const Text('Save Share Entry'),
            ),
          ],
        ),
      ),
    );
    amountCtrl.dispose();
    remarksCtrl.dispose();
  }

  Future<void> _openRecordEmiDialog(
    UserModel member,
    LoanModel activeLoan,
  ) async {
    DateTime monthDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
    DateTime paymentDate = DateTime.now();
    var emiDue = LoanRules.calculateEmiDue(
      activeLoan: activeLoan,
      targetMonth: monthDate,
    );
    final suggested = emiDue.suggestedCollectAmount > 0
        ? emiDue.suggestedCollectAmount
        : (activeLoan.baseEmi > 0
            ? activeLoan.baseEmi
            : activeLoan.remainingBalance);
    final amountCtrl = TextEditingController(text: suggested.toStringAsFixed(0));
    final feeCtrl = TextEditingController(text: '0');
    final remarksCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final entered = double.tryParse(amountCtrl.text.trim()) ?? 0;
          final fee = double.tryParse(feeCtrl.text.trim()) ?? 0;
          final preview = LoanRules.allocatePayment(
            totalReceived: entered,
            remainingPrincipal: activeLoan.remainingBalance,
            feeAmount: fee,
          );
          final isForeclosure =
              (entered - fee) >= activeLoan.remainingBalance - 0.01 && entered > 0;

          return AlertDialog(
            title: Text('Record Monthly EMI — ${member.name}'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Active Loan: ${AppFormatters.currency(activeLoan.amount)} '
                            '(${activeLoan.tenureMonths} months, Interest-Free)',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                          ),
                          Text(
                            'Remaining Principal: ${AppFormatters.currency(activeLoan.remainingBalance)} • '
                            'Monthly EMI: ${AppFormatters.currency(activeLoan.baseEmi)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (emiDue.totalDue > 0)
                            Text(
                              'Due Now: ${AppFormatters.currency(emiDue.totalDue)}'
                              '${emiDue.previousArrears > 0 ? ' (${AppFormatters.currency(emiDue.previousArrears)} old + ${AppFormatters.currency(emiDue.currentMonthDue)} current)' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.pendingAmber,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('EMI Payment Month & Year',
                        style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                    const SizedBox(height: 4),
                    MonthYearSelector(
                      selectedMonth: monthDate,
                      label: AppFormatters.fullMonthYear(monthDate),
                      onChanged: (d) {
                        emiDue = LoanRules.calculateEmiDue(
                          activeLoan: activeLoan,
                          targetMonth: d,
                        );
                        amountCtrl.text = emiDue.suggestedCollectAmount.toStringAsFixed(0);
                        setLocal(() => monthDate = d);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setLocal(() {}),
                      decoration: const InputDecoration(
                        labelText: 'EMI Amount Received (₹) *',
                        helperText: 'Edit digits to pay partial, extra, or foreclose full balance',
                      ),
                      validator: (v) {
                        final n = double.tryParse(v?.trim() ?? '');
                        if (n == null || n <= 0) return 'Enter a valid amount > 0';
                        if (n - fee > activeLoan.remainingBalance + 0.01) {
                          return 'Exceeds remaining balance (${AppFormatters.currency(activeLoan.remainingBalance)})';
                        }
                        return null;
                      },
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.done_all, size: 17),
                        label: Text(
                          'Pay Full Balance (${AppFormatters.currency(activeLoan.remainingBalance)}) — Foreclose',
                        ),
                        onPressed: () {
                          amountCtrl.text =
                              (activeLoan.remainingBalance + fee).toStringAsFixed(0);
                          if (remarksCtrl.text.trim().isEmpty) {
                            remarksCtrl.text = 'Loan Foreclosure';
                          }
                          setLocal(() {});
                        },
                      ),
                    ),
                    TextFormField(
                      controller: feeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setLocal(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Late Fee / Other Charge (₹)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Principal Reduction: ${AppFormatters.currency(preview.principalComponent)} '
                      '+ Fee ${AppFormatters.currency(preview.feeComponent)}'
                      '${isForeclosure ? '\nLoan will be marked COMPLETED (Foreclosed)!' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isForeclosure
                            ? AppTheme.approveGreen
                            : AppTheme.primaryTeal,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Payment Date'),
                      subtitle: Text(AppFormatters.dateShort(paymentDate)),
                      trailing: const Icon(Icons.calendar_today),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: paymentDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) setLocal(() => paymentDate = picked);
                      },
                    ),
                    TextFormField(
                      controller: remarksCtrl,
                      decoration: const InputDecoration(labelText: 'Remarks (Optional)'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  try {
                    final ref = await _service.recordEmiPayment(
                      ngoId: widget.session.ngoId,
                      loanId: activeLoan.id,
                      memberUsername: member.username,
                      memberName: member.name,
                      memberId: member.memberId,
                      userDocId: member.docId,
                      totalReceived: double.parse(amountCtrl.text.trim()),
                      feeAmount: double.tryParse(feeCtrl.text.trim()) ?? 0,
                      monthDate: monthDate,
                      paymentDate: paymentDate,
                      recordedBy: widget.session.username,
                      remarks: remarksCtrl.text,
                    );
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('EMI recorded (Ref: $ref)'),
                        backgroundColor: AppTheme.approveGreen,
                      ),
                    );
                  } catch (e) {
                    if (!ctx.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
                    );
                  }
                },
                child: const Text('Save EMI Entry'),
              ),
            ],
          );
        },
      ),
    );
    amountCtrl.dispose();
    feeCtrl.dispose();
    remarksCtrl.dispose();
  }

  Future<void> _reverseShareEntry(LedgerEntryModel entry) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reverse Share Entry?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'This creates an authorised reversal ledger entry for '
              '${AppFormatters.currency(entry.amount)} (${entry.monthYear}) '
              'instead of overwriting financial records.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Reversal Reason *'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.declineRed),
            onPressed: () {
              if (reasonCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Confirm Reversal'),
          ),
        ],
      ),
    );
    if (ok != true) {
      reasonCtrl.dispose();
      return;
    }
    try {
      await _service.reverseShareTransaction(
        ngoId: widget.session.ngoId,
        shareDocId: entry.id,
        reason: reasonCtrl.text,
        reversedBy: widget.session.username,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Share entry reversed and logged.'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      reasonCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Member Details — ${widget.memberUsername}')),
      body: StreamBuilder<UserModel?>(
        stream: _service.streamMember(
          widget.session.ngoId,
          widget.memberUsername,
          userDocId: widget.userDocId,
          memberId: widget.memberId,
        ),
        builder: (context, memberSnap) {
          if (memberSnap.hasError) {
            return Center(child: Text('Error: ${memberSnap.error}'));
          }
          if (!memberSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final member = memberSnap.data;
          if (member == null) {
            return const Center(child: Text('Member not found.'));
          }

          return StreamBuilder<FinancialSettingsModel>(
            stream: _service.streamFinancialSettings(widget.session.ngoId),
            builder: (context, settingsSnap) {
              final settings =
                  settingsSnap.data ?? FinancialSettingsModel.defaults();

              return StreamBuilder<List<LoanModel>>(
                stream: _service.streamLoans(
                  widget.session.ngoId,
                  memberUsername: member.username,
                  memberId: member.memberId,
                  usesMemberId: member.usesMemberId,
                ),
                builder: (context, loansSnap) {
                  final loans = loansSnap.data ?? [];
                  final activeLoans =
                      loans.where((l) => l.status == 'Active').toList();

                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Action buttons
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _openRecordShareDialog(member, settings),
                              icon: const Icon(Icons.savings),
                              label: const Text('Record Monthly Share'),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryBlue,
                              ),
                              onPressed: activeLoans.isEmpty
                                  ? null
                                  : () => _openRecordEmiDialog(
                                        member,
                                        activeLoans.first,
                                      ),
                              icon: const Icon(Icons.payments),
                              label: const Text('Record Monthly EMI'),
                            ),
                            if (member.status != 'Closed')
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.declineRed,
                                ),
                                onPressed: () async {
                                  final closed = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          MemberExitSettlementScreen(
                                        session: widget.session,
                                        memberUsername: member.username,
                                        memberId: member.memberId,
                                        userDocId: member.docId,
                                      ),
                                    ),
                                  );
                                  if (closed == true && context.mounted) {
                                    Navigator.pop(context);
                                  }
                                },
                                icon: const Icon(Icons.person_off),
                                label: const Text(
                                  'Remove Member / Close Membership',
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Financial Summary
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final cols = constraints.maxWidth > 800 ? 4 : 2;
                            final w = (constraints.maxWidth - (12 * (cols - 1))) / cols;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                SizedBox(
                                  width: w,
                                  child: SummaryMetricCard(
                                    title: 'Total Shares',
                                    value: '${member.totalSharesCount}',
                                    icon: Icons.confirmation_number_outlined,
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: SummaryMetricCard(
                                    title: 'Total Share Contributed',
                                    value: AppFormatters.currency(member.totalShareAmount),
                                    icon: Icons.savings,
                                    color: AppTheme.approveGreen,
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: SummaryMetricCard(
                                    title: 'Total EMI Paid',
                                    value: AppFormatters.currency(member.totalEmiPaid),
                                    icon: Icons.payments,
                                    color: AppTheme.primaryBlue,
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: SummaryMetricCard(
                                    title: 'Remaining Loan Balance',
                                    value: AppFormatters.currency(
                                        member.remainingLoanBalance),
                                    icon: Icons.account_balance,
                                    color: AppTheme.pendingAmber,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),

                        // Personal Info Card
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Personal Information',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                                const Divider(),
                                _infoRow('Full Name', member.name),
                                _infoRow('Member ID', member.memberId),
                                _infoRow('Username', member.username),
                                _infoRow('Anjuman', member.anjumanName.isEmpty ? widget.session.anjumanName : member.anjumanName),
                                _infoRow('Contact Number', member.contactNumber),
                                _infoRow('Email ID', member.email.isEmpty ? '-' : member.email),
                                _infoRow('Date of Birth', member.dob.isEmpty ? '-' : member.dob),
                                _infoRow('Gender', member.gender.isEmpty ? '-' : member.gender),
                                _infoRow('Address', '${member.address} ${member.city} ${member.state}'.trim()),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Current Loan Details
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Current Loan Details',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                                const Divider(),
                                if (loans.isEmpty)
                                  const Text('No loan history for this member.')
                                else
                                  ...loans.map(
                                    (l) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        '${AppFormatters.currency(l.amount)} (${l.tenureMonths} months)',
                                        style: const TextStyle(fontWeight: FontWeight.w600),
                                      ),
                                      subtitle: Text(
                                        'Remaining: ${AppFormatters.currency(l.remainingBalance)} • '
                                        'Monthly EMI: ${AppFormatters.currency(l.baseEmi)} • '
                                        'Principal Paid: ${AppFormatters.currency(l.principalPaid)}',
                                      ),
                                      trailing: StatusBadge(status: l.status),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Share Contribution History
                        const Text(
                          'Share Contribution History',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<List<LedgerEntryModel>>(
                          stream: _service.streamMemberShares(
                            widget.session.ngoId,
                            member.username,
                            memberId: member.memberId,
                            usesMemberId: member.usesMemberId,
                          ),
                          builder: (context, shareSnap) {
                            final entries = shareSnap.data ?? [];
                            if (entries.isEmpty) {
                              return const Card(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Text('No share contributions recorded yet.'),
                                ),
                              );
                            }
                            return Column(
                              children: entries
                                  .map(
                                    (e) => Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: ListTile(
                                        leading: Icon(
                                          Icons.savings,
                                          color: e.status == 'Reversed'
                                              ? AppTheme.declineRed
                                              : AppTheme.approveGreen,
                                        ),
                                        title: Text(
                                          '${e.monthYear} — ${AppFormatters.currency(e.amount)}',
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                        subtitle: Text(
                                          'Date: ${AppFormatters.dateShort(e.paymentDate)} • '
                                          'Ref: ${e.transactionRef}'
                                          '${e.remarks.isNotEmpty ? ' • ${e.remarks}' : ''}',
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            StatusBadge(status: e.status),
                                            if (e.status != 'Reversed')
                                              IconButton(
                                                icon: const Icon(Icons.undo,
                                                    color: AppTheme.declineRed),
                                                tooltip: 'Reverse / Adjust',
                                                onPressed: () => _reverseShareEntry(e),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            );
                          },
                        ),
                        const SizedBox(height: 16),

                        // EMI Payment History
                        const Text(
                          'EMI Payment History',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<List<LedgerEntryModel>>(
                          stream: _service.streamMemberLoanPayments(
                            widget.session.ngoId,
                            member.username,
                            memberId: member.memberId,
                            usesMemberId: member.usesMemberId,
                          ),
                          builder: (context, emiSnap) {
                            final entries = emiSnap.data ?? [];
                            if (entries.isEmpty) {
                              return const Card(
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Text('No EMI payments recorded yet.'),
                                ),
                              );
                            }
                            return Column(
                              children: entries
                                  .map(
                                    (e) => Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: ListTile(
                                        leading: const Icon(Icons.payments,
                                            color: AppTheme.primaryBlue),
                                        title: Text(
                                          '${e.monthYear} — ${AppFormatters.currency(e.amount)}',
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                        subtitle: Text(
                                          'Principal: ${AppFormatters.currency(e.principalAmount)} • '
                                          'Fee: ${AppFormatters.currency(e.feeAmount)}\n'
                                          'Date: ${AppFormatters.dateShort(e.paymentDate)} • Ref: ${e.transactionRef}',
                                        ),
                                        trailing: StatusBadge(status: e.status),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            );
                          },
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(value.isEmpty ? '-' : value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
