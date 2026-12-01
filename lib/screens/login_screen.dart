import 'package:flutter/material.dart';
import '../services/firestore_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _service = FirestoreService();
  String? selectedNgo;
  final usernameCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();

  void doLogin() async {
    try {
      var user = await _service.login(
        selectedNgoId: selectedNgo!,
        username: usernameCtrl.text,
        password: passwordCtrl.text,
      );
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Welcome ${user['name']} - ${user['role']}')));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('NGO App Login')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          StreamBuilder(
            stream: _service.getNGOs(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const CircularProgressIndicator();
              var ngos = snapshot.data!.docs;
              return DropdownButtonFormField<String>(
                value: selectedNgo,
                hint: const Text('Select Your NGO'),
                items: ngos.map((d) => DropdownMenuItem(value: d.id, child: Text(d['ngoName']))).toList(),
                onChanged: (v) => setState(() => selectedNgo = v),
              );
            },
          ),
          const SizedBox(height: 16),
          TextField(controller: usernameCtrl, decoration: const InputDecoration(labelText: 'Username e.g. xyz001 / xyzadmin')),
          TextField(controller: passwordCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
          const SizedBox(height: 20),
          ElevatedButton(onPressed: doLogin, child: const Text('Login')),
          const SizedBox(height: 12),
          const Text('Forgot Password? Contact your NGO Admin.\nNGO Admin? Contact App Owner.', textAlign: TextAlign.center),
          TextButton(onPressed: () {}, child: const Text('Super Admin Login')),
        ]),
      ),
    );
  }
}