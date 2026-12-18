import 'package:flutter/material.dart';
import '../../models/financial_settings_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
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

  Future<void> _collectShare(UserModel member, FinancialSettingsModel settings) async {
    final amountCtrl = TextEditingController(
      text: settings.defaultShareAmount.toStringAsFixed(0),
    );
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
                const SizedBox(height: 12),
                TextFormField(
                  controller: amountCtrl,
                  readOnly: !settings.allowPartialOrExtraShare,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Share Amount (₹) *',
                    helperText:
                        'Default: ${AppFormatters.currency(settings.defaultShareAmount)}',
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
    if (saved == true) widget.onDataChanged();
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
                    onChanged: (d) => setState(() => _selectedMonth = d),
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
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFE0F2F1),
                            child: Icon(Icons.person, color: AppTheme.primaryTeal),
                          ),
                          title: Text('${m.name} (${m.username})',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            'Total Shares: ${m.totalSharesCount} • '
                            'Contributed: ${AppFormatters.currency(m.totalShareAmount)}',
                          ),
                          trailing: ElevatedButton(
                            onPressed: () => _collectShare(m, settings),
                            child: const Text('Collect Share'),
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
