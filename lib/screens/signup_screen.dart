import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/anjuman_model.dart';
import '../services/firestore_service.dart';
import '../services/sms_service.dart';
import '../theme/app_theme.dart';
import '../utils/username_generator.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = FirestoreService();

  // Top-level User Type selection ('Admin' or 'Member')
  String _userType = 'Member';

  // Member: selected approved Anjuman ID
  String? _selectedAnjumanId;

  // Admin: Anjuman details
  final _anjumanNameCtrl = TextEditingController();
  final _totalMembersCtrl = TextEditingController();
  final _operatingDurationCtrl = TextEditingController();

  // Shared / Personal details
  final _fullNameCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _altMobileCtrl = TextEditingController();
  final _refMemberCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  String _gender = 'Male';

  bool _submitting = false;

  @override
  void dispose() {
    _anjumanNameCtrl.dispose();
    _totalMembersCtrl.dispose();
    _operatingDurationCtrl.dispose();
    _fullNameCtrl.dispose();
    _contactCtrl.dispose();
    _emailCtrl.dispose();
    _altMobileCtrl.dispose();
    _refMemberCtrl.dispose();
    _dobCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final initial = DateTime(now.year - 25, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1930),
      lastDate: DateTime(now.year - 16, now.month, now.day),
    );
    if (picked != null) {
      _dobCtrl.text = AppFormatters.dateShort(picked);
    }
  }

  String? _requiredValidator(String? val, String label) {
    if (val == null || val.trim().isEmpty) {
      return '$label is required';
    }
    return null;
  }

  String? _mobileValidator(String? val, {bool optional = false}) {
    final v = val?.trim() ?? '';
    if (v.isEmpty) {
      return optional ? null : 'Contact number is required';
    }
    if (!RegExp(r'^[0-9+\-\s]{10,15}$').hasMatch(v)) {
      return 'Enter a valid 10-digit mobile number';
    }
    return null;
  }

  String? _emailValidator(String? val) {
    final v = val?.trim() ?? '';
    if (v.isEmpty) return null; // Optional
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_userType == 'Member' && _selectedAnjumanId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select an approved Anjuman'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      if (_userType == 'Admin') {
        await _service.submitAnjumanRegistrationRequest(
          anjumanName: _anjumanNameCtrl.text,
          totalMembers: int.parse(_totalMembersCtrl.text.trim()),
          contactNumber: _contactCtrl.text,
          operatingDuration: _operatingDurationCtrl.text,
          anjumanEmail: _emailCtrl.text,
          applicantName: _fullNameCtrl.text,
          gender: _gender,
          dob: _dobCtrl.text,
          city: _cityCtrl.text,
          state: _stateCtrl.text,
          address: _addressCtrl.text,
          alternateMobile: _altMobileCtrl.text,
        );
        if (!mounted) return;
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: AppTheme.approveGreen),
                SizedBox(width: 8),
                Expanded(child: Text('Registration Request Submitted')),
              ],
            ),
            content: const Text(
              'Your Anjuman Admin registration request has been sent to the Super Admin for approval.\n\n'
              'Once approved, your Admin username and temporary password will be created and sent to your registered mobile number.',
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Back to Login'),
              ),
            ],
          ),
        );
        if (mounted) Navigator.pop(context);
      } else {
        final result = await _service.registerMember(
          ngoId: _selectedAnjumanId!,
          fullName: _fullNameCtrl.text,
          contactNumber: _contactCtrl.text,
          email: _emailCtrl.text,
          referenceMemberName: _refMemberCtrl.text,
          gender: _gender,
          dob: _dobCtrl.text,
          city: _cityCtrl.text,
          state: _stateCtrl.text,
          address: _addressCtrl.text,
          alternateMobile: _altMobileCtrl.text,
        );
        if (!mounted) return;
        final smsResult = result['smsResult'] as SmsDispatchResult;
        final username = result['username'].toString();
        final tempPassword = result['temporaryPassword'].toString();

        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.verified_user, color: AppTheme.approveGreen),
                SizedBox(width: 8),
                Expanded(child: Text('Member Account Created')),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Anjuman: ${result['anjumanName']}'),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryTeal.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.primaryTeal.withOpacity(0.3)),
                  ),
                  child: SelectableText(
                    'Username: $username\nTemporary Password: $tempPassword',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  smsResult.sentRemotely
                      ? 'Credentials sent via SMS to ${result['contactNumber']}.'
                      : 'Note: ${smsResult.message} Please save or copy your credentials above before logging in.',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                ),
              ],
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.copy),
                label: const Text('Copy'),
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: 'Username: $username\nPassword: $tempPassword'),
                  );
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Credentials copied to clipboard')),
                  );
                },
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Proceed to Login'),
              ),
            ],
          ),
        );
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Registration failed: $e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _userType == 'Admin';
    return Scaffold(
      appBar: AppBar(title: const Text('Create Account')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Registration Form',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Fields marked with * are required.',
                        style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 18),

                      // FIRST FIELD AT TOP: User Type Selection
                      DropdownButtonFormField<String>(
                        value: _userType,
                        decoration: const InputDecoration(
                          labelText: 'User Type *',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Admin', child: Text('Admin (Register New Anjuman)')),
                          DropdownMenuItem(value: 'Member', child: Text('Member (Join Approved Anjuman)')),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() {
                            _userType = val;
                            _selectedAnjumanId = null;
                          });
                        },
                      ),
                      const SizedBox(height: 20),

                      // CONDITION 1 vs CONDITION 2
                      if (isAdmin) ...[
                        _sectionTitle('Anjuman Details'),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _anjumanNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Name of the Anjuman *',
                            hintText: 'e.g. Anjuman-e-Amanat Bilasudi',
                            prefixIcon: Icon(Icons.account_balance_outlined),
                          ),
                          validator: (v) => _requiredValidator(v, 'Anjuman Name'),
                        ),
                        const SizedBox(height: 12),
                        _responsiveRow(
                          context,
                          TextFormField(
                            controller: _totalMembersCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Total Number of Members *',
                              prefixIcon: Icon(Icons.groups_outlined),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Total members is required';
                              }
                              final n = int.tryParse(v.trim());
                              if (n == null || n <= 0) return 'Enter a valid number > 0';
                              return null;
                            },
                          ),
                          TextFormField(
                            controller: _operatingDurationCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Operating Duration (Months / Years) *',
                              hintText: 'e.g. 2 Years / 18 Months',
                              prefixIcon: Icon(Icons.timelapse),
                            ),
                            validator: (v) => _requiredValidator(v, 'Operating duration'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          initialValue: '1 Month',
                          readOnly: true,
                          enabled: false,
                          decoration: const InputDecoration(
                            labelText: 'License Duration (Trial)',
                            prefixIcon: Icon(Icons.verified_user_outlined),
                            suffixIcon: Icon(Icons.lock_outline, size: 18),
                            helperText:
                                'Default 1-Month trial period assigned on registration (controlled by Super Admin).',
                          ),
                        ),
                        const SizedBox(height: 18),
                        _sectionTitle('Personal Details of the Applicant'),
                        const SizedBox(height: 10),
                      ] else ...[
                        _sectionTitle('Select Your Approved Anjuman'),
                        const SizedBox(height: 10),
                        StreamBuilder<List<AnjumanModel>>(
                          stream: _service.streamApprovedAnjumans(),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return Text(
                                'Error loading Anjumans: ${snapshot.error}',
                                style: const TextStyle(color: AppTheme.declineRed),
                              );
                            }
                            if (!snapshot.hasData) {
                              return const LinearProgressIndicator();
                            }
                            final anjumans = snapshot.data!;
                            return DropdownButtonFormField<String>(
                              value: anjumans.any((a) => a.id == _selectedAnjumanId)
                                  ? _selectedAnjumanId
                                  : null,
                              decoration: const InputDecoration(
                                labelText: 'Name of the Anjuman *',
                                prefixIcon: Icon(Icons.account_balance),
                              ),
                              hint: Text(
                                anjumans.isEmpty
                                    ? 'No approved Anjumans available yet'
                                    : 'Choose your Anjuman',
                              ),
                              items: anjumans
                                  .map(
                                    (a) => DropdownMenuItem(
                                      value: a.id,
                                      child: Text('${a.ngoName} (${a.abbreviation})'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setState(() => _selectedAnjumanId = v),
                              validator: (v) =>
                                  v == null ? 'Please select an Anjuman' : null,
                            );
                          },
                        ),
                        const SizedBox(height: 18),
                        _sectionTitle('Member Registration Details'),
                        const SizedBox(height: 10),
                      ],

                      TextFormField(
                        controller: _fullNameCtrl,
                        decoration: InputDecoration(
                          labelText: isAdmin ? 'Full Name of Applicant *' : 'Full Name of Member *',
                          prefixIcon: const Icon(Icons.person_outline),
                        ),
                        validator: (v) => _requiredValidator(v, 'Full name'),
                      ),
                      const SizedBox(height: 12),

                      _responsiveRow(
                        context,
                        TextFormField(
                          controller: _contactCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Contact Number *',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          validator: (v) => _mobileValidator(v),
                        ),
                        TextFormField(
                          controller: _altMobileCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Alternate Mobile Number (Optional)',
                            prefixIcon: Icon(Icons.phone_android_outlined),
                          ),
                          validator: (v) => _mobileValidator(v, optional: true),
                        ),
                      ),
                      const SizedBox(height: 12),

                      _responsiveRow(
                        context,
                        TextFormField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Email ID (Optional)',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: _emailValidator,
                        ),
                        !isAdmin
                            ? TextFormField(
                                controller: _refMemberCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Reference Member Name *',
                                  prefixIcon: Icon(Icons.how_to_reg_outlined),
                                ),
                                validator: (v) =>
                                    _requiredValidator(v, 'Reference member name'),
                              )
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 12),

                      _responsiveRow(
                        context,
                        DropdownButtonFormField<String>(
                          value: _gender,
                          decoration: const InputDecoration(
                            labelText: 'Gender *',
                            prefixIcon: Icon(Icons.wc_outlined),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'Male', child: Text('Male')),
                            DropdownMenuItem(value: 'Female', child: Text('Female')),
                            DropdownMenuItem(value: 'Other', child: Text('Other')),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _gender = v);
                          },
                        ),
                        TextFormField(
                          controller: _dobCtrl,
                          readOnly: true,
                          onTap: _pickDob,
                          decoration: const InputDecoration(
                            labelText: 'Date of Birth *',
                            prefixIcon: Icon(Icons.cake_outlined),
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                          validator: (v) => _requiredValidator(v, 'Date of birth'),
                        ),
                      ),
                      const SizedBox(height: 12),

                      _responsiveRow(
                        context,
                        TextFormField(
                          controller: _cityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'City *',
                            prefixIcon: Icon(Icons.location_city_outlined),
                          ),
                          validator: (v) => _requiredValidator(v, 'City'),
                        ),
                        TextFormField(
                          controller: _stateCtrl,
                          decoration: const InputDecoration(
                            labelText: 'State *',
                            prefixIcon: Icon(Icons.map_outlined),
                          ),
                          validator: (v) => _requiredValidator(v, 'State'),
                        ),
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _addressCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Full Address *',
                          prefixIcon: Icon(Icons.home_outlined),
                        ),
                        validator: (v) => _requiredValidator(v, 'Full address'),
                      ),
                      const SizedBox(height: 22),

                      ElevatedButton.icon(
                        onPressed: _submitting ? null : _submit,
                        icon: _submitting
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(isAdmin ? Icons.send : Icons.person_add_alt_1),
                        label: Text(
                          isAdmin
                              ? 'Submit Registration Request for Approval'
                              : 'Register Member Account',
                        ),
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

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        color: AppTheme.primaryTeal,
      ),
    );
  }

  Widget _responsiveRow(BuildContext context, Widget left, Widget right) {
    if (AppTheme.isMobile(context)) {
      return Column(
        children: [
          left,
          if (right is! SizedBox) ...[
            const SizedBox(height: 12),
            right,
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        if (right is! SizedBox) ...[
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      ],
    );
  }
}
