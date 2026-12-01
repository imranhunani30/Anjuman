import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class ProfileScreen extends StatelessWidget {
  final String ngoId;
  final String username;
  final bool isAdmin;
  const ProfileScreen({super.key, required this.ngoId, required this.username, required this.isAdmin});
  @override Widget build(BuildContext context) {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final resetUserCtrl = TextEditingController();
    final resetPassCtrl = TextEditingController();
    final service = FirestoreService();
    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Password')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text('Logged in as: $username', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 20),
          const Text('Change My Password'),
          TextField(controller: oldCtrl, decoration: const InputDecoration(labelText: 'Old Password')),
          TextField(controller: newCtrl, decoration: const InputDecoration(labelText: 'New Password')),
          ElevatedButton(
            onPressed: () async {
              await service.changePassword(ngoId: ngoId, username: username, oldPassword: oldCtrl.text, newPassword: newCtrl.text);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password Changed')));
            },
            child: const Text('Change Password')),
          const Divider(height: 40),
          if (isAdmin) ...[
            const Text('Reset Member Password (Option A)', style: TextStyle(fontWeight: FontWeight.bold)),
            TextField(controller: resetUserCtrl, decoration: const InputDecoration(labelText: 'Member Username e.g. xyz001')),
            TextField(controller: resetPassCtrl, decoration: const InputDecoration(labelText: 'New Temporary Password')),
            ElevatedButton(
              onPressed: () async {
                await service.resetPassword(ngoId: ngoId, username: resetUserCtrl.text, newPassword: resetPassCtrl.text);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password Reset Done')));
              },
              child: const Text('Reset Member Password')),
          ] else ...[
            const Text('Forgot Password? Contact your NGO Admin (xyzadmin).\nThey will reset it for you.'),
          ],
        ]),
      ),
    );
  }
}