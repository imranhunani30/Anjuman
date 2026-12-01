import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class MemberDashboard extends StatefulWidget {
  final String ngoId;
  final String username;
  const MemberDashboard({super.key, required this.ngoId, required this.username});
  @override State<MemberDashboard> createState() => _MemberDashboardState();
}

class _MemberDashboardState extends State<MemberDashboard> {
  final _service = FirestoreService();
  Map<String, dynamic>? summary;
  @override void initState() { super.initState(); _load(); }
  void _load() async {
    summary = await _service.getMemberSummary(widget.ngoId, widget.username);
    setState(() {});
  }
  @override Widget build(BuildContext context) {
    if (summary == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(title: Text('My Account - ${widget.username}')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Card(child: ListTile(title: const Text('Total Share Paid'), trailing: Text('₹${summary!['totalSharePaid']}'))),
          Card(child: ListTile(title: const Text('Total EMI Paid'), trailing: Text('₹${summary!['totalEmiPaid']}'))),
          Card(child: ListTile(title: const Text('Active Loan Balance'), trailing: Text('₹${summary!['activeLoanBalance']}'))),
          Card(child: ListTile(title: const Text('Active Loans'), trailing: Text('${summary!['activeLoanCount']}'))),
          const SizedBox(height: 16),
          const Text('My Payment History', style: TextStyle(fontWeight: FontWeight.bold)),
          Expanded(
            child: StreamBuilder(
              stream: _service.getMemberHistory(widget.ngoId, widget.username),
              builder: (context, snap) {
                if (!snap.hasData) return const CircularProgressIndicator();
                return ListView.builder(
                  itemCount: snap.data!.docs.length,
                  itemBuilder: (_, i) {
                    var d = snap.data!.docs[i];
                    return ListTile(title: Text('${d['monthYear']} - Share ₹${d['shareAmount']}'), subtitle: Text(d['paidAt'].toDate().toString()), trailing: const Icon(Icons.check_circle, color: Colors.green));
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}