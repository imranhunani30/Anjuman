import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../models/registration_request_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import '../login_screen.dart';
import 'anjuman_subscription_detail_screen.dart';
import 'registered_anjumans_view.dart';
import 'registration_requests_view.dart';
import 'user_management_view.dart';

class SuperAdminDashboard extends StatefulWidget {
  final AuthSession session;
  const SuperAdminDashboard({super.key, required this.session});

  @override
  State<SuperAdminDashboard> createState() => _SuperAdminDashboardState();
}

class _SuperAdminDashboardState extends State<SuperAdminDashboard> {
  final _service = FirestoreService();
  final _authService = AuthService();
  int _selectedIndex = 0; // 0: Dashboard, 1: Registered Anjumans, 2: Registration Requests, 3: User Management

  static const _menuItems = [
    (label: 'Dashboard', icon: Icons.dashboard_outlined),
    (label: 'Registered Anjumans', icon: Icons.account_balance_outlined),
    (label: 'Registration Requests', icon: Icons.pending_actions_outlined),
    (label: 'User Management', icon: Icons.manage_accounts_outlined),
  ];

  Future<void> _logout() async {
    await _authService.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = AppTheme.isDesktop(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_menuItems[_selectedIndex].label),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Menu',
            onSelected: (value) {
              if (value == 'logout') {
                _logout();
              } else {
                setState(() => _selectedIndex = int.parse(value));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: '0', child: Text('Dashboard')),
              PopupMenuItem(value: '1', child: Text('Registered Anjumans')),
              PopupMenuItem(value: '2', child: Text('Registration Requests')),
              PopupMenuItem(value: '3', child: Text('User Management')),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'logout',
                child: Text('Logout', style: TextStyle(color: AppTheme.declineRed)),
              ),
            ],
          ),
        ],
      ),
      drawer: isDesktop ? null : _buildDrawer(),
      body: Row(
        children: [
          if (isDesktop) _buildRail(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildDrawer() {
    return Drawer(
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(color: AppTheme.primaryTeal),
            currentAccountPicture: const CircleAvatar(
              backgroundColor: Colors.white,
              child: Icon(Icons.admin_panel_settings, color: AppTheme.primaryTeal, size: 32),
            ),
            accountName: const Text('Dashboard'),
            accountEmail: Text(widget.session.username),
          ),
          for (var i = 0; i < _menuItems.length; i++)
            ListTile(
              leading: Icon(_menuItems[i].icon),
              title: Text(_menuItems[i].label),
              selected: _selectedIndex == i,
              selectedColor: AppTheme.primaryTeal,
              onTap: () {
                setState(() => _selectedIndex = i);
                Navigator.pop(context);
              },
            ),
          const Spacer(),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: AppTheme.declineRed),
            title: const Text('Logout', style: TextStyle(color: AppTheme.declineRed)),
            onTap: _logout,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildRail() {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      extended: true,
      backgroundColor: Colors.white,
      selectedIconTheme: const IconThemeData(color: AppTheme.primaryTeal),
      selectedLabelTextStyle: const TextStyle(
        color: AppTheme.primaryTeal,
        fontWeight: FontWeight.w600,
      ),
      onDestinationSelected: (i) => setState(() => _selectedIndex = i),
      destinations: _menuItems
          .map((m) => NavigationRailDestination(
                icon: Icon(m.icon),
                label: Text(m.label),
              ))
          .toList(),
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16, left: 8),
            child: TextButton.icon(
              onPressed: _logout,
              icon: const Icon(Icons.logout, color: AppTheme.declineRed),
              label: const Text('Logout', style: TextStyle(color: AppTheme.declineRed)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_selectedIndex) {
      case 1:
        return RegisteredAnjumansView(service: _service, reviewer: widget.session.username);
      case 2:
        return RegistrationRequestsView(service: _service, reviewer: widget.session.username);
      case 3:
        return UserManagementView(service: _service, adminUsername: widget.session.username);
      default:
        return _buildOverview();
    }
  }

  Widget _buildOverview() {
    return StreamBuilder<List<AnjumanModel>>(
      stream: _service.streamAllAnjumans(),
      builder: (context, anjumanSnap) {
        return StreamBuilder<List<RegistrationRequestModel>>(
          stream: _service.streamRegistrationRequests(),
          builder: (context, reqSnap) {
            if (anjumanSnap.hasError || reqSnap.hasError) {
              return Center(
                child: Text(
                  'Error loading dashboard: ${anjumanSnap.error ?? reqSnap.error}',
                  style: const TextStyle(color: AppTheme.declineRed),
                ),
              );
            }
            if (!anjumanSnap.hasData || !reqSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final anjumans = anjumanSnap.data!;
            final pendingRequests =
                reqSnap.data!.where((r) => r.status == 'Pending').toList();

            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Registration Requests',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _selectedIndex = 2),
                        child: const Text('View All'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (pendingRequests.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Center(
                          child: Text('No pending Anjuman registration requests.'),
                        ),
                      ),
                    )
                  else
                    ...pendingRequests.take(5).map(
                          (r) => Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFFFF3E0),
                                child: Icon(Icons.hourglass_top, color: AppTheme.pendingAmber),
                              ),
                              title: Text(
                                r.anjumanName,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                'Applicant: ${r.applicantName} • ${r.contactNumber} • ${r.city}',
                              ),
                              trailing: ElevatedButton(
                                onPressed: () => setState(() => _selectedIndex = 2),
                                child: const Text('Review'),
                              ),
                            ),
                          ),
                        ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Registered Anjumans',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _selectedIndex = 1),
                        child: const Text('Manage All'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (anjumans.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Center(child: Text('No Anjumans registered yet.')),
                      ),
                    )
                  else
                    ...anjumans.map(
                          (a) {
                            final displayStatus = a.effectiveDisplayStatus();
                            final remDays = a.remainingSubscriptionDays();
                            final remLabel = a.subscriptionExpiryDate == null
                                ? 'Active'
                                : (remDays <= 0 ? 'Expired' : '$remDays Days');
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AnjumanSubscriptionDetailScreen(
                                      ngoId: a.id,
                                      superAdminUsername: widget.session.username,
                                    ),
                                  ),
                                ),
                                leading: CircleAvatar(
                                  backgroundColor:
                                      AppTheme.statusColor(displayStatus).withOpacity(0.14),
                                  child: Text(
                                    a.abbreviation.length > 3
                                        ? a.abbreviation.substring(0, 3)
                                        : a.abbreviation,
                                    style: TextStyle(
                                      color: AppTheme.statusColor(displayStatus),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  a.ngoName,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  '${a.licenseDuration} • Remaining: $remLabel • '
                                  'Admin: ${a.adminUsername}',
                                ),
                                trailing: StatusBadge(status: displayStatus),
                              ),
                            );
                          },
                        ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
