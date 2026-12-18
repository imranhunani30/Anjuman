import 'package:flutter/material.dart';
import '../../models/financial_settings_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/loan_rules.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class ShareCollectionScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onDataChanged;

  const ShareCollectionScreen({
    super.key,
    required this.session,
    required this.onDataChanged,
  });

  @override
  State<ShareCollectionScreen> createState() => _ShareCollectionScreenState();
}

class _ShareCollectionScreenState extends State<ShareCollectionScreen> {
  final _service = FirestoreService();
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String _search = '';
  Map<String, ShareDueSummary> _dues = {};
  bool _loadingDues = true;

  @override
  void initState() {
    super.initState();
    _loadDues();
  }

  Future<void> _loadDues() async {
    setState(() => _loadingDues = true);
    try {
      final map = await _service.getAnjumanShareDues(
        widget.session.ngoId,
        _selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _dues = map;
        _loadingDues = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingDues = false);
    }
  }

  Future<void> _collectShare(UserModel member, FinancialSettingsModel settings) async {
    final due = _dues[member.username] ?? ShareDueSummary.zero;
    final suggested = due.totalDue > 0 ? due.totalDue : settings.defaultShareAmount;
    final amountCtrl = TextEditingController(text: suggested.toStringAsFixed(0));
    final remarksCtrl = TextEditingController();
    DateTime paymentDate = DateTime.now();
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Collect Share — ${member.name} (${member.username})'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Month: ${AppFormatters.fullMonthYear(_selectedMonth)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                if (due.totalDue > 0)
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
                const SizedBox(height: 12),
                TextFormField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Share Amount (₹) *',
                    helperText:
                        'Monthly Rate: ${AppFormatters.currency(settings.defaultShareAmount)} (editable)',
                  ),
                  validator: (v) {
                    final n = double.tryParse(v?.trim() ?? '');
                    if (n == null || n <= 0) return 'Enter valid amount > 0';
                    return null;
                  },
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
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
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
                    monthDate: _selectedMonth,
                    paymentDate: paymentDate,
                    recordedBy: widget.session.username,
                    remarks: remarksCtrl.text,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, true);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Share collected for ${member.username} (Ref: $ref)'),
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
              child: const Text('Mark Paid'),
            ),
          ],
        ),
      ),
    );
    amountCtrl.dispose();
    remarksCtrl.dispose();
    if (saved == true) {
      await _loadDues();
      widget.onDataChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FinancialSettingsModel>(
      stream: _service.streamFinancialSettings(widget.session.ngoId),
      builder: (context, settingsSnap) {
        final settings = settingsSnap.data ?? FinancialSettingsModel.defaults();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MonthYearSelector(
                    selectedMonth: _selectedMonth,
                    label: AppFormatters.fullMonthYear(_selectedMonth),
                    onChanged: (d) {
                      setState(() => _selectedMonth = d);
                      _loadDues();
                    },
                  ),
                  Chip(
                    avatar: const Icon(Icons.savings, size: 18, color: AppTheme.primaryTeal),
                    label: Text(
                      'Default Share: ${AppFormatters.currency(settings.defaultShareAmount)}',
                    ),
                  ),
                ],
              ),
            ),
            if (_loadingDues) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search member by name or username...',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<List<UserModel>>(
                stream: _service.streamMembers(widget.session.ngoId),
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Center(child: Text('Error: ${snap.error}'));
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final members = snap.data!.where((m) {
                    if (_search.isEmpty) return true;
                    return m.name.toLowerCase().contains(_search) ||
                        m.username.toLowerCase().contains(_search);
                  }).toList();

                  if (members.isEmpty) {
                    return const Center(child: Text('No members found.'));
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: members.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final m = members[i];
                      final due = _dues[m.username];
                      final dueAmt = due?.totalDue ?? 0;
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFE0F2F1),
                            child: Icon(Icons.person, color: AppTheme.primaryTeal),
                          ),
                          title: Text('${m.name} (${m.username})',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            'Contributed: ${AppFormatters.currency(m.totalShareAmount)} (${m.totalSharesCount} shares)\n'
                            '${due == null ? '' : dueAmt > 0 ? 'Due: ${AppFormatters.currency(dueAmt)}${due.previousArrears > 0 ? ' (${AppFormatters.currency(due.previousArrears)} old + ${AppFormatters.currency(due.currentMonthDue)} current)' : ''}' : 'Paid up to ${AppFormatters.monthYearLabel(_selectedMonth)}'}',
                            style: TextStyle(
                              color: dueAmt > 0
                                  ? AppTheme.pendingAmber
                                  : AppTheme.textSecondary,
                              fontWeight: dueAmt > 0 ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                          trailing: ElevatedButton(
                            onPressed: () => _collectShare(m, settings),
                            child: Text(dueAmt > 0
                                ? 'Collect ${AppFormatters.currency(dueAmt)}'
                                : 'Collect Share'),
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
      },
    );
  }
}
