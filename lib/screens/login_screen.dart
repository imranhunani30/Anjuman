import 'package:flutter/material.dart';
import '../services/firestore_service.dart';
import 'member_dashboard.dart';
import 'create_ngo_screen.dart';
import 'add_member_screen.dart';
import 'collection_screen.dart';
import 'loan_screen.dart';
import 'reports_screen.dart';
import 'profile_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _service = FirestoreService();
  String? selectedNgo;
  final usernameCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();

  void doLogin() async {
    if (selectedNgo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select your NGO first')),
      );
      return;
    }
    try {
      var user = await _service.login(
        selectedNgoId: selectedNgo!,
        username: usernameCtrl.text,
        password: passwordCtrl.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Welcome ${user['name']} - ${user['role']}')),
      );

      if (user['role'] == 'ngo_admin') {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => AdminHomeScreen(
              ngoId: selectedNgo!,
              username: user['username'],
              name: user['name'],
            ),
          ),
        );
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => MemberDashboard(
              ngoId: selectedNgo!,
              username: user['username'],
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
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
          TextButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CreateNGOScreen()),
              );
            },
            child: const Text('Super Admin Login'),
          ),
        ]),
      ),
    );
  }
}

class AdminHomeScreen extends StatelessWidget {
  final String ngoId;
  final String username;
  final String name;

  const AdminHomeScreen({
    super.key,
    required this.ngoId,
    required this.username,
    required this.name,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Admin - $name'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.person_add),
            title: const Text('Add Member'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AddMemberScreen(ngoId: ngoId))),
          ),
          ListTile(
            leading: const Icon(Icons.payments),
            title: const Text('Record Collection'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen(ngoId: ngoId))),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance),
            title: const Text('Manage Loans'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LoanScreen(ngoId: ngoId, username: username, isAdmin: true))),
          ),
          ListTile(
            leading: const Icon(Icons.bar_chart),
            title: const Text('Monthly Reports & Defaulters'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReportsScreen(ngoId: ngoId))),
          ),
          ListTile(
            leading: const Icon(Icons.person),
            title: const Text('My Profile & Password'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileScreen(ngoId: ngoId, username: username, isAdmin: true))),
          ),
        ],
      ),
    );
  }
}