import 'package:flutter/material.dart';
import '../../models/financial_settings_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class AdminSettingsScreen extends StatefulWidget {
  final AuthSession session;
  const AdminSettingsScreen({super.key, required this.session});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = FirestoreService();

  bool _loading = true;
  bool _saving = false;

  // Share settings controllers
  final _defaultShareCtrl = TextEditingController();
  String _shareFrequency = 'Monthly';
  DateTime _shareEffectiveDate = DateTime.now();
  bool _isShareMandatory = true;
  bool _allowPartialOrExtraShare = true;
  bool _allowMultipleSharesPerMonth = false;

  // EMI settings controllers
  final _defaultEmiCtrl = TextEditingController();
  String _emiCalculationMode = 'tenure';
  String _emiFrequency = 'Monthly';
  final _defaultTenureCtrl = TextEditingController();
  final _emiDueDayCtrl = TextEditingController();
  bool _allowMultipleEmiPerMonth = true;

  // Loan amount & eligibility controllers
  final _defaultLoanCtrl = TextEditingController();
  bool _lockLoanAmountToDefault = false;
  final _minLoanCtrl = TextEditingController();
  final _maxLoanCtrl = TextEditingController();
  final _maxActiveLoansCtrl = TextEditingController();
  final _minSharesRequiredCtrl = TextEditingController();
  bool _requireSufficientBalance = true;

  // Member exit & share refund policy
  final _shareRefundPctCtrl = TextEditingController(text: '100');
  bool _allowShareLoanOffset = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _defaultShareCtrl.dispose();
    _defaultEmiCtrl.dispose();
    _defaultTenureCtrl.dispose();
    _emiDueDayCtrl.dispose();
    _defaultLoanCtrl.dispose();
    _minLoanCtrl.dispose();
    _maxLoanCtrl.dispose();
    _maxActiveLoansCtrl.dispose();
    _minSharesRequiredCtrl.dispose();
    _shareRefundPctCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final s = await _service.getFinancialSettings(widget.session.ngoId);
      if (!mounted) return;
      _defaultShareCtrl.text = s.defaultShareAmount.toStringAsFixed(0);
      _shareFrequency = s.shareFrequency;
      _shareEffectiveDate = s.shareEffectiveDate;
      _isShareMandatory = s.isShareMandatory;
      _allowPartialOrExtraShare = s.allowPartialOrExtraShare;
      _allowMultipleSharesPerMonth = s.allowMultipleSharesPerMonth;

      _defaultEmiCtrl.text = s.defaultEmiAmount.toStringAsFixed(0);
      _emiCalculationMode =
          s.emiCalculationMode == 'fixed_emi' ? 'fixed_emi' : 'tenure';
      _emiFrequency = s.emiFrequency;
      _defaultTenureCtrl.text = s.defaultRepaymentMonths.toString();
      _emiDueDayCtrl.text = s.emiDueDay.toString();
      _allowMultipleEmiPerMonth = s.allowMultipleEmiPerMonth;

      _defaultLoanCtrl.text = s.defaultLoanAmount.toStringAsFixed(0);
      _lockLoanAmountToDefault = s.lockLoanAmountToDefault;
      _minLoanCtrl.text = s.minLoanAmount.toStringAsFixed(0);
      _maxLoanCtrl.text = s.maxLoanAmount.toStringAsFixed(0);
      _maxActiveLoansCtrl.text = s.maxActiveLoansPerMember.toString();
      _minSharesRequiredCtrl.text = s.minSharesRequiredForLoan.toString();
      _requireSufficientBalance = s.requireSufficientAnjumanBalance;
      _shareRefundPctCtrl.text = s.shareRefundPercentage.toStringAsFixed(0);
      _allowShareLoanOffset = s.allowShareLoanOffset;

      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load settings: $e')),
      );
    }
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;
    final minLoan = double.parse(_minLoanCtrl.text.trim());
    final maxLoan = double.parse(_maxLoanCtrl.text.trim());
    if (minLoan > maxLoan) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Minimum loan amount cannot exceed maximum loan amount.'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final settings = FinancialSettingsModel(
        defaultShareAmount: double.parse(_defaultShareCtrl.text.trim()),
        shareFrequency: _shareFrequency,
        shareEffectiveDate: _shareEffectiveDate,
        isShareMandatory: _isShareMandatory,
        allowPartialOrExtraShare: _allowPartialOrExtraShare,
        allowMultipleSharesPerMonth: _allowMultipleSharesPerMonth,
        defaultEmiAmount: double.tryParse(_defaultEmiCtrl.text.trim()) ?? 0,
        emiCalculationMode: _emiCalculationMode,
        emiFrequency: _emiFrequency,
        defaultRepaymentMonths: int.parse(_defaultTenureCtrl.text.trim()),
        interestRatePercent: 0,
        emiDueDay: int.parse(_emiDueDayCtrl.text.trim()).clamp(1, 28),
        allowMultipleEmiPerMonth: _allowMultipleEmiPerMonth,
        defaultLoanAmount: double.parse(_defaultLoanCtrl.text.trim()),
        lockLoanAmountToDefault: _lockLoanAmountToDefault,
        minLoanAmount: minLoan,
        maxLoanAmount: maxLoan,
        maxActiveLoansPerMember: int.parse(_maxActiveLoansCtrl.text.trim()),
        minSharesRequiredForLoan: int.parse(_minSharesRequiredCtrl.text.trim()),
        requireSufficientAnjumanBalance: _requireSufficientBalance,
        shareRefundPercentage:
            double.parse(_shareRefundPctCtrl.text.trim()).clamp(0.0, 100.0),
        allowShareLoanOffset: _allowShareLoanOffset,
      );

      await _service.updateFinancialSettings(
        ngoId: widget.session.ngoId,
        settings: settings,
        updatedBy: widget.session.username,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Financial settings saved. Existing active loans retain their agreed terms.'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving settings: $e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Share, EMI & Loan Rules Configuration',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Changes apply to new share entries and future loan requests. Existing approved loans keep their original terms.',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 16),

                // 5.1 Share Amount Settings
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Share Amount Settings',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                        const Divider(),
                        TextFormField(
                          controller: _defaultShareCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Default Monthly Share Amount (₹) *',
                          ),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Enter amount > 0';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          value: _shareFrequency,
                          decoration: const InputDecoration(labelText: 'Share Collection Frequency'),
                          items: const [
                            DropdownMenuItem(value: 'Monthly', child: Text('Monthly')),
                            DropdownMenuItem(value: 'Quarterly', child: Text('Quarterly')),
                          ],
                          onChanged: (v) => setState(() => _shareFrequency = v ?? 'Monthly'),
                        ),
                        const SizedBox(height: 8),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Effective Date'),
                          subtitle: Text(AppFormatters.dateShort(_shareEffectiveDate)),
                          trailing: const Icon(Icons.calendar_today),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _shareEffectiveDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setState(() => _shareEffectiveDate = picked);
                            }
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Monthly Share Mandatory'),
                          value: _isShareMandatory,
                          onChanged: (v) => setState(() => _isShareMandatory = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Allow Partial or Additional Share Payments'),
                          value: _allowPartialOrExtraShare,
                          onChanged: (v) => setState(() => _allowPartialOrExtraShare = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Allow Multiple Share Entries per Month'),
                          value: _allowMultipleSharesPerMonth,
                          onChanged: (v) =>
                              setState(() => _allowMultipleSharesPerMonth = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 5.2 Loan EMI Settings
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Loan EMI Settings',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                        const Divider(),
                        DropdownButtonFormField<String>(
                          value: _emiCalculationMode,
                          decoration: const InputDecoration(
                            labelText: 'EMI Repayment Rule (Interest-Free)',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'tenure',
                              child: Text('Equal Monthly Principal (Loan Amount / Tenure)'),
                            ),
                            DropdownMenuItem(
                              value: 'fixed_emi',
                              child: Text('Fixed Default Monthly EMI Amount'),
                            ),
                          ],
                          onChanged: (v) =>
                              setState(() => _emiCalculationMode = v ?? 'tenure'),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _defaultEmiCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Default EMI Amount (used if Fixed EMI rule selected)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _defaultTenureCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Default Loan Repayment Duration (Months) *',
                          ),
                          validator: (v) {
                            final n = int.tryParse(v?.trim() ?? '');
                            if (n == null || n < 1) return 'Enter >= 1 month';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _emiDueDayCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'EMI Due Day of Month (1 - 28) *',
                          ),
                          validator: (v) {
                            final n = int.tryParse(v?.trim() ?? '');
                            if (n == null || n < 1 || n > 28) return 'Enter 1 to 28';
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          value: _emiFrequency,
                          decoration: const InputDecoration(labelText: 'EMI Collection Frequency'),
                          items: const [
                            DropdownMenuItem(value: 'Monthly', child: Text('Monthly')),
                          ],
                          onChanged: (v) => setState(() => _emiFrequency = v ?? 'Monthly'),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Allow Multiple EMI Payments per Month'),
                          value: _allowMultipleEmiPerMonth,
                          onChanged: (v) => setState(() => _allowMultipleEmiPerMonth = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 5.3 Loan Amount & Eligibility Settings
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Loan Amount & Eligibility Settings',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                        const Divider(),
                        TextFormField(
                          controller: _defaultLoanCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Default Loan Amount for All Members (₹) *',
                          ),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Enter > 0';
                            return null;
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Fix Loan Amount to Default Value for All Members'),
                          subtitle: const Text(
                            'When enabled, members apply with this fixed amount and choose their repayment tenure.',
                          ),
                          value: _lockLoanAmountToDefault,
                          onChanged: (v) =>
                              setState(() => _lockLoanAmountToDefault = v),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _minLoanCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Minimum Loan Amount (₹) *'),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Enter > 0';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _maxLoanCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Maximum Loan Amount per Member (₹) *'),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Enter > 0';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _maxActiveLoansCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Maximum Active Loans per Member *'),
                          validator: (v) {
                            final n = int.tryParse(v?.trim() ?? '');
                            if (n == null || n < 1) return 'Enter >= 1';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _minSharesRequiredCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Minimum Share Contributions Required for Loan Eligibility *',
                          ),
                          validator: (v) {
                            final n = int.tryParse(v?.trim() ?? '');
                            if (n == null || n < 0) return 'Enter >= 0';
                            return null;
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Require Sufficient Anjuman Available Balance'),
                          value: _requireSufficientBalance,
                          onChanged: (v) =>
                              setState(() => _requireSufficientBalance = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Section 4: Member Exit & Share Refund Policy
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Member Exit & Share Refund Policy',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                        const Divider(),
                        TextFormField(
                          controller: _shareRefundPctCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Refundable Share Percentage (%) *',
                            helperText:
                                'Percentage of contributed shares refundable when a member closes membership (0–100%).',
                          ),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n < 0 || n > 100) {
                              return 'Enter percentage between 0 and 100';
                            }
                            return null;
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Allow Share-to-Loan Offset on Exit',
                          ),
                          subtitle: const Text(
                            'Permits adjusting refundable shares against any remaining loan balance during exit settlement.',
                          ),
                          value: _allowShareLoanOffset,
                          onChanged: (v) =>
                              setState(() => _allowShareLoanOffset = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                ElevatedButton.icon(
                  onPressed: _saving ? null : _saveSettings,
                  icon: _saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save),
                  label: const Text('Save Financial Settings'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
