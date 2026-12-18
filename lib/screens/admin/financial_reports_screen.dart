import 'package:flutter/material.dart';
import '../../models/transaction_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class FinancialReportsScreen extends StatefulWidget {
  final String ngoId;
  const FinancialReportsScreen({super.key, required this.ngoId});

  @override
  State<FinancialReportsScreen> createState() => _FinancialReportsScreenState();
}

class _FinancialReportsScreenState extends State<FinancialReportsScreen> {
  final _service = FirestoreService();
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _filterByMonth = true;
  String _selectedMember = 'All';
  String _selectedType = 'All';
  List<UserModel> _defaulters = [];
  bool _loadingDefaulters = true;

  @override
  void initState() {
    super.initState();
    _loadDefaulters();
  }

  Future<void> _loadDefaulters() async {
    setState(() => _loadingDefaulters = true);
    try {
      final list = await _service.getDefaulters(widget.ngoId, _selectedMonth);
      if (!mounted) return;
      setState(() {
        _defaulters = list;
        _loadingDefaulters = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingDefaulters = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<UserModel>>(
      stream: _service.streamMembers(widget.ngoId),
      builder: (context, membersSnap) {
        final members = membersSnap.data ?? [];
        return StreamBuilder<List<LedgerEntryModel>>(
          stream: _service.streamLedger(widget.ngoId),
          builder: (context, ledgerSnap) {
            if (ledgerSnap.hasError) {
              return Center(child: Text('Error: ${ledgerSnap.error}'));
            }
            if (!ledgerSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final allEntries = ledgerSnap.data!;
            final filtered = allEntries.where((e) {
              if (_filterByMonth &&
                  !AppFormatters.matchesMonth(e.monthKey, e.monthYear, _selectedMonth)) {
                return false;
              }
              if (_selectedMember != 'All') {
                UserModel? matchedMember;
                for (final m in members) {
                  if (m.memberId == _selectedMember) {
                    matchedMember = m;
                    break;
                  }
                }
                final fallbackUname = matchedMember?.username ?? '';
                if (!e.matchesMember(
                  memberId: _selectedMember,
                  username: fallbackUname,
                )) {
                  return false;
                }
              }
              if (_selectedType != 'All' && e.type != _selectedType) {
                return false;
              }
              return true;
            }).toList();

            double shareTotal = 0;
            double emiTotal = 0;
            double loanOutTotal = 0;
            double reversalTotal = 0;

            for (final e in filtered) {
              if (e.type == 'Share In') {
                shareTotal += e.amount;
              } else if (e.type == 'EMI In') {
                emiTotal += e.amount;
              } else if (e.type == 'Loan Out') {
                loanOutTotal += e.amount.abs();
              } else if (e.type == 'Reversal' || e.type == 'Adjustment') {
                reversalTotal += e.amount;
              }
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Financial Reports & Ledger',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),

                  // Filters
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                            label: const Text('Filter by Month/Year'),
                            selected: _filterByMonth,
                            onSelected: (v) => setState(() => _filterByMonth = v),
                          ),
                          if (_filterByMonth)
                            MonthYearSelector(
                              selectedMonth: _selectedMonth,
                              label: AppFormatters.fullMonthYear(_selectedMonth),
                              onChanged: (d) {
                                setState(() => _selectedMonth = d);
                                _loadDefaulters();
                              },
                            ),
                          SizedBox(
                            width: 210,
                            child: DropdownButtonFormField<String>(
                              value: _selectedMember,
                              decoration: const InputDecoration(labelText: 'Member'),
                              items: [
                                const DropdownMenuItem(value: 'All', child: Text('All Members')),
                                ...members.map(
                                  (m) => DropdownMenuItem(
                                    value: m.memberId,
                                    child: Text('${m.name} (ID ${m.memberId} • ${m.username})'),
                                  ),
                                ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedMember = v ?? 'All'),
                            ),
                          ),
                          SizedBox(
                            width: 200,
                            child: DropdownButtonFormField<String>(
                              value: _selectedType,
                              decoration: const InputDecoration(labelText: 'Transaction Type'),
                              items: const [
                                DropdownMenuItem(value: 'All', child: Text('All Types')),
                                DropdownMenuItem(value: 'Share In', child: Text('Share In')),
                                DropdownMenuItem(value: 'EMI In', child: Text('EMI In')),
                                DropdownMenuItem(value: 'Loan Out', child: Text('Loan Disbursed')),
                                DropdownMenuItem(value: 'Reversal', child: Text('Reversals')),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selectedType = v ?? 'All'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Filtered Summary Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth > 900 ? 4 : 2;
                      final w = (constraints.maxWidth - (12 * (cols - 1))) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: w,
                            child: SummaryMetricCard(
                              title: 'Shares Received',
                              value: AppFormatters.currency(shareTotal),
                              icon: Icons.savings,
                              color: AppTheme.approveGreen,
                            ),
                          ),
                          SizedBox(
                            width: w,
                            child: SummaryMetricCard(
                              title: 'EMIs Received',
                              value: AppFormatters.currency(emiTotal),
                              icon: Icons.payments,
                              color: AppTheme.primaryBlue,
                            ),
                          ),
                          SizedBox(
                            width: w,
                            child: SummaryMetricCard(
                              title: 'Loans Disbursed',
                              value: AppFormatters.currency(loanOutTotal),
                              icon: Icons.outbox,
                              color: AppTheme.pendingAmber,
                            ),
                          ),
                          SizedBox(
                            width: w,
                            child: SummaryMetricCard(
                              title: 'Net Movement',
                              value: AppFormatters.currency(
                                  shareTotal + emiTotal - loanOutTotal + reversalTotal),
                              icon: Icons.account_balance_wallet,
                              color: AppTheme.primaryTeal,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),

                  // Defaulters Section
                  Text(
                    'Monthly Share Defaulters (${AppFormatters.monthYearLabel(_selectedMonth)}): ${_defaulters.length}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.declineRed,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_loadingDefaulters)
                    const LinearProgressIndicator()
                  else if (_defaulters.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text('All members have paid shares for this month!'),
                      ),
                    )
                  else
                    Card(
                      child: Column(
                        children: _defaulters
                            .map(
                              (m) => ListTile(
                                leading: const Icon(Icons.warning_amber,
                                    color: AppTheme.declineRed),
                                title: Text('${m.name} (${m.username})'),
                                subtitle: Text(m.contactNumber),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  const SizedBox(height: 18),

                  Text(
                    'Traceable Financial Entries (${filtered.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (filtered.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No ledger transactions match the selected filters.'),
                      ),
                    )
                  else
                    ...filtered.map(
                      (e) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(
                            e.amount >= 0 ? Icons.arrow_downward : Icons.arrow_upward,
                            color: e.amount >= 0
                                ? AppTheme.approveGreen
                                : AppTheme.declineRed,
                          ),
                          title: Text(
                            '${e.type} • ${e.memberName} (${e.memberUsername})',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Ref: ${e.transactionRef} • Date: ${AppFormatters.dateShort(e.paymentDate)}'
                            '${e.type == 'EMI In' ? '\nPrincipal: ${AppFormatters.currency(e.principalAmount)}, Fee: ${AppFormatters.currency(e.feeAmount)}' : ''}'
                            '${e.remarks.isNotEmpty ? '\nRemarks: ${e.remarks}' : ''}',
                          ),
                          trailing: Text(
                            AppFormatters.currency(e.amount),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: e.amount >= 0
                                  ? AppTheme.approveGreen
                                  : AppTheme.declineRed,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
