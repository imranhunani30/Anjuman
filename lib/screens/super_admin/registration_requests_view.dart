import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/registration_request_model.dart';
import '../../services/firestore_service.dart';
import '../../services/sms_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/username_generator.dart';

class RegistrationRequestsView extends StatefulWidget {
  final FirestoreService service;
  final String reviewer;

  const RegistrationRequestsView({
    super.key,
    required this.service,
    required this.reviewer,
  });

  @override
  State<RegistrationRequestsView> createState() =>
      _RegistrationRequestsViewState();
}

class _RegistrationRequestsViewState extends State<RegistrationRequestsView> {
  String _statusFilter = 'Pending';
  bool _processing = false;

  Future<void> _approve(RegistrationRequestModel req) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve Anjuman Registration?'),
        content: Text(
          'Approving "${req.anjumanName}" will create the Anjuman, generate '
          'a unique Admin username (e.g. Admin${UsernameGenerator.buildAbbreviation(req.anjumanName)}0000) '
          'and temporary password, and send credentials to ${req.contactNumber}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.approveGreen),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Approve & Create Admin'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _processing = true);
    try {
      final result = await widget.service.approveRegistrationRequest(
        requestId: req.id,
        reviewedBy: widget.reviewer,
      );
      if (!mounted) return;
      final adminUsername = result['adminUsername'].toString();
      final tempPass = result['temporaryPassword'].toString();
      final smsResult = result['smsResult'] as SmsDispatchResult;

      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppTheme.approveGreen),
              SizedBox(width: 8),
              Expanded(child: Text('Anjuman Approved')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Anjuman: ${result['anjumanName']}'),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.approveGreen.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.approveGreen.withOpacity(0.35)),
                ),
                child: SelectableText(
                  'Admin Username: $adminUsername\nTemporary Password: $tempPass',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                smsResult.sentRemotely
                    ? 'Credentials sent via SMS to ${result['contactNumber']}.'
                    : 'SMS Status (${smsResult.status}): ${smsResult.message}',
                style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('Copy Credentials'),
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(text: 'Username: $adminUsername\nPassword: $tempPass'),
                );
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Credentials copied to clipboard')),
                );
              },
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Approval failed: $e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _decline(RegistrationRequestModel req) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Decline Registration Request?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Decline registration request for "${req.anjumanName}"?'),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.declineRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
    if (confirm != true) {
      reasonCtrl.dispose();
      return;
    }

    setState(() => _processing = true);
    try {
      await widget.service.declineRegistrationRequest(
        requestId: req.id,
        reviewedBy: widget.reviewer,
        reason: reasonCtrl.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registration request declined.'),
          backgroundColor: AppTheme.declineRed,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e'), backgroundColor: AppTheme.declineRed),
      );
    } finally {
      reasonCtrl.dispose();
      if (mounted) setState(() => _processing = false);
    }
  }

  void _showFullDetails(RegistrationRequestModel r) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r.anjumanName),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Anjuman Information',
                  style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryTeal)),
              const SizedBox(height: 6),
              _detail('Anjuman Name', r.anjumanName),
              _detail('Total Members', '${r.totalMembers}'),
              _detail('Operating Duration', r.operatingDuration),
              _detail('Contact Number', r.contactNumber),
              _detail('Email ID', r.anjumanEmail.isEmpty ? '-' : r.anjumanEmail),
              const Divider(height: 20),
              const Text('Applicant Personal Details',
                  style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryTeal)),
              const SizedBox(height: 6),
              _detail('Full Name', r.applicantName),
              _detail('Gender', r.gender),
              _detail('Date of Birth', r.dob),
              _detail('City / State', '${r.city}, ${r.state}'),
              _detail('Address', r.address),
              _detail('Alternate Mobile', r.alternateMobile.isEmpty ? '-' : r.alternateMobile),
              _detail('Submitted On', AppFormatters.dateTimeShort(r.submittedAt)),
              if (r.generatedAdminUsername.isNotEmpty)
                _detail('Assigned Admin', r.generatedAdminUsername),
              if (r.declineReason.isNotEmpty)
                _detail('Decline Reason', r.declineReason),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _detail(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 135,
            child: Text('$label:',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['Pending', 'Approved', 'Declined', 'All'].map((status) {
                final selected = _statusFilter == status;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(status),
                    selected: selected,
                    selectedColor: AppTheme.primaryTeal.withOpacity(0.18),
                    onSelected: (_) => setState(() => _statusFilter = status),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        if (_processing) const LinearProgressIndicator(),
        Expanded(
          child: StreamBuilder<List<RegistrationRequestModel>>(
            stream: widget.service.streamRegistrationRequests(
              status: _statusFilter == 'All' ? null : _statusFilter,
            ),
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
              final requests = snapshot.data!;
              if (requests.isEmpty) {
                return Center(child: Text('No $_statusFilter registration requests.'));
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: requests.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final r = requests[i];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  r.anjumanName,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              StatusBadge(status: r.status),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Applicant: ${r.applicantName} (${r.gender}) • ${r.contactNumber}',
                          ),
                          Text(
                            'Location: ${r.city}, ${r.state} • Members: ${r.totalMembers} • Operating: ${r.operatingDuration}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _showFullDetails(r),
                                icon: const Icon(Icons.info_outline, size: 18),
                                label: const Text('View Complete Details'),
                              ),
                              if (r.status == 'Pending') ...[
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.approveGreen,
                                  ),
                                  onPressed: _processing ? null : () => _approve(r),
                                  icon: const Icon(Icons.check, size: 18),
                                  label: const Text('Approve'),
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.declineRed,
                                  ),
                                  onPressed: _processing ? null : () => _decline(r),
                                  icon: const Icon(Icons.close, size: 18),
                                  label: const Text('Decline'),
                                ),
                              ],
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
