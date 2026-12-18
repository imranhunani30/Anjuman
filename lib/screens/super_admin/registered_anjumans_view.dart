import 'package:flutter/material.dart';
import '../../models/anjuman_model.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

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

  void _showAnjumanDetails(AnjumanModel a) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(a.ngoName),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _row('Anjuman ID / Code', a.id),
              _row('Abbreviation', a.abbreviation),
              _row('Assigned Admin', a.adminUsername),
              _row('Admin Name', a.adminName.isEmpty ? '-' : a.adminName),
              _row('Contact Number', a.contactNumber.isEmpty ? '-' : a.contactNumber),
              _row('Email ID', a.email.isEmpty ? '-' : a.email),
              _row('Operating Duration', a.operatingDuration.isEmpty ? '-' : a.operatingDuration),
              _row('Declared Members', '${a.declaredMemberCount}'),
              _row('Registered Members', '${a.nextMemberNumber - 1}'),
              _row('Default Share Amount', AppFormatters.currency(a.shareAmount)),
              _row('Available Balance', AppFormatters.currency(a.availableBalance)),
              _row('Remaining Loan Total', AppFormatters.currency(a.totalRemainingLoan)),
              _row('Registration Date', AppFormatters.dateShort(a.createdAt)),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Status: ', style: TextStyle(fontWeight: FontWeight.w600)),
                  StatusBadge(status: a.status),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleStatus(AnjumanModel a) async {
    final nextStatus =
        (a.status == 'Active' || a.status == 'Approved') ? 'Suspended' : 'Active';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${nextStatus == 'Active' ? 'Activate' : 'Suspend'} Anjuman?'),
        content: Text(
          'Are you sure you want to change ${a.ngoName} status to $nextStatus?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  nextStatus == 'Active' ? AppTheme.approveGreen : AppTheme.declineRed,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(nextStatus == 'Active' ? 'Activate' : 'Suspend'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await widget.service.toggleAnjumanStatus(
        ngoId: a.id,
        newStatus: nextStatus,
        updatedBy: widget.reviewer,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${a.ngoName} marked as $nextStatus'),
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

  Widget _row(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 145,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          Expanded(child: Text(val, style: const TextStyle(fontSize: 13))),
        ],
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
                  final isActive = a.status == 'Active' || a.status == 'Approved';
                  return Card(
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
                              StatusBadge(status: a.status),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text('Assigned Admin: ${a.adminUsername}'),
                          Text(
                            'Registered: ${AppFormatters.dateShort(a.createdAt)} • '
                            'Contact: ${a.contactNumber.isEmpty ? 'N/A' : a.contactNumber}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _showAnjumanDetails(a),
                                icon: const Icon(Icons.visibility_outlined, size: 18),
                                label: const Text('View Complete Details'),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isActive
                                      ? AppTheme.declineRed
                                      : AppTheme.approveGreen,
                                ),
                                onPressed: () => _toggleStatus(a),
                                icon: Icon(
                                  isActive ? Icons.block : Icons.check_circle_outline,
                                  size: 18,
                                ),
                                label: Text(isActive ? 'Suspend' : 'Activate'),
                              ),
                            ],
                          ),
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
