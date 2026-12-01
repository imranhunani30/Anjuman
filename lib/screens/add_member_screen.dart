import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class AddMemberScreen extends StatelessWidget {
  final String ngoId;
  const AddMemberScreen({super.key, required this.ngoId});
  @override Widget build(BuildContext context) {
    final nameCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final service = FirestoreService();
    return Scaffold(
      appBar: AppBar(title: const Text('Add Member')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Member Name')),
          TextField(controller: passCtrl, decoration: const InputDecoration(labelText: 'Set Member Password')),
          ElevatedButton(
            onPressed: () async {
              String username = await service.addMember(ngoId: ngoId, memberName: nameCtrl.text, memberPassword: passCtrl.text);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Member Created: $username')));
            },
            child: const Text('Create Member')),
        ]),
      ),
    );
  }
}