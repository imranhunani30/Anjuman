import 'package:flutter/material.dart';
import '../../models/loan_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class LoanManagementScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onDataChanged;

  const LoanManagementScreen({
    super.key,
    required this.session,
    required this.onDataChanged,
  });

  @override
  State<LoanManagementScreen> createState() => _LoanManagementScreenState();
}

class _LoanManagementScreenState extends State<LoanManagementScreen> {
  final _service = FirestoreService();
  String _statusFilter = 'Active';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: ['Active', 'Completed', 'All'].map((s) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(s),
                  selected: _statusFilter == s,
                  onSelected: (_) => setState(() => _statusFilter = s),
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<LoanModel>>(
            stream: _service.streamLoans(
              widget.session.ngoId,
              status: _statusFilter == 'All' ? null : _statusFilter,
            ),
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text('Error: ${snap.error}'));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final loans = snap.data!
                  .where((l) => l.status == 'Active' || l.status == 'Completed')
                  .toList();

              if (loans.isEmpty) {
                return Center(child: Text('No $_statusFilter loans found.'));
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: loans.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final l = loans[i];
                  return Card(
                    child: ExpansionTile(
                      title: Text(
                        '${l.memberName} (${l.memberUsername}) — ${AppFormatters.currency(l.amount)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Remaining: ${AppFormatters.currency(l.remainingBalance)} • '
                        'EMI: ${AppFormatters.currency(l.baseEmi)} • '
                        'Interest: ${l.interestRatePercent}%',
                      ),
                      trailing: StatusBadge(status: l.status),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Principal Paid: ${AppFormatters.currency(l.principalPaid)} • '
                                'Interest Paid: ${AppFormatters.currency(l.interestPaid)} • '
                                'Fees Paid: ${AppFormatters.currency(l.feePaid)}',
                                style: const TextStyle(fontWeight: FontWeight.w500),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'EMI Repayment Schedule',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primaryTeal,
                                ),
                              ),
                              const SizedBox(height: 4),
                              if (l.schedule.isEmpty)
                                const Text('No schedule generated (legacy loan).')
                              else
                                ...l.schedule.map(
                                  (inst) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      'Installment #${inst.installmentNumber} (${inst.monthKey})',
                                    ),
                                    subtitle: Text(
                                      'Due: ${AppFormatters.dateShort(inst.dueDate)} • '
                                      'Principal: ${AppFormatters.currency(inst.principalComponent)} + '
                                      'Interest: ${AppFormatters.currency(inst.interestComponent)}',
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          AppFormatters.currency(inst.emiAmount),
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                        ),
                                        const SizedBox(width: 8),
                                        StatusBadge(status: inst.status),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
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
