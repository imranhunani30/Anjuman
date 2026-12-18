import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';
import 'anjuman_subscription_detail_screen.dart';

class RegisteredAnjumansView extends StatefulWidget {
  final FirestoreService service;
  final String reviewer;

  const RegisteredAnjumansView({
    super.key,
    required this.service,
    required this.reviewer,
  });

  @override
  State<RegisteredAnjumansView> createState() => _RegisteredAnjumansViewState();
}

class _RegisteredAnjumansViewState extends State<RegisteredAnjumansView> {
  String _search = '';

  void _openDetails(AnjumanModel a) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AnjumanSubscriptionDetailScreen(
          ngoId: a.id,
          superAdminUsername: widget.reviewer,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search by Anjuman name, admin username, or contact...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<AnjumanModel>>(
            stream: widget.service.streamAllAnjumans(),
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
              final items = snapshot.data!.where((a) {
                if (_search.isEmpty) return true;
                return a.ngoName.toLowerCase().contains(_search) ||
                    a.adminUsername.toLowerCase().contains(_search) ||
                    a.adminName.toLowerCase().contains(_search) ||
                    a.contactNumber.toLowerCase().contains(_search);
              }).toList();

              if (items.isEmpty) {
                return const Center(child: Text('No registered Anjumans found.'));
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final a = items[i];
                  final displayStatus = a.effectiveDisplayStatus();
                  final statusColor = AppTheme.statusColor(displayStatus);
                  final remDays = a.remainingSubscriptionDays();
                  final remText = a.subscriptionExpiryDate == null
                      ? 'Unlimited'
                      : (remDays <= 0 ? 'Expired' : '$remDays Days');

                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _openDetails(a),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    a.ngoName,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                StatusBadge(status: displayStatus),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Admin: ${a.adminName.isEmpty ? a.adminUsername : '${a.adminName} (${a.adminUsername})'}',
                            ),
                            Text(
                              'Registered: ${AppFormatters.dateShort(a.createdAt)} • '
                              'Account: ${a.isAccountEnabled ? 'Enabled' : 'Disabled'}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            const Divider(height: 18),
                            Wrap(
                              spacing: 16,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _chip('License', a.licenseDuration),
                                _chip(
                                  'Expiry Date',
                                  a.subscriptionExpiryDate != null
                                      ? AppFormatters.dateShort(a.subscriptionExpiryDate!)
                                      : 'N/A',
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Remaining Days',
                                      style: TextStyle(
                                          fontSize: 11.5, color: AppTheme.textSecondary),
                                    ),
                                    Text(
                                      remText,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: statusColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (a.isExpiringSoon()) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: AppTheme.pendingAmber.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Expiring soon: $remDays day(s) remaining.',
                                  style: const TextStyle(
                                    color: AppTheme.pendingAmber,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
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

  Widget _chip(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
      ],
    );
  }
}
