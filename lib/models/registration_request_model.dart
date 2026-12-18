import 'package:cloud_firestore/cloud_firestore.dart';
import 'anjuman_model.dart';

class RegistrationRequestModel {
  final String id;
  final String anjumanName;
  final int totalMembers;
  final String contactNumber;
  final String operatingDuration;
  final String requestedLicenseDuration;
  final String anjumanEmail;
  final String applicantName;
  final String gender;
  final String dob;
  final String city;
  final String state;
  final String address;
  final String alternateMobile;
  final String status; // 'Pending' | 'Approved' | 'Declined'
  final String declineReason;
  final String generatedNgoId;
  final String generatedAdminUsername;
  final DateTime submittedAt;
  final DateTime? reviewedAt;

  const RegistrationRequestModel({
    required this.id,
    required this.anjumanName,
    required this.totalMembers,
    required this.contactNumber,
    required this.operatingDuration,
    this.requestedLicenseDuration = '1 Month',
    required this.anjumanEmail,
    required this.applicantName,
    required this.gender,
    required this.dob,
    required this.city,
    required this.state,
    required this.address,
    required this.alternateMobile,
    required this.status,
    required this.declineReason,
    required this.generatedNgoId,
    required this.generatedAdminUsername,
    required this.submittedAt,
    this.reviewedAt,
  });

  factory RegistrationRequestModel.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    return RegistrationRequestModel(
      id: doc.id,
      anjumanName: (d['anjumanName'] ?? '').toString(),
      totalMembers: (d['totalMembers'] as num?)?.toInt() ?? 0,
      contactNumber: (d['contactNumber'] ?? '').toString(),
      operatingDuration: (d['operatingDuration'] ?? '').toString(),
      requestedLicenseDuration:
          (d['requestedLicenseDuration'] ?? '1 Month').toString(),
      anjumanEmail: (d['anjumanEmail'] ?? '').toString(),
      applicantName: (d['applicantName'] ?? '').toString(),
      gender: (d['gender'] ?? '').toString(),
      dob: (d['dob'] ?? '').toString(),
      city: (d['city'] ?? '').toString(),
      state: (d['state'] ?? '').toString(),
      address: (d['address'] ?? '').toString(),
      alternateMobile: (d['alternateMobile'] ?? '').toString(),
      status: (d['status'] ?? 'Pending').toString(),
      declineReason: (d['declineReason'] ?? '').toString(),
      generatedNgoId: (d['generatedNgoId'] ?? '').toString(),
      generatedAdminUsername: (d['generatedAdminUsername'] ?? '').toString(),
      submittedAt: parseFirestoreDate(d['submittedAt']),
      reviewedAt: d['reviewedAt'] != null ? parseFirestoreDate(d['reviewedAt']) : null,
    );
  }
}
