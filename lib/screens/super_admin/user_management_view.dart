import 'package:flutter/material.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';

class UserManagementView extends StatefulWidget {
  final FirestoreService service;
  final String adminUsername;

  const UserManagementView({
    super.key,
    required this.service,
    required this.adminUsername,
  });

  @override
  State<UserManagementView> createState() => _UserManagementViewState();
}

class _UserManagementViewState extends State<UserManagementView> {
  String _search = '';

  Future<void> _toggleStatus(Map<String, dynamic> user) async {
    final username = (user['username'] ?? '').toString();
    final ngoId = (user['ngoId'] ?? '').toString();
    final current = (user['status'] ?? 'Active').toString();
    final next = current == 'Active' ? 'Suspended' : 'Active';

    try {
      await widget.service.toggleUserStatus(
        ngoId: ngoId,
        username: username,
        newStatus: next,
        updatedBy: widget.adminUsername,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$username status updated to $next'),
          backgroundColor: AppTheme.approveGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.declineRed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search users by username, role, or Anjuman ID...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: widget.service.streamAllUserIndex(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text('Error: ${snapshot.error}',
                      style: const TextStyle(color: AppTheme.declineRed)),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final users = snapshot.data!.where((u) {
                if (_search.isEmpty) return true;
                return (u['username'] ?? '').toString().toLowerCase().contains(_search) ||
                    (u['role'] ?? '').toString().toLowerCase().contains(_search) ||
                    (u['ngoId'] ?? '').toString().toLowerCase().contains(_search);
              }).toList();

              if (users.isEmpty) {
                return const Center(child: Text('No users found.'));
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: users.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final u = users[i];
                  final role = (u['role'] ?? '').toString();
                  final status = (u['status'] ?? 'Active').toString();
                  final isSuper = role == 'super_admin';
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.primaryBlue.withOpacity(0.12),
                        child: Icon(
                          role == 'ngo_admin'
                              ? Icons.admin_panel_settings
                              : role == 'super_admin'
                                  ? Icons.shield
                                  : Icons.person,
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                      title: Text(
                        (u['username'] ?? '').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Role: $role • Anjuman: ${(u['ngoId'] ?? '').toString().isEmpty ? 'Platform' : u['ngoId']}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StatusBadge(status: status),
                          if (!isSuper) ...[
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: status == 'Active' ? 'Suspend User' : 'Activate User',
                              icon: Icon(
                                status == 'Active' ? Icons.block : Icons.check_circle,
                                color: status == 'Active'
                                    ? AppTheme.declineRed
                                    : AppTheme.approveGreen,
                              ),
                              onPressed: () => _toggleStatus(u),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
