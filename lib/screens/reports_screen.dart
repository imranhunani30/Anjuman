import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class ReportsScreen extends StatefulWidget {
  final String ngoId;
  const ReportsScreen({super.key, required this.ngoId});
  @override State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _service = FirestoreService();
  String monthYear = 'Nov-2026';
  List<String> defaulters = [];
  Map<String, dynamic>? monthlyReport;
  double fundBalance = 0;
  void _load() async {
    defaulters = await _service.getDefaulters(widget.ngoId, monthYear);
    monthlyReport = await _service.getMonthlyReport(widget.ngoId, monthYear);
    fundBalance = await _service.getFundBalance(widget.ngoId);
    setState(() {});
  }
  @override void initState() { super.initState(); _load(); }
  @override Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Reports - $monthYear')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Card(child: ListTile(title: const Text('Fund Balance'), trailing: Text('₹$fundBalance', style: const TextStyle(fontWeight: FontWeight.bold)))),
          Card(child: ListTile(title: const Text('Total Collected This Month'), trailing: Text('₹${monthlyReport?['totalCollected'] ?? 0}'))),
          Card(child: ListTile(title: const Text('Members Paid This Month'), trailing: Text('${monthlyReport?['membersPaid'] ?? 0}'))),
          const SizedBox(height: 16),
          Text('Defaulters - Not Paid ($monthYear): ${defaulters.length}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
          Expanded(child: ListView.builder(itemCount: defaulters.length, itemBuilder: (_, i) => ListTile(leading: const Icon(Icons.warning, color: Colors.red), title: Text(defaulters[i])))),
        ]),
      ),
    );
  }
}