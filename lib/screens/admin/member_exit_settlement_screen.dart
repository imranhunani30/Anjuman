import 'package:flutter/material.dart';
import '../../models/financial_settings_model.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/loan_rules.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class MemberExitSettlementScreen extends StatefulWidget {
  final AuthSession session;
  final String memberUsername;
  final String memberId;
  final String userDocId;

  const MemberExitSettlementScreen({
    super.key,
    required this.session,
    required this.memberUsername,
    this.memberId = '',
    this.userDocId = '',
  });

  @override
  State<MemberExitSettlementScreen> createState() =>
      _MemberExitSettlementScreenState();
}

class _MemberExitSettlementScreenState
    extends State<MemberExitSettlementScreen> {
  final _service = FirestoreService();
  final _formKey = GlobalKey<FormState>();

  bool _loading = true;
  bool _submitting = false;
  String? _loadError;

  UserModel? _member;
  FinancialSettingsModel? _settings;
  int _totalSharesCount = 0;
  double _totalShareAmount = 0;
  double _totalEmiPaid = 0;
  double _originalLoanAmount = 0;
  double _remainingLoanBalance = 0;
  double _pendingEmiAmount = 0;
  double _refundableShareAmount = 0;
  int _pendingLoanRequestsCount = 0;

  bool _applyShareOffset = true;
  bool _enableWriteOff = false;
  DateTime _paymentDate = DateTime.now();

  final _otherDuesCtrl = TextEditingController(text: '0');
  final _otherDuesPaidCtrl = TextEditingController(text: '0');
  final _loanRepaymentCtrl = TextEditingController(text: '0');
  final _writeOffCtrl = TextEditingController(text: '0');
  final _writeOffReasonCtrl = TextEditingController();
  final _shareRefundCtrl = TextEditingController(text: '0');
  final _reasonCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPosition();
  }

  @override
  void dispose() {
    _otherDuesCtrl.dispose();
    _otherDuesPaidCtrl.dispose();
    _loanRepaymentCtrl.dispose();
    _writeOffCtrl.dispose();
    _writeOffReasonCtrl.dispose();
    _shareRefundCtrl.dispose();
    _reasonCtrl.dispose();
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPosition() async {
    try {
      final pos = await _service.getMemberExitPosition(
        widget.session.ngoId,
        widget.memberUsername,
        memberId: widget.memberId,
        userDocId: widget.userDocId,
      );
      if (!mounted) return;

      final member = pos['member'] as UserModel;
      final settings = pos['settings'] as FinancialSettingsModel;
      final totalShareAmt = (pos['totalShareAmount'] as double?) ?? 0;
      final remLoan = (pos['remainingLoanBalance'] as double?) ?? 0;
      final refundable = (pos['refundableShareAmount'] as double?) ?? 0;

      final defaultApplyOffset =
          settings.allowShareLoanOffset && refundable > 0 && remLoan > 0;

      final initialSummary = LoanRules.calculateExitSettlement(
        totalShareAmount: totalShareAmt,
        shareRefundPercentage: settings.shareRefundPercentage,
        remainingLoanBalance: remLoan,
        allowShareLoanOffset: settings.allowShareLoanOffset,
        applyShareOffset: defaultApplyOffset,
      );

      setState(() {
        _member = member;
        _settings = settings;
        _totalSharesCount = (pos['totalSharesCount'] as int?) ?? 0;
        _totalShareAmount = totalShareAmt;
        _totalEmiPaid = (pos['totalEmiPaid'] as double?) ?? 0;
        _originalLoanAmount = (pos['originalLoanAmount'] as double?) ?? 0;
        _remainingLoanBalance = remLoan;
        _pendingEmiAmount = (pos['pendingEmiAmount'] as double?) ?? 0;
        _refundableShareAmount = refundable;
        _pendingLoanRequestsCount =
            (pos['pendingLoanRequestsCount'] as int?) ?? 0;
        _applyShareOffset = defaultApplyOffset;
        _loanRepaymentCtrl.text =
            initialSummary.loanAfterAdjustment.toStringAsFixed(0);
        _shareRefundCtrl.text =
            initialSummary.netRefundPayable.toStringAsFixed(0);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _loading = false;
      });
    }
  }

  double _parseNum(TextEditingController ctrl) =>
      double.tryParse(ctrl.text.trim()) ?? 0;

  void _recalculateSuggestedAmounts({bool resetValues = false}) {
    final settings = _settings;
    if (settings == null) return;
    final base = LoanRules.calculateExitSettlement(
      totalShareAmount: _totalShareAmount,
      shareRefundPercentage: settings.shareRefundPercentage,
      remainingLoanBalance: _remainingLoanBalance,
      otherDues: _parseNum(_otherDuesCtrl),
      allowShareLoanOffset: settings.allowShareLoanOffset,
      applyShareOffset: _applyShareOffset,
    );
    if (resetValues) {
      _loanRepaymentCtrl.text = base.loanAfterAdjustment.toStringAsFixed(0);
      _shareRefundCtrl.text = base.netRefundPayable.toStringAsFixed(0);
      _writeOffCtrl.text = '0';
    }
    setState(() {});
  }

  ExitSettlementSummary _currentSummary() {
    final settings = _settings ?? FinancialSettingsModel.defaults();
    return LoanRules.calculateExitSettlement(
      totalShareAmount: _totalShareAmount,
      shareRefundPercentage: settings.shareRefundPercentage,
      remainingLoanBalance: _remainingLoanBalance,
      otherDues: _parseNum(_otherDuesCtrl),
      allowShareLoanOffset: settings.allowShareLoanOffset,
      applyShareOffset: _applyShareOffset,
      finalLoanRepayment: _parseNum(_loanRepaymentCtrl),
      otherDuesPaid: _parseNum(_otherDuesPaidCtrl),
      loanWriteOff: _enableWriteOff ? _parseNum(_writeOffCtrl) : 0,
      shareRefundPaid: _parseNum(_shareRefundCtrl),
    );
  }

  Future<void> _confirmAndClose() async {
    if (!_formKey.currentState!.validate()) return;
    final summary = _currentSummary();

    if (summary.hasOverpayment) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Entered repayment, write-off, or refund exceeds the payable balance.',
          ),
          backgroundColor: AppTheme.declineRed,
        ),
      );
      return;
    }

    if (!summary.isFullySettled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Normal membership closure requires full settlement. Remaining unsettled amount: ${AppFormatters.currency(summary.totalRemainingUnsettled)}',
          ),
          backgroundColor: AppTheme.declineRed,
        ),
      );
      return;
    }

    final writeOffReason = _enableWriteOff ? _writeOffReasonCtrl.text.trim() : '';
    if (summary.loanWriteOff > 0 && writeOffReason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter an authorised reason for the loan write-off.'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
      return;
    }

    final member = _member!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Final Settlement Confirmation'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Confirm closing membership for ${member.name} (${member.username}, ID ${member.memberId})?',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              _SummaryRow('Total Share Contributed', summary.totalShareAmount),
              _SummaryRow('Refundable Share Amount', summary.refundableShareAmount),
              _SummaryRow('Outstanding Loan', summary.remainingLoanBalance),
              if (summary.shareToLoanAdjustment > 0)
                _SummaryRow('Share-to-Loan Offset', summary.shareToLoanAdjustment),
              _SummaryRow('Final Loan Repayment', summary.finalLoanRepayment),
              if (summary.loanWriteOff > 0)
                _SummaryRow('Authorised Loan Write-Off', summary.loanWriteOff),
              if (summary.otherDues > 0)
                _SummaryRow('Other Dues Collected', summary.otherDuesPaid),
              _SummaryRow('Share Refund Paid', summary.shareRefundPaid),
              const Divider(),
              _SummaryRow('Remaining Unsettled', summary.totalRemainingUnsettled),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.declineRed.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'This will deactivate the member\'s login account, revoke app access, and move them to Closed Members / Former Members.',
                  style: TextStyle(fontSize: 12, color: AppTheme.declineRed),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.declineRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm & Close Membership'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _submitting = true);
    try {
      await _service.closeMemberWithSettlement(
        ngoId: widget.session.ngoId,
        username: widget.memberUsername,
        memberId: widget.memberId,
        userDocId: widget.userDocId,
        reason: _reasonCtrl.text.trim(),
        paymentDate: _paymentDate,
        otherDues: _parseNum(_otherDuesCtrl),
        applyShareOffset: _applyShareOffset,
        finalLoanRepayment: summary.finalLoanRepayment,
        otherDuesPaid: summary.otherDuesPaid,
        loanWriteOff: summary.loanWriteOff,
        writeOffReason: writeOffReason,
        shareRefundPaid: summary.shareRefundPaid,
        remarks: _remarksCtrl.text.trim(),
        performedBy: widget.session.username,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${member.name} (${member.username}) membership closed and settled successfully.',
          ),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Settlement failed: $e'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Member Exit & Settlement')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null || _member == null || _settings == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Member Exit & Settlement')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_loadError ?? 'Unable to load member financial details.'),
          ),
        ),
      );
    }

    final member = _member!;
    final settings = _settings!;
    final summary = _currentSummary();

    return Scaffold(
      appBar: AppBar(
        title: Text('Close Membership • ${member.username}'),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 12.1 Member Financial Position Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.name,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Member ID: ${member.memberId}  •  Username: ${member.username}',
                                      style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              StatusBadge(status: member.status),
                            ],
                          ),
                          const Divider(height: 20),
                          _SummaryRow(
                            'Total Shares Contributed',
                            _totalSharesCount.toDouble(),
                            isCount: true,
                          ),
                          _SummaryRow(
                            'Total Share Amount Contributed',
                            _totalShareAmount,
                          ),
                          _SummaryRow(
                            'Refundable Share Amount (${settings.shareRefundPercentage.toStringAsFixed(0)}%)',
                            _refundableShareAmount,
                            highlightColor: AppTheme.approveGreen,
                          ),
                          const Divider(),
                          _SummaryRow('Original Loan Amount', _originalLoanAmount),
                          _SummaryRow('Total EMI Paid', _totalEmiPaid),
                          _SummaryRow(
                            'Remaining Loan Balance',
                            _remainingLoanBalance,
                            highlightColor: _remainingLoanBalance > 0
                                ? AppTheme.declineRed
                                : null,
                          ),
                          _SummaryRow('Pending EMI Amount', _pendingEmiAmount),
                          if (_pendingLoanRequestsCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                '$_pendingLoanRequestsCount pending loan request(s) will be automatically cancelled upon closure.',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.pendingAmber,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 12.2 Settlement Controls Card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Financial Settlement',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primaryTeal,
                            ),
                          ),
                          const Divider(),
                          if (settings.allowShareLoanOffset &&
                              _refundableShareAmount > 0 &&
                              _remainingLoanBalance > 0)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Adjust Refundable Shares Against Outstanding Loan',
                              ),
                              subtitle: Text(
                                'Automatically offsets up to ${AppFormatters.currency(_refundableShareAmount)} against ${AppFormatters.currency(_remainingLoanBalance)} loan.',
                              ),
                              value: _applyShareOffset,
                              onChanged: (v) {
                                _applyShareOffset = v;
                                _recalculateSuggestedAmounts(resetValues: true);
                              },
                            ),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _otherDuesCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Other Outstanding Dues (₹)',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _otherDuesPaidCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Other Dues Collected (₹)',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                            ],
                          ),
                          if (_remainingLoanBalance > 0) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _loanRepaymentCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: 'Final Loan Repayment Received (₹)',
                                helperText:
                                    'Required after share adjustment: ${AppFormatters.currency(summary.loanAfterAdjustment)}',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Record Authorised Loan Exception / Write-Off',
                              ),
                              value: _enableWriteOff,
                              onChanged: (v) {
                                setState(() {
                                  _enableWriteOff = v;
                                  if (!v) _writeOffCtrl.text = '0';
                                });
                              },
                            ),
                            if (_enableWriteOff) ...[
                              TextFormField(
                                controller: _writeOffCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Write-Off Amount (₹) *',
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _writeOffReasonCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Authorised Exception Reason *',
                                ),
                                validator: (v) {
                                  if (_enableWriteOff &&
                                      _parseNum(_writeOffCtrl) > 0 &&
                                      (v?.trim().isEmpty ?? true)) {
                                    return 'Authorised reason is required for write-off';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ],
                          if (_refundableShareAmount > 0) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _shareRefundCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: 'Share Refund Paid to Member (₹)',
                                helperText:
                                    'Final net refund payable: ${AppFormatters.currency(summary.netRefundPayable)}',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                          const SizedBox(height: 12),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.calendar_today),
                            title: const Text('Settlement Date'),
                            subtitle: Text(AppFormatters.dateShort(_paymentDate)),
                            trailing: TextButton(
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _paymentDate,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100),
                                );
                                if (picked != null) {
                                  setState(() => _paymentDate = picked);
                                }
                              },
                              child: const Text('Change'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            children: [
                              'Voluntary Withdrawal',
                              'Relocation',
                              'Removed by Admin',
                            ]
                                .map(
                                  (r) => ActionChip(
                                    label: Text(r),
                                    onPressed: () =>
                                        setState(() => _reasonCtrl.text = r),
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _reasonCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Reason for Leaving / Closure *',
                            ),
                            validator: (v) => (v?.trim().isEmpty ?? true)
                                ? 'Reason for closure is required'
                                : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _remarksCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Settlement Remarks (optional)',
                            ),
                            maxLines: 2,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 12.3 Live Final Settlement Summary Card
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
                                  'Final Settlement Summary',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                              ),
                              StatusBadge(
                                status: summary.isFullySettled
                                    ? 'Settled'
                                    : 'Unsettled',
                              ),
                            ],
                          ),
                          const Divider(),
                          _SummaryRow(
                            'Refundable Share Amount',
                            summary.refundableShareAmount,
                          ),
                          _SummaryRow(
                            'Remaining Loan Balance',
                            summary.remainingLoanBalance,
                          ),
                          if (summary.shareToLoanAdjustment > 0)
                            _SummaryRow(
                              'Adjustment (Share-to-Loan Offset)',
                              summary.shareToLoanAdjustment,
                              highlightColor: AppTheme.primaryBlue,
                            ),
                          _SummaryRow(
                            'Final Refund Payable',
                            summary.netRefundPayable,
                            highlightColor: AppTheme.approveGreen,
                          ),
                          _SummaryRow(
                            'Final Loan Repayment Received',
                            summary.finalLoanRepayment,
                          ),
                          _SummaryRow(
                            'Share Refund Paid',
                            summary.shareRefundPaid,
                          ),
                          if (summary.loanWriteOff > 0)
                            _SummaryRow(
                              'Authorised Loan Write-Off',
                              summary.loanWriteOff,
                              highlightColor: AppTheme.pendingAmber,
                            ),
                          const Divider(),
                          _SummaryRow(
                            'Remaining Unsettled Amount',
                            summary.totalRemainingUnsettled,
                            highlightColor: summary.isFullySettled
                                ? AppTheme.approveGreen
                                : AppTheme.declineRed,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.declineRed,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: (_submitting || !summary.isFullySettled)
                        ? null
                        : _confirmAndClose,
                    icon: _submitting
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.person_off),
                    label: const Text('Confirm Settlement & Close Membership'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final double amount;
  final bool isCount;
  final Color? highlightColor;

  const _SummaryRow(
    this.label,
    this.amount, {
    this.isCount = false,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            isCount ? amount.toInt().toString() : AppFormatters.currency(amount),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: highlightColor,
            ),
          ),
        ],
      ),
    );
  }
}
