import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../theme/app_theme.dart';

class ProfileScreen extends StatefulWidget {
  final AuthSession session;
  final VoidCallback? onPasswordChanged;

  const ProfileScreen({
    super.key,
    required this.session,
    this.onPasswordChanged,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authService = AuthService();
  final _firestoreService = FirestoreService();

  final _oldCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _oldCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await _authService.changeCurrentUserPassword(
        ngoId: widget.session.ngoId,
        username: widget.session.username,
        oldPassword: _oldCtrl.text,
        newPassword: _newCtrl.text,
      );
      _oldCtrl.clear();
      _newCtrl.clear();
      _confirmCtrl.clear();
      widget.onPasswordChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password changed successfully!'),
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
    return Scaffold(
      appBar: AppBar(title: const Text('My Profile & Password')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StreamBuilder<UserModel?>(
                  stream: _firestoreService.streamMember(
                    widget.session.ngoId,
                    widget.session.username,
                  ),
                  builder: (context, snap) {
                    final u = snap.data;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.session.name,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${widget.session.username} • ${widget.session.anjumanName}',
                              style: const TextStyle(color: AppTheme.textSecondary),
                            ),
                            if (u != null) ...[
                              const Divider(height: 20),
                              _row('Contact', u.contactNumber),
                              _row('Email', u.email.isEmpty ? '-' : u.email),
                              _row('City / State', '${u.city}, ${u.state}'),
                              _row('Address', u.address),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Change Password',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primaryTeal,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _oldCtrl,
                            obscureText: true,
                            decoration: const InputDecoration(labelText: 'Old Password *'),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _newCtrl,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'New Password (min 6 chars) *',
                            ),
                            validator: (v) =>
                                (v == null || v.length < 6) ? 'Minimum 6 chars' : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _confirmCtrl,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Confirm New Password *',
                            ),
                            validator: (v) =>
                                v != _newCtrl.text ? 'Passwords do not match' : null,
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
      ),
    );
  }

  Widget _row(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text('$label:', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Text(val.isEmpty ? '-' : val)),
        ],
      ),
    );
  }
}
