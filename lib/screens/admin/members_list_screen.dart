import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/closed_member_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/loan_rules.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import 'member_detail_screen.dart';

/// Shared Add Member / Reuse Previous Closed Member ID dialog used by both
/// [MembersListScreen] and [ClosedMembersScreen].
Future<void> showAddOrReassignMemberDialog({
  required BuildContext context,
  required AuthSession session,
  required VoidCallback onDataChanged,
  ClosedMemberModel? initialClosedMember,
}) async {
  final service = FirestoreService();
  List<ClosedMemberModel> eligibleClosed = [];
  try {
    final allClosed = await service.streamClosedMembers(session.ngoId).first;
    eligibleClosed = allClosed.where((c) => c.isEligibleForReuse).toList();
  } catch (_) {}

  if (!context.mounted) return;

  final formKey = GlobalKey<FormState>();
  final nameCtrl = TextEditingController();
  final contactCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final refCtrl = TextEditingController(text: session.name);
  final cityCtrl = TextEditingController();
  final stateCtrl = TextEditingController();
  final addressCtrl = TextEditingController();
  final dobCtrl = TextEditingController();
  String gender = 'Male';

  bool reuseExistingId =
      initialClosedMember != null && initialClosedMember.isEligibleForReuse;
  ClosedMemberModel? selectedClosed = initialClosedMember;
  if (reuseExistingId &&
      selectedClosed != null &&
      !eligibleClosed.any((c) => c.closureId == selectedClosed!.closureId)) {
    eligibleClosed = [selectedClosed, ...eligibleClosed];
  } else if (selectedClosed == null && eligibleClosed.isNotEmpty) {
    selectedClosed = eligibleClosed.first;
  }

  bool saving = false;

  final created = await showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => AlertDialog(
        title: Text(
          reuseExistingId
              ? 'Reuse Previous Closed Username'
              : 'Add New Member',
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      const ButtonSegment<bool>(
                        value: false,
                        label: Text('New Username'),
                        icon: Icon(Icons.person_add_alt_1),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: const Text('Reuse Username'),
                        icon: const Icon(Icons.swap_horiz),
                        enabled: eligibleClosed.isNotEmpty,
                      ),
                    ],
                    selected: {reuseExistingId},
                    onSelectionChanged: saving
                        ? null
                        : (val) {
                            setDlgState(() {
                              reuseExistingId = val.first;
                              if (reuseExistingId &&
                                  selectedClosed == null &&
                                  eligibleClosed.isNotEmpty) {
                                selectedClosed = eligibleClosed.first;
                              }
                            });
                          },
                  ),
                  if (eligibleClosed.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'No released usernames from settled closed members are currently available.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  if (reuseExistingId && eligibleClosed.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: selectedClosed?.closureId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Released Username from Closed Members *',
                      ),
                      items: eligibleClosed
                          .map(
                            (c) => DropdownMenuItem<String>(
                              value: c.closureId,
                              child: Text(
                                '${c.username} (Previous: ${c.memberName} • ID ${c.memberId})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: saving
                          ? null
                          : (id) {
                              setDlgState(() {
                                selectedClosed = eligibleClosed.firstWhere(
                                  (c) => c.closureId == id,
                                );
                              });
                            },
                    ),
                    if (selectedClosed != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryTeal.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.primaryTeal.withOpacity(0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Previous Holder: ${selectedClosed!.memberName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Original Member ID: ${selectedClosed!.memberId} (Never Reused)  •  Released Username: ${selectedClosed!.username}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            Text(
                              'Closed: ${AppFormatters.dateShort(selectedClosed!.closureDate)}  •  Settlement: ${selectedClosed!.settlementStatus}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            Text(
                              'Previous Financial Records: ${selectedClosed!.financialRecordsStatus}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: selectedClosed!.isRecordsDeleted
                                    ? AppTheme.approveGreen
                                    : AppTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'The new member will receive a brand-new unique internal Member ID and a fresh zero-balance financial account. Previous member records remain strictly separated.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.primaryTeal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'New Member Full Name *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: contactCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Contact Number *'),
                    validator: (v) => (v == null || v.trim().length < 10)
                        ? 'Valid number required'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email ID (Optional)'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: refCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reference Member Name *',
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: gender,
                    decoration: const InputDecoration(labelText: 'Gender *'),
                    items: const [
                      DropdownMenuItem(value: 'Male', child: Text('Male')),
                      DropdownMenuItem(value: 'Female', child: Text('Female')),
                      DropdownMenuItem(value: 'Other', child: Text('Other')),
                    ],
                    onChanged: (v) => gender = v ?? 'Male',
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: dobCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Date of Birth (e.g. 01 Jan 1990) *',
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: cityCtrl,
                    decoration: const InputDecoration(labelText: 'City *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: stateCtrl,
                    decoration: const InputDecoration(labelText: 'State *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(labelText: 'Full Address *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: saving
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;

                    if (reuseExistingId) {
                      final old = selectedClosed;
                      if (old == null) return;
                      final confirmReuse = await showDialog<bool>(
                        context: ctx,
                        builder: (cCtx) => AlertDialog(
                          title: const Text('Confirm Username Reuse'),
                          content: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Previous Account (Closed):',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text('• Member Name: ${old.memberName}'),
                                Text('• Original Member ID: ${old.memberId} (Preserved / Never Reused)'),
                                Text('• Released Username: ${old.username}'),
                                Text(
                                  '• Settlement: ${old.settlementStatus} | Records: ${old.financialRecordsStatus}',
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'New Member (Fresh Account):',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text('• New Member Name: ${nameCtrl.text.trim()}'),
                                Text('• Contact: ${contactCtrl.text.trim()}'),
                                const Text('• New Internal Member ID: Newly auto-generated'),
                                Text('• Reused Username: ${old.username}'),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryTeal.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'A brand-new unique Member ID and fresh zero-balance financial account will be created for ${nameCtrl.text.trim()}. No previous financial records from ${old.memberName} (ID ${old.memberId}) will transfer to the new member, and the old account remains permanently inactive.',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(cCtx, false),
                              child: const Text('Cancel'),
                            ),
                            ElevatedButton(
                              onPressed: () => Navigator.pop(cCtx, true),
                              child: const Text('Confirm & Create Member'),
                            ),
                          ],
                        ),
                      );
                      if (confirmReuse != true) return;
                    }

                    setDlgState(() => saving = true);
                    try {
                      final Map<String, dynamic> res;
                      if (reuseExistingId && selectedClosed != null) {
                        res = await service.registerMemberWithReusedUsername(
                          ngoId: session.ngoId,
                          closureId: selectedClosed!.closureId,
                          fullName: nameCtrl.text,
                          contactNumber: contactCtrl.text,
                          email: emailCtrl.text,
                          referenceMemberName: refCtrl.text,
                          gender: gender,
                          dob: dobCtrl.text,
                          city: cityCtrl.text,
                          state: stateCtrl.text,
                          address: addressCtrl.text,
                          performedBy: session.username,
                        );
                      } else {
                        res = await service.registerMember(
                          ngoId: session.ngoId,
                          fullName: nameCtrl.text,
                          contactNumber: contactCtrl.text,
                          email: emailCtrl.text,
                          referenceMemberName: refCtrl.text,
                          gender: gender,
                          dob: dobCtrl.text,
                          city: cityCtrl.text,
                          state: stateCtrl.text,
                          address: addressCtrl.text,
                        );
                      }
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx, res);
                    } catch (e) {
                      if (!ctx.mounted) return;
                      setDlgState(() => saving = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('$e'),
                          backgroundColor: AppTheme.declineRed,
                        ),
                      );
                    }
                  },
            child: saving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    reuseExistingId ? 'Reuse Username & Create' : 'Create Member',
                  ),
          ),
        ],
      ),
    ),
  );

  nameCtrl.dispose();
  contactCtrl.dispose();
  emailCtrl.dispose();
  refCtrl.dispose();
  cityCtrl.dispose();
  stateCtrl.dispose();
  addressCtrl.dispose();
  dobCtrl.dispose();

  if (created != null && context.mounted) {
    onDataChanged();
    final uname = created['username'].toString();
    final pass = created['temporaryPassword'].toString();
    final prevName = created['previousMemberName']?.toString();
    final prevMemId = created['previousMemberId']?.toString();
    final memberId = created['memberId']?.toString();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          prevName != null
              ? 'New Member Created (Username Reused)'
              : 'Member Registered',
        ),
        content: SelectableText(
          '${memberId != null ? 'New Internal Member ID: $memberId\n' : ''}'
          'Username: $uname\n'
          'Temporary Password: $pass'
          '${prevName != null ? '\n\nPrevious holder: $prevName (Original Member ID ${prevMemId ?? '-'} preserved separately)' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(
                ClipboardData(text: 'Username: $uname\nPassword: $pass'),
              );
            },
            child: const Text('Copy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

class MembersListScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onDataChanged;

  const MembersListScreen({
    super.key,
    required this.session,
    required this.onDataChanged,
  });

  @override
  State<MembersListScreen> createState() => _MembersListScreenState();
}

