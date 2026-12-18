import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import '../change_password_dialog.dart';
import '../login_screen.dart';
import 'admin_settings_screen.dart';
import 'anjuman_details_screen.dart';
import 'closed_members_screen.dart';
import 'emi_collection_screen.dart';
import 'financial_reports_screen.dart';
import 'loan_management_screen.dart';
import 'loan_requests_screen.dart';
import 'members_list_screen.dart';
import 'share_collection_screen.dart';

class AdminDashboard extends StatefulWidget {
  final AuthSession session;
  const AdminDashboard({super.key, required this.session});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  final _service = FirestoreService();
  final _authService = AuthService();

  int _selectedIndex = 0;
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  late bool _showTempPassBanner;

  Map<String, dynamic>? _summary;
  bool _loadingSummary = true;
  String? _summaryError;
  AnjumanModel? _anjuman;
  StreamSubscription<AnjumanModel?>? _anjumanSub;
  bool _kickedOut = false;

  static const _menuItems = [
    (label: 'Dashboard', icon: Icons.dashboard_outlined),
    (label: 'Members', icon: Icons.people_outline),
    (label: 'Closed Members', icon: Icons.person_off_outlined),
    (label: 'Loan Requests', icon: Icons.request_quote_outlined),
    (label: 'Loan Management', icon: Icons.account_balance_outlined),
    (label: 'EMI Collection', icon: Icons.payments_outlined),
    (label: 'Share Collection', icon: Icons.savings_outlined),
    (label: 'Financial Reports', icon: Icons.bar_chart_outlined),
    (label: 'Settings', icon: Icons.settings_outlined),
    (label: 'Anjuman Details', icon: Icons.info_outline),
  ];

  @override
  void initState() {
    super.initState();
    _showTempPassBanner = widget.session.mustChangePassword;
    _listenSubscriptionStatus();
    _loadDashboard();
  }

  @override
  void dispose() {
    _anjumanSub?.cancel();
    super.dispose();
  }

