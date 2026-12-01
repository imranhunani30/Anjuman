import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class CreateNGOScreen extends StatefulWidget {
  const CreateNGOScreen({super.key});
  @override State<CreateNGOScreen> createState() => _CreateNGOScreenState();
}

class _CreateNGOScreenState extends State<CreateNGOScreen> {
  final _service = FirestoreService();
  final ngoNameCtrl = TextEditingController();
  final shortCodeCtrl = TextEditingController();
  final adminNameCtrl = TextEditingController();
  final adminPassCtrl = TextEditingController();
  double shareAmount = 1000;
  String shortCodeMsg = '';
  bool shortCodeAvailable = false;

  void checkShortCode(String val) async {
    if (val.length < 3) { setState(() { shortCodeMsg = ''; }); return; }
    bool avail = await _service.isShortCodeAvailable(val);
    setState(() {
      shortCodeAvailable = avail;
      shortCodeMsg = avail ? 'Available' : 'Short name already utilized. Please try another.';
    });
  }

  void create() async {
    try {
      await _service.createNGO(
        ngoName: ngoNameCtrl.text,
        shortCode: shortCodeCtrl.text,
        shareAmount: shareAmount,
        adminName: adminNameCtrl.text,
        adminPassword: adminPassCtrl.text,
      );
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('NGO Created! Admin: ${shortCodeCtrl.text.toLowerCase()}admin')));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add New NGO - Super Admin')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          TextField(controller: ngoNameCtrl, decoration: const InputDecoration(labelText: 'NGO Full Name')),
          TextField(controller: shortCodeCtrl, onChanged: checkShortCode, decoration: const InputDecoration(labelText: 'Short Code e.g. xyz')),
          Text(shortCodeMsg, style: TextStyle(color: shortCodeAvailable ? Colors.green : Colors.red)),
          TextField(controller: adminNameCtrl, decoration: const InputDecoration(labelText: 'NGO Admin Name')),
          TextField(controller: adminPassCtrl, decoration: const InputDecoration(labelText: 'Set Admin Password to Share')),
          const SizedBox(height: 10),
          Text('Share Amount: $shareAmount'),
          Slider(value: shareAmount, min: 100, max: 10000, divisions: 99, onChanged: (v) => setState(() => shareAmount = v)),
          ElevatedButton(onPressed: shortCodeAvailable ? create : null, child: const Text('Create NGO')),
        ]),
      ),
    );
  }
}