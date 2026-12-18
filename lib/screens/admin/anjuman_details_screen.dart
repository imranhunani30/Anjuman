import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class AnjumanDetailsScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback onPasswordChanged;

  const AnjumanDetailsScreen({
    super.key,
    required this.session,
    required this.onPasswordChanged,
  });

  @override
  State<AnjumanDetailsScreen> createState() => _AnjumanDetailsScreenState();
}

class _AnjumanDetailsScreenState extends State<AnjumanDetailsScreen> {
  final _service = FirestoreService();
  final _authService = AuthService();
  final _formKey = GlobalKey<FormState>();
  final _oldPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _oldPassCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await _authService.changeCurrentUserPassword(
        ngoId: widget.session.ngoId,
        username: widget.session.username,
        oldPassword: _oldPassCtrl.text,
        newPassword: _newPassCtrl.text,
      );
      _oldPassCtrl.clear();
      _newPassCtrl.clear();
      widget.onPasswordChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin password updated successfully!'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AnjumanModel?>(
      stream: _service.streamAnjuman(widget.session.ngoId),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final a = snap.data;
        if (a == null) return const Center(child: Text('Anjuman details not found.'));

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  a.ngoName,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              StatusBadge(status: a.status),
                            ],
                          ),
                          const Divider(height: 24),
                          _row('Anjuman Code / ID', a.id),
                          _row('Abbreviation', a.abbreviation),
                          _row('Admin Username', a.adminUsername),
                          _row('Admin Name', a.adminName),
                          _row('Contact Number', a.contactNumber),
                          _row('Email', a.email.isEmpty ? '-' : a.email),
                          _row('Operating Duration', a.operatingDuration),
                          _row('Available Balance', AppFormatters.currency(a.availableBalance)),
                          _row('Registered On', AppFormatters.dateShort(a.createdAt)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Change Admin Password',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryTeal,
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _oldPassCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'Current Password *',
                              ),
                              validator: (v) =>
                                  (v == null || v.isEmpty) ? 'Required' : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _newPassCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'New Password (min 6 characters) *',
                              ),
                              validator: (v) =>
                                  (v == null || v.length < 6) ? 'Minimum 6 chars' : null,
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: _saving ? null : _changePassword,
                              child: _saving
                                  ? const CircularProgressIndicator(color: Colors.white)
                                  : const Text('Update Password'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _row(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Text('$label:', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Text(val.isEmpty ? '-' : val)),
        ],
      ),
    );
  }
}