  void _listenSubscriptionStatus() {
    _anjumanSub = _service.streamAnjuman(widget.session.ngoId).listen((a) async {
      if (a == null || _kickedOut || !mounted) return;
      if (!a.isAccountEnabled || a.isExpired()) {
        _kickedOut = true;
        final msg = !a.isAccountEnabled
            ? 'Your Anjuman account has temporarily been disabled. Please contact the platform administrator for assistance.'
            : 'Your Anjuman subscription has expired. Please contact the platform administrator to renew your subscription and continue using the application.';
        await _authService.signOut();
        if (!mounted) return;
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppTheme.declineRed),
        );
      } else {
        setState(() => _anjuman = a);
      }
    });
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _loadingSummary = true;
      _summaryError = null;
    });
    try {
      final data = await _service.getAdminMonthlyDashboard(
        widget.session.ngoId,
        _selectedMonth,
      );
      if (!mounted) return;
      setState(() {
        _summary = data;
        _loadingSummary = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _summaryError = e.toString();
        _loadingSummary = false;
      });
    }
  }

  Future<void> _logout() async {
    await _authService.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _openChangePasswordDialog() {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Password'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: oldCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current / Temp Password'),
                validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New Password (min 6 chars)'),
                validator: (v) =>
                    (v == null || v.length < 6) ? 'Minimum 6 characters' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirm Password'),
                validator: (v) => v != newCtrl.text ? 'Passwords do not match' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                await _authService.changeCurrentUserPassword(
                  ngoId: widget.session.ngoId,
                  username: widget.session.username,
                  oldPassword: oldCtrl.text,
                  newPassword: newCtrl.text,
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                setState(() => _showTempPassBanner = false);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Password changed successfully.'),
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
            child: const Text('Update Password'),
          ),
        ],
      ),
    ).then((_) {
      oldCtrl.dispose();
      newCtrl.dispose();
      confirmCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = AppTheme.isDesktop(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.session.anjumanName} — ${_menuItems[_selectedIndex].label}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Data',
            onPressed: _loadDashboard,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      drawer: isDesktop ? null : _buildDrawer(),
      body: Row(
        children: [
          if (isDesktop) _buildRail(),
          Expanded(child: _buildSelectedBody()),
        ],
      ),
    );
  }

  Widget _buildDrawer() {
    return Drawer(
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(color: AppTheme.primaryTeal),
            currentAccountPicture: const CircleAvatar(
              backgroundColor: Colors.white,
              child: Icon(Icons.account_balance, color: AppTheme.primaryTeal, size: 30),
            ),
            accountName: Text(widget.session.name),
            accountEmail: Text('${widget.session.username} • ${widget.session.anjumanName}'),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (var i = 0; i < _menuItems.length; i++)
                  ListTile(
                    leading: Icon(_menuItems[i].icon),
                    title: Text(_menuItems[i].label),
                    selected: _selectedIndex == i,
                    selectedColor: AppTheme.primaryTeal,
                    onTap: () {
                      setState(() => _selectedIndex = i);
                      Navigator.pop(context);
                      if (i == 0) _loadDashboard();
                    },
                  ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout, color: AppTheme.declineRed),
                  title: const Text('Logout', style: TextStyle(color: AppTheme.declineRed)),
                  onTap: _logout,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRail() {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      extended: true,
      backgroundColor: Colors.white,
      selectedIconTheme: const IconThemeData(color: AppTheme.primaryTeal),
      selectedLabelTextStyle: const TextStyle(
        color: AppTheme.primaryTeal,
        fontWeight: FontWeight.w600,
      ),
      onDestinationSelected: (i) {
        setState(() => _selectedIndex = i);
        if (i == 0) _loadDashboard();
      },
      destinations: _menuItems
          .map(
            (m) => NavigationRailDestination(
              icon: Icon(m.icon),
              label: Text(m.label),
            ),
          )
          .toList(),
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16, left: 8),
            child: TextButton.icon(
              onPressed: _logout,
              icon: const Icon(Icons.logout, color: AppTheme.declineRed),
              label: const Text('Logout', style: TextStyle(color: AppTheme.declineRed)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedBody() {
    switch (_selectedIndex) {
      case 1:
        return MembersListScreen(session: widget.session, onDataChanged: _loadDashboard);
      case 2:
        return ClosedMembersScreen(session: widget.session, onDataChanged: _loadDashboard);
      case 3:
        return LoanRequestsScreen(session: widget.session, onDataChanged: _loadDashboard);
      case 4:
        return LoanManagementScreen(session: widget.session, onDataChanged: _loadDashboard);
      case 5:
        return EmiCollectionScreen(session: widget.session, onDataChanged: _loadDashboard);
      case 6:
        return ShareCollectionScreen(session: widget.session, onDataChanged: _loadDashboard);
      case 7:
        return FinancialReportsScreen(ngoId: widget.session.ngoId);
      case 8:
        return AdminSettingsScreen(session: widget.session);
      case 9:
        return AnjumanDetailsScreen(
          session: widget.session,
          onPasswordChanged: () => setState(() => _showTempPassBanner = false),
        );
      default:
        return _buildOverview();
    }
  }

  Widget _buildOverview() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_showTempPassBanner)
            TempPasswordReminderBanner(onChangeNow: _openChangePasswordDialog),

          if (_anjuman != null && _anjuman!.isExpiringSoon())
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.pendingAmber.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.pendingAmber.withOpacity(0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, color: AppTheme.pendingAmber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Your subscription will expire in ${_anjuman!.remainingSubscriptionDays()} day(s)'
                      '${_anjuman!.subscriptionExpiryDate != null ? ' (${AppFormatters.dateShort(_anjuman!.subscriptionExpiryDate!)})' : ''}. '
                      'Please contact the platform administrator for renewal.',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          // Month and Year Selection Header
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MonthYearSelector(
                selectedMonth: _selectedMonth,
                label: AppFormatters.fullMonthYear(_selectedMonth),
                onChanged: (newMonth) {
                  setState(() => _selectedMonth = newMonth);
                  _loadDashboard();
                },
              ),
              Text(
                'Admin: ${widget.session.username}',
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13.5),
              ),
            ],
          ),
          const SizedBox(height: 18),

          if (_loadingSummary)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_summaryError != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Failed to load dashboard figures: $_summaryError',
                  style: const TextStyle(color: AppTheme.declineRed),
                ),
              ),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth > 1050
                    ? 3
                    : constraints.maxWidth > 600
                        ? 2
                        : 1;
                final width = (constraints.maxWidth - (14 * (cols - 1))) / cols;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    SizedBox(
                      width: width,
                      child: SummaryMetricCard(
                        title: 'Total Available Balance',
                        value: AppFormatters.currency(
                            (_summary?['availableBalance'] as num?) ?? 0),
                        icon: Icons.account_balance_wallet,
                        color: AppTheme.primaryTeal,
                        subtitle: 'Cash in Anjuman Fund',
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: SummaryMetricCard(
                        title: 'Total Remaining Loan Amount',
                        value: AppFormatters.currency(
                            (_summary?['totalRemainingLoan'] as num?) ?? 0),
                        icon: Icons.credit_score,
                        color: AppTheme.pendingAmber,
                        subtitle: 'Active principal outstanding',
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: SummaryMetricCard(
                        title: 'Loans Given (${AppFormatters.monthYearLabel(_selectedMonth)})',
                        value: AppFormatters.currency(
                            (_summary?['monthLoansGiven'] as num?) ?? 0),
                        icon: Icons.outbox,
                        color: AppTheme.primaryBlue,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: SummaryMetricCard(
                        title: 'EMI Received (${AppFormatters.monthYearLabel(_selectedMonth)})',
                        value: AppFormatters.currency(
                            (_summary?['monthEmiReceived'] as num?) ?? 0),
                        icon: Icons.payments,
                        color: AppTheme.approveGreen,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: SummaryMetricCard(
                        title: 'Share Received (${AppFormatters.monthYearLabel(_selectedMonth)})',
                        value: AppFormatters.currency(
                            (_summary?['monthSharesReceived'] as num?) ?? 0),
                        icon: Icons.savings,
                        color: AppTheme.primaryTeal,
                        subtitle:
                            '${_summary?['monthMembersPaidShare'] ?? 0} member(s) paid',
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            const Text(
              'Quick Actions',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ElevatedButton.icon(
                  onPressed: () => setState(() => _selectedIndex = 1),
                  icon: const Icon(Icons.people),
                  label: const Text('Manage Members & Entries'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryBlue),
                  onPressed: () => setState(() => _selectedIndex = 6),
                  icon: const Icon(Icons.savings),
                  label: const Text('Record Share'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.approveGreen),
                  onPressed: () => setState(() => _selectedIndex = 5),
                  icon: const Icon(Icons.payments),
                  label: const Text('Record EMI'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedIndex = 3),
                  icon: const Icon(Icons.pending_actions),
                  label: Text(
                    'Loan Requests (${_summary?['pendingLoanCount'] ?? 0} Pending)',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedIndex = 2),
                  icon: const Icon(Icons.person_off_outlined),
                  label: const Text('Closed Members'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Text(
              'Recent Admin Notifications',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            StreamBuilder<List<Map<String, dynamic>>>(
              stream: _service.streamNotifications(
                widget.session.ngoId,
                recipientRole: 'ngo_admin',
              ),
              builder: (context, snap) {
                if (!snap.hasData) return const SizedBox.shrink();
                final notes = snap.data!;
                if (notes.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No notifications yet.'),
                    ),
                  );
                }
                return Column(
                  children: notes.take(5).map((n) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.notifications_active,
                            color: AppTheme.primaryBlue),
                        title: Text((n['title'] ?? '').toString(),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text((n['message'] ?? '').toString()),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
