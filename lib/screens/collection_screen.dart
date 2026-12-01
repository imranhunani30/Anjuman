import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class CollectionScreen extends StatefulWidget {
  final String ngoId;
  const CollectionScreen({super.key, required this.ngoId});
  @override State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  final _service = FirestoreService();
  double shareAmount = 1000;
  double fundBalance = 0;

  @override void initState() { super.initState(); _load(); }
  void _load() async {
    shareAmount = await _service.getShareAmount(widget.ngoId);
    fundBalance = await _service.getFundBalance(widget.ngoId);
    setState(() {});
  }

  void _collectMember(String memberUsername, double emiDue, String loanId) {
    double defaultTotal = shareAmount + emiDue;
    final amountCtrl = TextEditingController(text: defaultTotal.toStringAsFixed(0));
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Collect - $memberUsername'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Share Due: ₹$shareAmount'),
          Text('EMI Due: ₹$emiDue'),
          const SizedBox(height: 10),
          TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Actual Amount Received (Cash)')),
          const SizedBox(height: 8),
          const Text('Date/Time will be auto taken from mobile', style: TextStyle(fontSize: 11, color: Colors.grey)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              await _service.recordCollection(ngoId: widget.ngoId, memberUsername: memberUsername, loanId: loanId, shareAmount: shareAmount, totalReceived: double.parse(amountCtrl.text), monthYear: 'Nov-2026');
              Navigator.pop(context); _load();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Payment Recorded')));
            },
            child: const Text('Mark Paid')),
        ],
      ),
    );
  }

  @override Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Collection - Fund: ₹$fundBalance')),
      body: Column(children: [
        ListTile(
          title: Text('Share Amount: ₹$shareAmount'),
          trailing: IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () async {
              final ctrl = TextEditingController(text: shareAmount.toString());
              showDialog(context: context, builder: (_) => AlertDialog(
                title: const Text('Change Share Amount'),
                content: TextField(controller: ctrl, keyboardType: TextInputType.number),
                actions: [ElevatedButton(onPressed: () async {
                  await _service.updateShareAmount(widget.ngoId, double.parse(ctrl.text));
                  Navigator.pop(context); _load();
                }, child: const Text('Save'))],
              ));
            },
          ),
        ),
        ListTile(
          title: const Text('xyz001 - Ramesh'),
          subtitle: Text('Share ₹$shareAmount + EMI ₹2000 = ₹${shareAmount + 2000}'),
          trailing: ElevatedButton(onPressed: () => _collectMember('xyz001', 2000, 'loanId123'), child: const Text('Collect')),
        ),
      ]),
    );
  }
}