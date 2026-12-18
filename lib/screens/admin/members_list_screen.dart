import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/loan_rules.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import 'member_detail_screen.dart';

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
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final contactCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final refCtrl = TextEditingController(text: widget.session.name);
    final cityCtrl = TextEditingController();
    final stateCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final dobCtrl = TextEditingController();
    String gender = 'Male';

    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add New Member'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: contactCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Contact Number *'),
                  validator: (v) =>
                      (v == null || v.trim().length < 10) ? 'Valid number required' : null,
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
                  decoration: const InputDecoration(labelText: 'Reference Member Name *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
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
                  decoration: const InputDecoration(labelText: 'Date of Birth (e.g. 01 Jan 1990) *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: cityCtrl,
                  decoration: const InputDecoration(labelText: 'City *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: stateCtrl,
                  decoration: const InputDecoration(labelText: 'State *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Full Address *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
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
                final res = await _service.registerMember(
                  ngoId: widget.session.ngoId,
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
                if (!ctx.mounted) return;
                Navigator.pop(ctx, res);
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
                );
              }
            },
            child: const Text('Create Member'),
          ),
        ],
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

    if (created != null && mounted) {
      widget.onDataChanged();
      final uname = created['username'].toString();
      final pass = created['temporaryPassword'].toString();
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Member Registered'),
          content: SelectableText('Username: $uname\nTemporary Password: $pass'),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: 'Username: $uname\nPassword: $pass'));
              },
              child: const Text('Copy'),
            ),
            ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
    }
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
                                        '${m.username} • ${m.contactNumber.isEmpty ? 'No phone' : m.contactNumber}',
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
                                      _shareDues[m.username]?.totalDue ?? 0),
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
