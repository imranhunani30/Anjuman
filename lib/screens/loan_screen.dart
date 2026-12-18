import 'package:flutter/material.dart';
import '../models/financial_settings_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/loan_rules.dart';
import '../theme/app_theme.dart';
import '../utils/username_generator.dart';

class LoanScreen extends StatefulWidget {
  final AuthSession session;
  const LoanScreen({super.key, required this.session});

  @override
  State<LoanScreen> createState() => _LoanScreenState();
}

class _LoanScreenState extends State<LoanScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = FirestoreService();
  final _amountCtrl = TextEditingController();
  final _tenureCtrl = TextEditingController();
  final _purposeCtrl = TextEditingController();

  FinancialSettingsModel? _settings;
  LoanEligibilityResult? _eligibility;
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadRules();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _tenureCtrl.dispose();
    _purposeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRules() async {
    try {
      final settings = await _service.getFinancialSettings(widget.session.ngoId);
      final elig = await _service.evaluateMemberLoanEligibility(
        ngoId: widget.session.ngoId,
        username: widget.session.username,
        memberId: widget.session.memberId,
        userDocId: widget.session.userDocId,
      );
      if (!mounted) return;
      _amountCtrl.text = settings.defaultLoanAmount.toStringAsFixed(0);
      _tenureCtrl.text = settings.defaultRepaymentMonths.toString();
      setState(() {
        _settings = settings;
        _eligibility = elig;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading loan settings: $e')),
      );
    }
  }

  Future<void> _submitLoan() async {
    if (!_formKey.currentState!.validate()) return;
    final amount = double.parse(_amountCtrl.text.trim());
    final tenure = int.parse(_tenureCtrl.text.trim());

    setState(() => _submitting = true);
    try {
      await _service.requestLoan(
        ngoId: widget.session.ngoId,
        memberUsername: widget.session.username,
        memberName: widget.session.name,
        memberId: widget.session.memberId,
        userDocId: widget.session.userDocId,
        amount: amount,
        tenureMonths: tenure,
        purpose: _purposeCtrl.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Loan request submitted for Anjuman Admin review.'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Apply for Loan')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final settings = _settings!;
    final enteredAmount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    final enteredTenure = int.tryParse(_tenureCtrl.text.trim()) ?? 1;
    final estimatedEmi = LoanRules.calculateMonthlyEmi(
      principal: enteredAmount,
      tenureMonths: enteredTenure > 0 ? enteredTenure : 1,
      settings: settings,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Apply for Loan')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Anjuman: ${widget.session.anjumanName}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primaryTeal,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Permitted Range: ${AppFormatters.currency(settings.minLoanAmount)} – '
                          '${AppFormatters.currency(_eligibility?.maxPermittedAmount ?? settings.maxLoanAmount)}\n'
                          'Terms: Interest-Free (0% interest, pooled Anjuman fund)',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _amountCtrl,
                        readOnly: settings.lockLoanAmountToDefault,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Loan Amount (₹) *',
                          prefixIcon: const Icon(Icons.currency_rupee),
                          helperText: settings.lockLoanAmountToDefault
                              ? 'Fixed by Anjuman Admin (${AppFormatters.currency(settings.defaultLoanAmount)})'
                              : null,
                        ),
                        validator: (v) {
                          final amt = double.tryParse(v?.trim() ?? '');
                          if (amt == null || amt <= 0) return 'Enter a valid amount';
                          if (amt < settings.minLoanAmount) {
                            return 'Minimum is ${AppFormatters.currency(settings.minLoanAmount)}';
                          }
                          if (amt > settings.maxLoanAmount) {
                            return 'Maximum is ${AppFormatters.currency(settings.maxLoanAmount)}';
                          }
                          if (_eligibility != null &&
                              amt > _eligibility!.maxPermittedAmount) {
                            return 'Exceeds available permitted balance (${AppFormatters.currency(_eligibility!.maxPermittedAmount)})';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _tenureCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Repayment Tenure (Months) *',
                          prefixIcon: Icon(Icons.schedule),
                        ),
                        validator: (v) {
                          final t = int.tryParse(v?.trim() ?? '');
                          if (t == null || t < 1 || t > 120) {
                            return 'Enter tenure between 1 and 120 months';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _purposeCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Purpose / Remarks (Optional)',
                          prefixIcon: Icon(Icons.notes),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryTeal.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Monthly EMI: ${AppFormatters.currency(estimatedEmi)} / month',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.primaryTeal,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${AppFormatters.currency(enteredAmount)} ÷ ${enteredTenure > 0 ? enteredTenure : 1} months (Interest-Free)',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed:
                            (_submitting || !(_eligibility?.eligible ?? false))
                                ? null
                                : _submitLoan,
                        icon: _submitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.send),
                        label: const Text('Submit Loan Application'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
