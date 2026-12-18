import 'dart:async';
import 'package:flutter/material.dart';
import '../models/anjuman_model.dart';
import '../models/loan_model.dart';
import '../models/transaction_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/loan_rules.dart';
import '../theme/app_theme.dart';
import '../utils/username_generator.dart';
import 'change_password_dialog.dart';
import 'loan_screen.dart';
import 'login_screen.dart';
import 'profile_screen.dart';

class MemberDashboard extends StatefulWidget {
  final AuthSession session;
  const MemberDashboard({super.key, required this.session});

  @override
  State<MemberDashboard> createState() => _MemberDashboardState();
}

class _MemberDashboardState extends State<MemberDashboard> {
  final _service = FirestoreService();
  final _authService = AuthService();

  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  Map<String, dynamic>? _summary;
  LoanEligibilityResult? _eligibility;
  bool _loading = true;
  String? _error;
  late bool _showTempPassBanner;
  StreamSubscription<AnjumanModel?>? _anjumanSub;
  bool _kickedOut = false;

  @override
  void initState() {
    super.initState();
    _showTempPassBanner = widget.session.mustChangePassword;
    _listenSubscriptionStatus();
    _loadData();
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
      }
    });
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.getMemberMonthlySummary(
          widget.session.ngoId,
          widget.session.username,
          _selectedMonth,
          memberId: widget.session.memberId,
          userDocId: widget.session.userDocId,
        ),
        _service.evaluateMemberLoanEligibility(
          ngoId: widget.session.ngoId,
          username: widget.session.username,
          memberId: widget.session.memberId,
          userDocId: widget.session.userDocId,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as Map<String, dynamic>;
        _eligibility = results[1] as LoanEligibilityResult;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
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
        title: const Text('Change Temporary Password'),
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
                  userDocId: widget.session.userDocId,
                  oldPassword: oldCtrl.text,
                  newPassword: newCtrl.text,
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                setState(() => _showTempPassBanner = false);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Password changed successfully!'),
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
    final eligible = _eligibility?.eligible ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.session.memberId.isNotEmpty
              ? '${widget.session.anjumanName} — ${widget.session.username} (ID ${widget.session.memberId})'
              : '${widget.session.anjumanName} — ${widget.session.username}',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _loadData,
          ),
          IconButton(
            icon: const Icon(Icons.person_outline),
            tooltip: 'Profile & Password',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ProfileScreen(
                    session: widget.session,
                    onPasswordChanged: () =>
                        setState(() => _showTempPassBanner = false),
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_showTempPassBanner)
                TempPasswordReminderBanner(onChangeNow: _openChangePasswordDialog),

              // Top-left Month and Year selector
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  MonthYearSelector(
                    selectedMonth: _selectedMonth,
                    label: AppFormatters.fullMonthYear(_selectedMonth),
                    onChanged: (d) {
                      setState(() => _selectedMonth = d);
                      _loadData();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Welcome, ${widget.session.name}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),

              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Error: $_error',
                        style: const TextStyle(color: AppTheme.declineRed)),
                  ),
                )
              else ...[
                // Current Dues Banner (Shows unpaid arrears + current month right on login)
                Builder(
                  builder: (context) {
                    final shareDue =
                        (_summary?['shareDue'] as ShareDueSummary?) ?? ShareDueSummary.zero;
                    final emiDue =
                        (_summary?['emiDue'] as EmiDueSummary?) ?? EmiDueSummary.zero;
                    final totalDueNow = shareDue.totalDue + emiDue.totalDue;
                    final hasDues = totalDueNow > 0;
                    final cardColor =
                        hasDues ? AppTheme.pendingAmber : AppTheme.approveGreen;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cardColor.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: cardColor.withOpacity(0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                hasDues
                                    ? Icons.account_balance_wallet_outlined
                                    : Icons.check_circle_outline,
                                color: cardColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  hasDues
                                      ? 'Total Amount Due (${AppFormatters.monthYearLabel(_selectedMonth)}): ${AppFormatters.currency(totalDueNow)}'
                                      : 'All Dues Paid up to ${AppFormatters.monthYearLabel(_selectedMonth)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: cardColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              Text(
                                'Share Due: ${AppFormatters.currency(shareDue.totalDue)}'
                                '${shareDue.previousArrears > 0 ? ' (₹${shareDue.previousArrears.toStringAsFixed(0)} old + ₹${shareDue.currentMonthDue.toStringAsFixed(0)} current)' : ''}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if ((_summary?['activeLoanCount'] as int? ?? 0) > 0)
                                Text(
                                  'Loan EMI Due: ${AppFormatters.currency(emiDue.totalDue)}'
                                  '${emiDue.previousArrears > 0 ? ' (₹${emiDue.previousArrears.toStringAsFixed(0)} old + ₹${emiDue.currentMonthDue.toStringAsFixed(0)} current)' : ''}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),

                // 4 Summary Cards
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth > 900
                        ? 4
                        : constraints.maxWidth > 540
                            ? 2
                            : 1;
                    final w = (constraints.maxWidth - (14 * (cols - 1))) / cols;
                    return Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        SizedBox(
                          width: w,
                          child: SummaryMetricCard(
                            title: 'Total Shares',
                            value: '${_summary?['totalSharesCount'] ?? 0}',
                            icon: Icons.confirmation_number_outlined,
                            color: AppTheme.primaryTeal,
                            subtitle:
                                '${AppFormatters.monthYearLabel(_selectedMonth)}: ${AppFormatters.currency((_summary?['monthShareAmount'] as num?) ?? 0)}',
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: SummaryMetricCard(
                            title: 'Total Share Amount Contributed',
                            value: AppFormatters.currency(
                                (_summary?['totalShareAmount'] as num?) ?? 0),
                            icon: Icons.savings,
                            color: AppTheme.approveGreen,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: SummaryMetricCard(
                            title: 'Remaining Loan Balance',
                            value: AppFormatters.currency(
                                (_summary?['remainingLoanBalance'] as num?) ?? 0),
                            icon: Icons.account_balance,
                            color: AppTheme.pendingAmber,
                            subtitle:
                                '${_summary?['activeLoanCount'] ?? 0} Active • ${_summary?['pendingLoanCount'] ?? 0} Pending',
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: SummaryMetricCard(
                            title:
                                'EMI Paid (${AppFormatters.monthYearLabel(_selectedMonth)})',
                            value: AppFormatters.currency(
                                (_summary?['monthEmiPaid'] as num?) ?? 0),
                            icon: Icons.payments,
                            color: AppTheme.primaryBlue,
                            subtitle:
                                'Total EMI Paid: ${AppFormatters.currency((_summary?['totalEmiPaid'] as num?) ?? 0)}',
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),

                // Apply for Loan Card with dynamic eligibility rules
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.request_quote, color: AppTheme.primaryTeal),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Loan Application',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: eligible
                                  ? () async {
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => LoanScreen(session: widget.session),
                                        ),
                                      );
                                      _loadData();
                                    }
                                  : null,
                              icon: const Icon(Icons.add_circle_outline),
                              label: const Text('Apply for Loan'),
                            ),
                          ],
                        ),
                        if (!eligible && _eligibility != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.declineRed.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Currently ineligible: ${_eligibility!.reasons.join(' ')}',
                              style: const TextStyle(
                                color: AppTheme.declineRed,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ] else if (eligible && _eligibility != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'You are eligible to apply (up to ${AppFormatters.currency(_eligibility!.maxPermittedAmount)}).',
                            style: const TextStyle(
                              color: AppTheme.approveGreen,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // My Loans & Application Status
                const Text(
                  'My Loan Requests & Active Loans',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                StreamBuilder<List<LoanModel>>(
                  stream: _service.streamLoans(
                    widget.session.ngoId,
                    memberUsername: widget.session.username,
                    memberId: widget.session.memberId,
                    usesMemberId: widget.session.usesMemberId,
                  ),
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Text('Error loading loans: ${snap.error}');
                    }
                    if (!snap.hasData) {
                      return const LinearProgressIndicator();
                    }
                    final loans = snap.data!;
                    if (loans.isEmpty) {
                      return const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No loan applications yet.'),
                        ),
                      );
                    }
                    return Column(
                      children: loans.map((l) {
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: const Icon(Icons.account_balance,
                                color: AppTheme.primaryBlue),
                            title: Text(
                              '${AppFormatters.currency(l.amount)} (${l.tenureMonths} months)',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              'Remaining: ${AppFormatters.currency(l.remainingBalance)} • '
                              'Est. EMI: ${AppFormatters.currency(l.baseEmi)} • '
                              'Applied: ${AppFormatters.dateShort(l.requestedAt)}'
                              '${l.declineReason.isNotEmpty ? '\nReason: ${l.declineReason}' : ''}',
                            ),
                            trailing: StatusBadge(status: l.status),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
                const SizedBox(height: 20),

                // Monthly Share History
                Text(
                  'Share Contribution History (${AppFormatters.monthYearLabel(_selectedMonth)} & Earlier)',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                StreamBuilder<List<LedgerEntryModel>>(
                  stream: _service.streamMemberShares(
                    widget.session.ngoId,
                    widget.session.username,
                    memberId: widget.session.memberId,
                    usesMemberId: widget.session.usesMemberId,
                  ),
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Text('Error loading share history: ${snap.error}');
                    }
                    if (!snap.hasData) {
                      return const LinearProgressIndicator();
                    }
                    final entries = snap.data!;
                    if (entries.isEmpty) {
                      return const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No share contributions recorded yet.'),
                        ),
                      );
                    }
                    return Column(
                      children: entries.map((e) {
                        final isSelectedMonth = AppFormatters.matchesMonth(
                          e.monthKey,
                          e.monthYear,
                          _selectedMonth,
                        );
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: isSelectedMonth
                              ? AppTheme.primaryTeal.withOpacity(0.05)
                              : null,
                          child: ListTile(
                            leading: Icon(
                              Icons.savings,
                              color: e.status == 'Reversed'
                                  ? AppTheme.declineRed
                                  : AppTheme.approveGreen,
                            ),
                            title: Text(
                              '${e.monthYear} — ${AppFormatters.currency(e.amount)}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              'Paid: ${AppFormatters.dateShort(e.paymentDate)} • Ref: ${e.transactionRef}',
                            ),
                            trailing: StatusBadge(status: e.status),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
                const SizedBox(height: 20),

                // EMI Payment History
                const Text(
                  'EMI Payment History',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                StreamBuilder<List<LedgerEntryModel>>(
                  stream: _service.streamMemberLoanPayments(
                    widget.session.ngoId,
                    widget.session.username,
                    memberId: widget.session.memberId,
                    usesMemberId: widget.session.usesMemberId,
                  ),
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Text('Error loading EMI history: ${snap.error}');
                    }
                    if (!snap.hasData) {
                      return const LinearProgressIndicator();
                    }
                    final entries = snap.data!;
                    if (entries.isEmpty) {
                      return const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No EMI payments recorded yet.'),
                        ),
                      );
                    }
                    return Column(
                      children: entries.map((e) {
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: const Icon(Icons.payments,
                                color: AppTheme.primaryBlue),
                            title: Text(
                              '${e.monthYear} — ${AppFormatters.currency(e.amount)}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              'Principal: ${AppFormatters.currency(e.principalAmount)}\n'
                              'Date: ${AppFormatters.dateShort(e.paymentDate)} • Ref: ${e.transactionRef}',
                            ),
                            trailing: StatusBadge(status: e.status),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
