import 'package:flutter/material.dart';
import '../../models/loan_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/loan_rules.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class EmiCollectionScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onDataChanged;

  const EmiCollectionScreen({
    super.key,
    required this.session,
    required this.onDataChanged,
  });

  @override
  State<EmiCollectionScreen> createState() => _EmiCollectionScreenState();
}

class _EmiCollectionScreenState extends State<EmiCollectionScreen> {
  final _service = FirestoreService();
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String _search = '';

  Future<void> _collectEmi(LoanModel loan, EmiDueSummary emiDue) async {
    final suggested = emiDue.suggestedCollectAmount > 0
        ? emiDue.suggestedCollectAmount
        : (loan.baseEmi > 0 ? loan.baseEmi : loan.remainingBalance);
    final amountCtrl = TextEditingController(text: suggested.toStringAsFixed(0));
    final feeCtrl = TextEditingController(text: '0');
    final remarksCtrl = TextEditingController();
    DateTime paymentDate = DateTime.now();
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
          final fee = double.tryParse(feeCtrl.text.trim()) ?? 0;
          final split = LoanRules.allocatePayment(
            totalReceived: amt,
            remainingPrincipal: loan.remainingBalance,
            feeAmount: fee,
          );
          final isForeclosure =
              (amt - fee) >= loan.remainingBalance - 0.01 && amt > 0;

          return AlertDialog(
            title: Text('Collect EMI — ${loan.memberName} (${loan.memberUsername})'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Month: ${AppFormatters.fullMonthYear(_selectedMonth)}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      'Remaining Principal: ${AppFormatters.currency(loan.remainingBalance)}',
                      style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                    ),
                    if (emiDue.totalDue > 0) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.pendingAmber.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'EMI Due: ${AppFormatters.currency(emiDue.totalDue)}'
                          '${emiDue.previousArrears > 0 ? '\n(${AppFormatters.currency(emiDue.previousArrears)} old + ${AppFormatters.currency(emiDue.currentMonthDue)} current)' : ''}',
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
                      onChanged: (_) => setLocal(() {}),
                      decoration: InputDecoration(
                        labelText: 'EMI Amount Received (₹) *',
                        helperText:
                            'Monthly EMI: ${AppFormatters.currency(loan.baseEmi)} (edit digits to pay extra or foreclose)',
                      ),
                      validator: (v) {
                        final n = double.tryParse(v?.trim() ?? '');
                        if (n == null || n <= 0) return 'Enter amount > 0';
                        if (n - fee > loan.remainingBalance + 0.01) {
                          return 'Exceeds remaining loan (${AppFormatters.currency(loan.remainingBalance)})';
                        }
                        return null;
                      },
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.done_all, size: 17),
                        label: Text(
                          'Pay Full Balance (${AppFormatters.currency(loan.remainingBalance)}) — Foreclose',
                        ),
                        onPressed: () {
                          amountCtrl.text =
                              (loan.remainingBalance + fee).toStringAsFixed(0);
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
                      decoration: const InputDecoration(labelText: 'Late Fee (₹)'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Principal Reduction: ${AppFormatters.currency(split.principalComponent)} • '
                      'Fee: ${AppFormatters.currency(split.feeComponent)}'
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
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  try {
                    final ref = await _service.recordEmiPayment(
                      ngoId: widget.session.ngoId,
                      loanId: loan.id,
                      memberUsername: loan.memberUsername,
                      memberName: loan.memberName,
                      memberId: loan.memberId,
                      totalReceived: double.parse(amountCtrl.text.trim()),
                      feeAmount: double.tryParse(feeCtrl.text.trim()) ?? 0,
                      monthDate: _selectedMonth,
                      paymentDate: paymentDate,
                      recordedBy: widget.session.username,
                      remarks: remarksCtrl.text,
                    );
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx, true);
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
                child: Text(isForeclosure ? 'Foreclose & Mark Paid' : 'Mark EMI Paid'),
              ),
            ],
          );
        },
      ),
    );
    amountCtrl.dispose();
    feeCtrl.dispose();
    remarksCtrl.dispose();
    if (saved == true) widget.onDataChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              MonthYearSelector(
                selectedMonth: _selectedMonth,
                label: AppFormatters.fullMonthYear(_selectedMonth),
                onChanged: (d) => setState(() => _selectedMonth = d),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search active loans by member name or username...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: StreamBuilder<List<LoanModel>>(
            stream: _service.streamLoans(widget.session.ngoId, status: 'Active'),
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text('Error: ${snap.error}'));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final loans = snap.data!.where((l) {
                if (_search.isEmpty) return true;
                return l.memberName.toLowerCase().contains(_search) ||
                    l.memberUsername.toLowerCase().contains(_search);
              }).toList();

              if (loans.isEmpty) {
                return const Center(child: Text('No active loans awaiting EMI collection.'));
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: loans.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final l = loans[i];
                  final emiDue = LoanRules.calculateEmiDue(
                    activeLoan: l,
                    targetMonth: _selectedMonth,
                  );
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFE3F2FD),
                        child: Icon(Icons.payments, color: AppTheme.primaryBlue),
                      ),
                      title: Text(
                        '${l.memberName} (${l.memberUsername})',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Remaining Loan: ${AppFormatters.currency(l.remainingBalance)} • '
                        'Monthly EMI: ${AppFormatters.currency(l.baseEmi)}\n'
                        '${emiDue.totalDue > 0 ? 'Due (${AppFormatters.monthYearLabel(_selectedMonth)}): ${AppFormatters.currency(emiDue.totalDue)}${emiDue.previousArrears > 0 ? ' (${AppFormatters.currency(emiDue.previousArrears)} old + ${AppFormatters.currency(emiDue.currentMonthDue)} current)' : ''}' : 'No overdue EMI for ${AppFormatters.monthYearLabel(_selectedMonth)}'}',
                        style: TextStyle(
                          color: emiDue.totalDue > 0
                              ? AppTheme.pendingAmber
                              : AppTheme.textSecondary,
                          fontWeight: emiDue.totalDue > 0
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryBlue),
                        onPressed: () => _collectEmi(l, emiDue),
                        child: Text(emiDue.totalDue > 0
                            ? 'Collect ${AppFormatters.currency(emiDue.totalDue)}'
                            : 'Collect EMI'),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
