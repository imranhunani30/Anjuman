import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

/// Shown on first-time login when a user has a temporary password.
/// Allows changing the password immediately or skipping with a dashboard reminder.
class FirstTimePasswordScreen extends StatefulWidget {
  final AuthSession session;
  final String currentTempPassword;
  final VoidCallback onCompleted;
  final VoidCallback onSkipped;

  const FirstTimePasswordScreen({
    super.key,
    required this.session,
    required this.currentTempPassword,
    required this.onCompleted,
    required this.onSkipped,
  });

  @override
  State<FirstTimePasswordScreen> createState() => _FirstTimePasswordScreenState();
}

class _FirstTimePasswordScreenState extends State<FirstTimePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _authService = AuthService();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _submitting = false;

  @override
  void dispose() {
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveNewPassword() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      await _authService.changeCurrentUserPassword(
        ngoId: widget.session.ngoId,
        username: widget.session.username,
        oldPassword: widget.currentTempPassword,
        newPassword: _newPassCtrl.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password updated successfully!'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
      widget.onCompleted();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update password: $e'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Update Temporary Password'),
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.security_update_good,
                        size: 52,
                        color: AppTheme.primaryTeal,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Welcome, ${widget.session.name}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Username: ${widget.session.username}\n'
                        'You are logging in with a temporary password. '
                        'For security, please set a new personal password.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 22),
                      TextFormField(
                        controller: _newPassCtrl,
                        obscureText: _obscureNew,
                        decoration: InputDecoration(
                          labelText: 'New Password *',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureNew ? Icons.visibility_off : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _obscureNew = !_obscureNew),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) return 'Enter a new password';
                          if (v.length < 6) {
                            return 'Password must be at least 6 characters';
                          }
                          if (v == widget.currentTempPassword) {
                            return 'New password must differ from temporary password';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _confirmPassCtrl,
                        obscureText: _obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'Confirm New Password *',
                          prefixIcon: const Icon(Icons.lock_reset),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirm
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _obscureConfirm = !_obscureConfirm),
                          ),
                        ),
                        validator: (v) {
                          if (v != _newPassCtrl.text) {
                            return 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 22),
                      ElevatedButton(
                        onPressed: _submitting ? null : _saveNewPassword,
                        child: _submitting
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Save New Password'),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _submitting ? null : widget.onSkipped,
                        child: const Text('Skip for Now (Remind me on dashboard)'),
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

/// Persistent reminder banner shown on dashboards when temporary password was skipped.
class TempPasswordReminderBanner extends StatelessWidget {
  final VoidCallback onChangeNow;

  const TempPasswordReminderBanner({
    super.key,
    required this.onChangeNow,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.pendingAmber.withOpacity(0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.pendingAmber.withOpacity(0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppTheme.pendingAmber),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'You are still using a temporary password. Please change it for account security.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
          TextButton(
            onPressed: onChangeNow,
            child: const Text('Change Now'),
          ),
        ],
      ),
    );
  }
}