class _MembersListScreenState extends State<MembersListScreen> {
  final _service = FirestoreService();
  String _search = '';
  Map<String, ShareDueSummary> _shareDues = {};

  @override
  void initState() {
    super.initState();
    _loadDues();
  }

  Future<void> _loadDues() async {
    try {
      final now = DateTime.now();
      final map = await _service.getAnjumanShareDues(
        widget.session.ngoId,
        DateTime(now.year, now.month, 1),
      );
      if (mounted) setState(() => _shareDues = map);
    } catch (_) {}
  }

  Future<void> _showAddMemberDialog() async {
    await showAddOrReassignMemberDialog(
      context: context,
      session: widget.session,
      onDataChanged: () {
        _loadDues();
        widget.onDataChanged();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search members by name or username (e.g. AEAB0001)...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: _showAddMemberDialog,
                icon: const Icon(Icons.person_add),
                label: const Text('Add Member'),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<UserModel>>(
            stream: _service.streamMembers(widget.session.ngoId),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text('Error loading members: ${snapshot.error}',
                      style: const TextStyle(color: AppTheme.declineRed)),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final members = snapshot.data!.where((m) {
                if (_search.isEmpty) return true;
                return m.name.toLowerCase().contains(_search) ||
                    m.username.toLowerCase().contains(_search) ||
                    m.memberId.toLowerCase().contains(_search) ||
                    m.contactNumber.toLowerCase().contains(_search);
              }).toList();

              if (members.isEmpty) {
                return const Center(
                  child: Text('No members found for this Anjuman.'),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: members.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final m = members[i];
                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => MemberDetailScreen(
                              session: widget.session,
                              memberUsername: m.username,
                              memberId: m.memberId,
                              userDocId: m.docId,
                              usesMemberId: m.usesMemberId,
                            ),
                          ),
                        );
                        _loadDues();
                        widget.onDataChanged();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: AppTheme.primaryTeal.withOpacity(0.12),
                                  child: Text(
                                    m.name.isNotEmpty ? m.name[0].toUpperCase() : 'M',
                                    style: const TextStyle(
                                      color: AppTheme.primaryTeal,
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
                                        m.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15.5,
                                        ),
                                      ),
                                      Text(
                                        'ID ${m.memberId} • ${m.username} • ${m.contactNumber.isEmpty ? 'No phone' : m.contactNumber}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                StatusBadge(
                                  status: m.currentLoanStatus == 'None'
                                      ? 'No Loan'
                                      : 'Loan: ${m.currentLoanStatus}',
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
                              ],
                            ),
                            const Divider(height: 18),
                            Wrap(
                              spacing: 18,
                              runSpacing: 6,
                              children: [
                                _miniStat('Total Shares', '${m.totalSharesCount}'),
                                _miniStat(
                                  'Share Contributed',
                                  AppFormatters.currency(m.totalShareAmount),
                                ),
                                _miniStat(
                                  'Share Due Now',
                                  AppFormatters.currency(
                                      _shareDues[m.memberId]?.totalDue ?? 0),
                                ),
                                _miniStat(
                                  'Remaining Loan',
                                  AppFormatters.currency(m.remainingLoanBalance),
                                ),
                              ],
                            ),
                          ],
                        ),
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
        Text(label, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
        Text(val, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
      ],
    );
  }
}
