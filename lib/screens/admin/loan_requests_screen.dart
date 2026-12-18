import 'package:flutter/material.dart';
import '../../models/loan_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class LoanRequestsScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onDataChanged;

  const LoanRequestsScreen({
    super.key,
    required this.session,
    required this.onDataChanged,
  });

  @override
  State<LoanRequestsScreen> createState() => _LoanRequestsScreenState();
}

class _LoanRequestsScreenState extends State<LoanRequestsScreen> {
  final _service = FirestoreService();
  String _filter = 'Pending';
  bool _processing = false;

  Future<void> _approve(LoanModel loan) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve & Disburse Loan?'),
        content: Text(
          'Approve ${AppFormatters.currency(loan.amount)} for '
          '${loan.memberName} (${loan.memberUsername})?\n\n'
          'This will deduct ${AppFormatters.currency(loan.amount)} from the Anjuman '
          'available balance, create the EMI repayment schedule, and record the disbursement in the ledger.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.approveGreen),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Approve & Disburse'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _processing = true);
    try {
      await _service.approveAndDisburseLoan(
        ngoId: widget.session.ngoId,
        loanId: loan.id,
        approvedBy: widget.session.username,
      );
      widget.onDataChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Loan approved, disbursed, and EMI schedule created.'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _decline(LoanModel loan) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Decline Loan Request?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Decline loan request of ${AppFormatters.currency(loan.amount)} from '
              '${loan.memberName} (${loan.memberUsername})?',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Decline Reason (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.declineRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
    if (confirm != true) {
      reasonCtrl.dispose();
      return;
    }

    setState(() => _processing = true);
    try {
      await _service.declineLoan(
        ngoId: widget.session.ngoId,
        loanId: loan.id,
        declinedBy: widget.session.username,
        reason: reasonCtrl.text,
      );
      widget.onDataChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Loan request declined.'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      reasonCtrl.dispose();
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['Pending', 'Active', 'Declined', 'All'].map((s) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s),
                    selected: _filter == s,
                    onSelected: (_) => setState(() => _filter = s),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        if (_processing) const LinearProgressIndicator(),
        Expanded(
          child: StreamBuilder<List<LoanModel>>(
            stream: _service.streamLoans(
              widget.session.ngoId,
              status: _filter == 'All' ? null : _filter,
            ),
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text('Error: ${snap.error}'));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final loans = snap.data!;
              if (loans.isEmpty) {
                return Center(child: Text('No $_filter loan requests.'));
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: loans.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final l = loans[i];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${l.memberName} (${l.memberUsername})',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              StatusBadge(status: l.status),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Anjuman: ${l.anjumanName.isEmpty ? widget.session.anjumanName : l.anjumanName}',
                          ),
                          Text(
                            'Requested Amount: ${AppFormatters.currency(l.amount)} • '
                            'Tenure: ${l.tenureMonths} months • '
                            'Monthly EMI: ${AppFormatters.currency(l.baseEmi)} (Interest-Free)',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Applied on: ${AppFormatters.dateTimeShort(l.requestedAt)}'
                            '${l.purpose.isNotEmpty ? ' • Purpose: ${l.purpose}' : ''}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          if (l.declineReason.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Decline Reason: ${l.declineReason}',
                                style: const TextStyle(
                                  color: AppTheme.declineRed,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          if (l.status == 'Pending') ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.approveGreen,
                                  ),
                                  onPressed: _processing ? null : () => _approve(l),
                                  icon: const Icon(Icons.check, size: 18),
                                  label: const Text('Approve'),
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.declineRed,
                                  ),
                                  onPressed: _processing ? null : () => _decline(l),
                                  icon: const Icon(Icons.close, size: 18),
                                  label: const Text('Decline'),
                                ),
                              ],
                            ),
                          ],
                        ],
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
