import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../models/closed_member_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import 'members_list_screen.dart';

class ClosedMembersScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onDataChanged;

  const ClosedMembersScreen({
    super.key,
    required this.session,
    required this.onDataChanged,
  });

  @override
  State<ClosedMembersScreen> createState() => _ClosedMembersScreenState();
}

class _ClosedMembersScreenState extends State<ClosedMembersScreen> {
  final _service = FirestoreService();
  String _search = '';
  String _filter = 'All';

  Future<void> _confirmDeleteRecords(ClosedMemberModel c) async {
    final step1 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Financial Records from Database'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are about to permanently delete eligible financial records for:',
              style: TextStyle(color: Colors.grey.shade800),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.declineRed.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.declineRed.withOpacity(0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.memberName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Original Member ID: ${c.memberId}  •  Username: ${c.username}',
                  ),
                  Text('Settlement Status: ${c.settlementStatus}'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '• Only eligible Share, Loan, EMI Payment, and Notification records linked to this Member ID will be permanently deleted.\n'
              '• Any new member who reused this username has a separate internal Member ID and will NOT be affected.\n'
              '• The Anjuman fund balance and anonymised accounting audit history remain accurate.',
              style: TextStyle(fontSize: 12.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.declineRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue to Final Confirmation'),
          ),
        ],
      ),
    );

    if (step1 != true || !mounted) return;

    final verifyCtrl = TextEditingController();
    String? errorMsg;
    final step2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Confirm Permanent Deletion'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Type ${c.username} below to permanently delete financial records for ${c.memberName} (Member ID ${c.memberId}).',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: verifyCtrl,
                decoration: InputDecoration(
                  labelText: 'Confirm Username (${c.username})',
                  errorText: errorMsg,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.declineRed,
              ),
              onPressed: () {
                if (verifyCtrl.text.trim().toLowerCase() !=
                    c.username.toLowerCase()) {
                  setDlgState(
                    () => errorMsg = 'Username does not match ${c.username}',
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Delete Permanently'),
            ),
          ],
        ),
      ),
    );
    verifyCtrl.dispose();

    if (step2 != true || !mounted) return;

    try {
      final deletedCount = await _service.deleteClosedMemberFinancialRecords(
        ngoId: widget.session.ngoId,
        closureId: c.closureId,
        performedBy: widget.session.username,
      );
      if (!mounted) return;
      widget.onDataChanged();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted $deletedCount financial record(s) for ${c.memberName} (Member ID ${c.memberId}). Fund balance preserved.',
          ),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delete failed: $e'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
    }
  }

  void _showUsernameHistoryDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Username Assignment History'),
        content: SizedBox(
          width: 520,
          height: 380,
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _service.streamUsernameHistory(widget.session.ngoId),
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text('Error: ${snap.error}'));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final logs = snap.data!;
              if (logs.isEmpty) {
                return const Center(
                  child: Text('No username assignment history recorded yet.'),
                );
              }
              return ListView.separated(
                itemCount: logs.length,
                separatorBuilder: (_, __) => const Divider(height: 12),
                itemBuilder: (context, i) {
                  final l = logs[i];
                  final action = (l['action'] ?? '').toString();
                  final uname = (l['username'] ?? '').toString();
                  final memId = (l['memberId'] ?? '').toString();
                  final memName = (l['memberName'] ?? '').toString();
                  final prevId = (l['previousMemberId'] ?? '').toString();
                  final date = parseFirestoreDate(l['assignedAt']);
                  final by = (l['assignedBy'] ?? '').toString();
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      action == 'ReleasedOnClosure'
                          ? Icons.lock_open
                          : action == 'ReusedReleasedUsername'
                              ? Icons.swap_horiz
                              : Icons.person_add,
                      color: action == 'ReleasedOnClosure'
                          ? AppTheme.pendingAmber
                          : AppTheme.primaryTeal,
                    ),
                    title: Text(
                      '$uname → $memName (Member ID: $memId)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '$action${prevId.isNotEmpty && prevId != memId ? ' (from ID $prevId)' : ''}\n'
                      '${AppFormatters.dateShort(date)} • By: $by',
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showSettlementDetailsDialog(ClosedMemberModel c) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${c.memberName} • Settlement History'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detailRow('Original Member ID', '${c.memberId} (Permanent)'),
              _detailRow('Released Username', c.username),
              _detailRow(
                'Contact',
                c.contactNumber.isEmpty ? '-' : c.contactNumber,
              ),
              _detailRow('Start Date', AppFormatters.dateShort(c.membershipStartDate)),
              _detailRow('Closure Date', AppFormatters.dateShort(c.closureDate)),
              _detailRow('Reason for Leaving', c.reasonForLeaving),
              const Divider(),
              _detailRow('Total Shares', '${c.totalSharesCount}'),
              _detailRow(
                'Share Contributed',
                AppFormatters.currency(c.totalShareAmount),
              ),
              _detailRow(
                'Refundable Share Amount',
                AppFormatters.currency(c.refundableShareAmount),
              ),
              _detailRow(
                'Original Loan Amount',
                AppFormatters.currency(c.originalLoanAmount),
              ),
              _detailRow(
                'Total EMI Paid',
                AppFormatters.currency(c.totalEmiPaid),
              ),
              _detailRow(
                'Remaining Loan at Exit',
                AppFormatters.currency(c.remainingLoanAtExit),
              ),
              _detailRow(
                'Share-to-Loan Adjustment',
                AppFormatters.currency(c.shareToLoanAdjustment),
              ),
              _detailRow(
                'Final Loan Repayment',
                AppFormatters.currency(c.finalLoanRepayment),
              ),
              if (c.loanWriteOff > 0) ...[
                _detailRow(
                  'Loan Write-Off',
                  AppFormatters.currency(c.loanWriteOff),
                ),
                _detailRow('Write-Off Reason', c.writeOffReason),
              ],
              if (c.otherDues > 0)
                _detailRow(
                  'Other Dues Paid',
                  AppFormatters.currency(c.otherDuesPaid),
                ),
              _detailRow(
                'Share Refund Paid',
                AppFormatters.currency(c.shareRefundPaid),
              ),
              _detailRow(
                'Net Cash Settlement',
                AppFormatters.currency(c.finalSettlementAmount),
              ),
              const Divider(),
              _detailRow('Settlement Status', c.settlementStatus),
              _detailRow('Financial Records', c.financialRecordsStatus),
              if (c.recordsDeletedAt != null)
                _detailRow(
                  'Records Deleted On',
                  AppFormatters.dateShort(c.recordsDeletedAt!),
                ),
              _detailRow(
                'Username Reuse',
                c.isUsernameReused
                    ? 'Reused by ${c.reassignedToName} (New Member ID: ${c.reusedByMemberId})'
                    : 'Available for Reuse',
              ),
              if (c.reassignedAt != null)
                _detailRow(
                  'Username Reused On',
                  AppFormatters.dateShort(c.reassignedAt!),
                ),
              _detailRow('Transaction Ref', c.transactionRef),
              _detailRow('Closed By', c.closedBy),
              if (c.remarks.isNotEmpty) _detailRow('Remarks', c.remarks),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 152,
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              val,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText:
                            'Search closed members by name, Member ID, or username...',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) =>
                          setState(() => _search = v.trim().toLowerCase()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _showUsernameHistoryDialog,
                    icon: const Icon(Icons.history),
                    label: const Text('Username History'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    'All',
                    'Username Available',
                    'Username Reused',
                    'Records Retained',
                    'Records Deleted',
                  ]
                      .map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(f),
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<ClosedMemberModel>>(
            stream: _service.streamClosedMembers(widget.session.ngoId),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    'Error loading closed members: ${snapshot.error}',
                    style: const TextStyle(color: AppTheme.declineRed),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final items = snapshot.data!.where((c) {
                if (_search.isNotEmpty) {
                  final match =
                      c.memberName.toLowerCase().contains(_search) ||
                      c.username.toLowerCase().contains(_search) ||
                      c.memberId.toLowerCase().contains(_search) ||
                      c.reassignedToName.toLowerCase().contains(_search) ||
                      c.reusedByMemberId.toLowerCase().contains(_search);
                  if (!match) return false;
                }
                switch (_filter) {
                  case 'Username Available':
                    return c.isEligibleForReuse;
                  case 'Username Reused':
                    return c.isUsernameReused;
                  case 'Records Retained':
                    return !c.isRecordsDeleted;
                  case 'Records Deleted':
                    return c.isRecordsDeleted;
                  default:
                    return true;
                }
              }).toList();

              if (items.isEmpty) {
                return const Center(
                  child: Text('No closed or former members found.'),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  final c = items[i];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                backgroundColor:
                                    AppTheme.textSecondary.withOpacity(0.16),
                                child: Text(
                                  c.memberName.isNotEmpty
                                      ? c.memberName[0].toUpperCase()
                                      : 'M',
                                  style: const TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.memberName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Member ID: ${c.memberId} (Permanent)  •  Released Username: ${c.username}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              StatusBadge(status: c.settlementStatus),
                            ],
                          ),
                          const Divider(height: 18),
                          Wrap(
                            spacing: 18,
                            runSpacing: 8,
                            children: [
                              _miniStat(
                                'Start Date',
                                AppFormatters.dateShort(c.membershipStartDate),
                              ),
                              _miniStat(
                                'Closure Date',
                                AppFormatters.dateShort(c.closureDate),
                              ),
                              _miniStat('Reason', c.reasonForLeaving),
                              _miniStat(
                                'Final Settlement',
                                AppFormatters.currency(c.finalSettlementAmount),
                              ),
                              _miniStat(
                                'Financial Records',
                                c.financialRecordsStatus,
                              ),
                              _miniStat(
                                'Username Status',
                                c.isUsernameReused
                                    ? 'Reused → ${c.reassignedToName} (ID ${c.reusedByMemberId})'
                                    : 'Available for Reuse',
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _showSettlementDetailsDialog(c),
                                icon: const Icon(Icons.receipt_long, size: 18),
                                label: const Text('View Details & History'),
                              ),
                              if (c.isEligibleForReuse)
                                ElevatedButton.icon(
                                  onPressed: () =>
                                      showAddOrReassignMemberDialog(
                                    context: context,
                                    session: widget.session,
                                    onDataChanged: widget.onDataChanged,
                                    initialClosedMember: c,
                                  ),
                                  icon: const Icon(Icons.swap_horiz, size: 18),
                                  label: const Text('Reuse Username'),
                                ),
                              if (!c.isRecordsDeleted && c.isSettled)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.declineRed,
                                  ),
                                  onPressed: () => _confirmDeleteRecords(c),
                                  icon: const Icon(
                                    Icons.delete_forever,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Delete Financial Records from Database',
                                  ),
                                ),
                            ],
                          ),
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

  Widget _miniStat(String label, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
        ),
        Text(
          val,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ],
    );
  }
}
