import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class AnjumanSubscriptionDetailScreen extends StatefulWidget {
  final String ngoId;
  final String superAdminUsername;

  const AnjumanSubscriptionDetailScreen({
    super.key,
    required this.ngoId,
    required this.superAdminUsername,
  });

  @override
  State<AnjumanSubscriptionDetailScreen> createState() =>
      _AnjumanSubscriptionDetailScreenState();
}

class _AnjumanSubscriptionDetailScreenState
    extends State<AnjumanSubscriptionDetailScreen> {
  final _service = FirestoreService();
  bool _processing = false;

  Future<void> _setEnabled(AnjumanModel a, bool enable) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(enable ? 'Enable Anjuman?' : 'Disable Anjuman?'),
        content: Text(
          enable
              ? 'Restore login access for "${a.ngoName}" Admin and Members?\n\n'
                  'Note: If the subscription is expired, users will still need an active renewed subscription to log in.'
              : 'Temporarily disable "${a.ngoName}"?\n\n'
                  'This restricts login and access for the Admin and all Members without deleting or modifying any existing financial or member data.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  enable ? AppTheme.approveGreen : AppTheme.declineRed,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(enable ? 'Enable Anjuman' : 'Disable Anjuman'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _processing = true);
    try {
      await _service.setAnjumanEnabled(
        ngoId: a.id,
        enabled: enable,
        updatedBy: widget.superAdminUsername,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enable
                ? '${a.ngoName} enabled.'
                : '${a.ngoName} disabled (all data preserved).',
          ),
          backgroundColor: enable ? AppTheme.approveGreen : Colors.grey.shade800,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _openRenewDialog(AnjumanModel a) async {
    String selectedPreset = '1 Year';
    int customAmount = 1;
    String customUnit = 'months';
    final customCtrl = TextEditingController(text: '1');
    final formKey = GlobalKey<FormState>();

    (int, String) resolveDuration() {
      switch (selectedPreset) {
        case '1 Month':
          return (1, 'months');
        case '6 Months':
          return (6, 'months');
        case '1 Year':
          return (1, 'years');
        default:
          return (customAmount > 0 ? customAmount : 1, customUnit);
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final (amt, unit) = resolveDuration();
          final previewExpiry = SubscriptionHelper.calculateRenewalExpiry(
            existingExpiry: a.subscriptionExpiryDate,
            amount: amt,
            unit: unit,
          );
          final isCurrentlyExpired = a.isExpired();

          return AlertDialog(
            title: Text('Renew Subscription — ${a.ngoName}'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCurrentlyExpired
                          ? 'Current status: Expired (renews from today)'
                          : 'Current expiry: ${a.subscriptionExpiryDate != null ? AppFormatters.dateShort(a.subscriptionExpiryDate!) : 'N/A'} (extends from existing expiry)',
                      style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: selectedPreset,
                      decoration: const InputDecoration(labelText: 'Select License Duration'),
                      items: const [
                        DropdownMenuItem(value: '1 Month', child: Text('1 Month')),
                        DropdownMenuItem(value: '6 Months', child: Text('6 Months')),
                        DropdownMenuItem(value: '1 Year', child: Text('1 Year')),
                        DropdownMenuItem(value: 'Custom', child: Text('Custom (Days / Months / Years)')),
                      ],
                      onChanged: (v) => setLocal(() => selectedPreset = v ?? '1 Year'),
                    ),
                    if (selectedPreset == 'Custom') ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: customCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Duration'),
                              onChanged: (v) => setLocal(
                                () => customAmount = int.tryParse(v.trim()) ?? 1,
                              ),
                              validator: (v) {
                                final n = int.tryParse(v?.trim() ?? '');
                                if (n == null || n <= 0) return 'Enter > 0';
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: customUnit,
                              decoration: const InputDecoration(labelText: 'Unit'),
                              items: const [
                                DropdownMenuItem(value: 'days', child: Text('Days')),
                                DropdownMenuItem(value: 'months', child: Text('Months')),
                                DropdownMenuItem(value: 'years', child: Text('Years')),
                              ],
                              onChanged: (v) =>
                                  setLocal(() => customUnit = v ?? 'months'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryTeal.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Added: ${SubscriptionHelper.formatDurationLabel(amt, unit)}\n'
                        'New Expiry Date: ${AppFormatters.dateShort(previewExpiry)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryTeal,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.approveGreen),
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(ctx, true);
                },
                child: const Text('Confirm Renewal'),
              ),
            ],
          );
        },
      ),
    );

    final (amt, unit) = resolveDuration();
    customCtrl.dispose();
    if (confirmed != true) return;

    setState(() => _processing = true);
    try {
      final newExp = await _service.renewAnjumanSubscription(
        ngoId: a.id,
        amount: amt,
        unit: unit,
        renewedBy: widget.superAdminUsername,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Subscription renewed until ${AppFormatters.dateShort(newExp)}'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Renewal failed: $e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Anjuman Details')),
      body: StreamBuilder<AnjumanModel?>(
        stream: _service.streamAnjuman(widget.ngoId),
        builder: (context, anjumanSnap) {
          if (anjumanSnap.hasError) {
            return Center(child: Text('Error: ${anjumanSnap.error}'));
          }
          if (!anjumanSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final a = anjumanSnap.data;
          if (a == null) {
            return const Center(child: Text('Anjuman not found.'));
          }

          final remDays = a.remainingSubscriptionDays();
          final displayStatus = a.effectiveDisplayStatus();
          final subStatus = a.isExpired() ? 'Expired' : 'Active';

          return StreamBuilder<List<UserModel>>(
            stream: _service.streamAllAnjumanUsers(a.id),
            builder: (context, usersSnap) {
              final allUsers = usersSnap.data ?? [];
              final adminUser = allUsers
                  .where((u) => u.role == 'ngo_admin')
                  .cast<UserModel?>()
                  .firstWhere((_) => true, orElse: () => null);
              final members = allUsers.where((u) => u.role == 'member').toList();
              final activeMembers =
                  members.where((m) => m.status == 'Active').toList();

              return StreamBuilder<List<SubscriptionRenewalModel>>(
                stream: _service.streamSubscriptionRenewals(a.id),
                builder: (context, renewalsSnap) {
                  final renewals = renewalsSnap.data ?? [];

                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 880),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_processing) const LinearProgressIndicator(),

                            // 4.4 Subscription & License Information
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Subscription & License Information',
                                            style: TextStyle(
                                              fontSize: 16.5,
                                              fontWeight: FontWeight.bold,
                                              color: AppTheme.primaryTeal,
                                            ),
                                          ),
                                        ),
                                        StatusBadge(status: displayStatus),
                                      ],
                                    ),
                                    const Divider(),
                                    _row('Registration Date', AppFormatters.dateShort(a.createdAt)),
                                    _row(
                                      'License Start Date',
                                      a.subscriptionStartDate != null
                                          ? AppFormatters.dateShort(a.subscriptionStartDate!)
                                          : AppFormatters.dateShort(a.createdAt),
                                    ),
                                    _row('License Duration', a.licenseDuration),
                                    _row(
                                      'Subscription Expiry Date',
                                      a.subscriptionExpiryDate != null
                                          ? AppFormatters.dateShort(a.subscriptionExpiryDate!)
                                          : 'Not Set',
                                    ),
                                    _row(
                                      'Remaining Subscription Days',
                                      a.subscriptionExpiryDate == null
                                          ? 'Unlimited (Legacy)'
                                          : (remDays <= 0 ? 'Expired' : '$remDays Days'),
                                    ),
                                    _row('Subscription Status', subStatus),
                                    _row(
                                      'Account Status',
                                      a.isAccountEnabled ? 'Enabled' : 'Disabled',
                                    ),
                                    _row(
                                      'Last Renewal Date',
                                      a.lastRenewalDate != null
                                          ? AppFormatters.dateShort(a.lastRenewalDate!)
                                          : '-',
                                    ),
                                    _row('Total Renewal History', '${renewals.length} record(s)'),
                                    const SizedBox(height: 14),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        ElevatedButton.icon(
                                          onPressed: _processing ? null : () => _openRenewDialog(a),
                                          icon: const Icon(Icons.autorenew, size: 18),
                                          label: const Text('Renew Subscription'),
                                        ),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppTheme.approveGreen,
                                          ),
                                          onPressed: (_processing || a.isAccountEnabled)
                                              ? null
                                              : () => _setEnabled(a, true),
                                          icon: const Icon(Icons.check_circle_outline, size: 18),
                                          label: const Text('Enable Anjuman'),
                                        ),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppTheme.declineRed,
                                          ),
                                          onPressed: (_processing || !a.isAccountEnabled)
                                              ? null
                                              : () => _setEnabled(a, false),
                                          icon: const Icon(Icons.block, size: 18),
                                          label: const Text('Disable Anjuman'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // 4.1 Anjuman Information
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Anjuman Information',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.primaryTeal,
                                      ),
                                    ),
                                    const Divider(),
                                    _row('Anjuman Name', a.ngoName),
                                    _row('Total Members (Declared)', '${a.declaredMemberCount}'),
                                    _row('Contact Number', a.contactNumber),
                                    _row('Email ID', a.email),
                                    _row('Operating Duration', a.operatingDuration),
                                    _row('City', a.city),
                                    _row('State', a.state),
                                    _row('Full Address', a.address),
                                    _row('Registration Date', AppFormatters.dateShort(a.createdAt)),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // 4.2 Admin Information
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Admin Information',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.primaryTeal,
                                      ),
                                    ),
                                    const Divider(),
                                    _row('Admin Full Name', adminUser?.name ?? a.adminName),
                                    _row('Admin Username', a.adminUsername),
                                    _row('Contact Number', adminUser?.contactNumber ?? a.contactNumber),
                                    _row('Email ID', adminUser?.email ?? a.email),
                                    _row(
                                      'Account Creation Date',
                                      AppFormatters.dateShort(adminUser?.createdAt ?? a.createdAt),
                                    ),
                                    _row('Admin Account Status', adminUser?.status ?? 'Active'),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // 4.3 Member Information
                            Card(
                              child: ExpansionTile(
                                title: const Text(
                                  'Member Information',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                                subtitle: Text(
                                  'Total Registered Members: ${members.length} • Active Members: ${activeMembers.length}',
                                ),
                                children: [
                                  if (members.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Text('No members registered in this Anjuman yet.'),
                                    )
                                  else
                                    ...members.map(
                                      (m) => ListTile(
                                        leading: const Icon(Icons.person_outline),
                                        title: Text('${m.name} (${m.username})'),
                                        subtitle: Text(
                                          m.contactNumber.isEmpty ? 'No contact' : m.contactNumber,
                                        ),
                                        trailing: StatusBadge(status: m.status),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            // 7.3 Renewal History
                            Card(
                              child: ExpansionTile(
                                initiallyExpanded: true,
                                title: Text(
                                  'Renewal History (${renewals.length})',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                                children: [
                                  if (renewals.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Text('No renewal records yet.'),
                                    )
                                  else
                                    ...renewals.map(
                                      (r) => ListTile(
                                        leading: const Icon(Icons.history, color: AppTheme.primaryBlue),
                                        title: Text(
                                          '${r.actionType}: +${r.durationAdded}',
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                        subtitle: Text(
                                          'Renewed On: ${AppFormatters.dateShort(r.renewalDate)} • '
                                          'Previous Expiry: ${r.previousExpiryDate != null ? AppFormatters.dateShort(r.previousExpiryDate!) : 'Initial'}\n'
                                          'New Expiry: ${AppFormatters.dateShort(r.newExpiryDate)} • By: ${r.renewedBy}',
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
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

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 185,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
