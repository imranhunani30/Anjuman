import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class LoanScreen extends StatelessWidget {
  final String ngoId;
  final String username;
  final bool isAdmin;
  const LoanScreen({super.key, required this.ngoId, required this.username, required this.isAdmin});
  @override Widget build(BuildContext context) {
    final amountCtrl = TextEditingController();
    final tenureCtrl = TextEditingController(text: '12');
    final service = FirestoreService();
    return Scaffold(
      appBar: AppBar(title: const Text('Loans')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          if (!isAdmin) ...[
            TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Loan Amount')),
            TextField(controller: tenureCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tenure in Months')),
            ElevatedButton(
              onPressed: () async {
                await service.requestLoan(ngoId: ngoId, memberUsername: username, amount: double.parse(amountCtrl.text), tenureMonths: int.parse(tenureCtrl.text));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Loan Request Sent')));
              },
              child: const Text('Request Loan')),
          ],
          if (isAdmin) ...[
            const Text('Pending Loans - Tap to Approve & Disburse Cash'),
          ],
        ]),
      ),
    );
  }
}