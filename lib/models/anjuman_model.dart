import 'package:cloud_firestore/cloud_firestore.dart';

DateTime parseFirestoreDate(dynamic value, {DateTime? fallback}) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  return fallback ?? DateTime.now();
}

DateTime? parseOptionalFirestoreDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

class SubscriptionHelper {
  /// Adds [amount] of [unit] ('days' | 'months' | 'years') to [base],
  /// clamping end-of-month dates cleanly (e.g. Jan 31 + 1 month -> Feb 28/29).
  static DateTime addDuration(DateTime base, int amount, String unit) {
    if (amount <= 0) return base;
    switch (unit) {
      case 'days':
        return base.add(Duration(days: amount));
      case 'years':
        return _addMonths(base, amount * 12);
      case 'months':
      default:
        return _addMonths(base, amount);
    }
  }

  static DateTime _addMonths(DateTime base, int monthsToAdd) {
    final totalMonths = (base.year * 12 + (base.month - 1)) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final targetDay = base.day > lastDayOfTargetMonth ? lastDayOfTargetMonth : base.day;
    return DateTime(
      targetYear,
      targetMonth,
      targetDay,
      base.hour,
      base.minute,
      base.second,
    );
  }

  static String formatDurationLabel(int amount, String unit) {
    final singular = unit.endsWith('s') ? unit.substring(0, unit.length - 1) : unit;
    final labelUnit = amount == 1
        ? '${singular[0].toUpperCase()}${singular.substring(1)}'
        : '${unit[0].toUpperCase()}${unit.substring(1)}';
    return '$amount $labelUnit';
  }

  /// Calculates remaining days dynamically from [now] to [expiryDate].
  /// Returns 0 if expired.
  static int remainingDays(DateTime? expiryDate, {DateTime? now}) {
    if (expiryDate == null) return 9999;
    final current = now ?? DateTime.now();
    if (!expiryDate.isAfter(current)) return 0;
    final todayStart = DateTime(current.year, current.month, current.day);
    final expiryStart = DateTime(expiryDate.year, expiryDate.month, expiryDate.day);
    final diff = expiryStart.difference(todayStart).inDays;
    return diff <= 0 ? 1 : diff;
  }

  /// Computes the new expiry date when renewing:
  /// - If expired: now + duration
  /// - If active: existingExpiry + duration (preserves remaining active period)
  static DateTime calculateRenewalExpiry({
    required DateTime? existingExpiry,
    required int amount,
    required String unit,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final base = (existingExpiry != null && existingExpiry.isAfter(current))
        ? existingExpiry
        : current;
    return addDuration(base, amount, unit);
  }
}

class SubscriptionRenewalModel {
  final String id;
  final DateTime? previousExpiryDate;
  final DateTime renewalDate;
  final String durationAdded;
  final DateTime newExpiryDate;
  final String renewedBy;
  final String actionType; // 'Initial License' | 'Renewal'

  const SubscriptionRenewalModel({
    required this.id,
    this.previousExpiryDate,
    required this.renewalDate,
    required this.durationAdded,
    required this.newExpiryDate,
    required this.renewedBy,
    required this.actionType,
  });

  factory SubscriptionRenewalModel.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    return SubscriptionRenewalModel(
      id: doc.id,
      previousExpiryDate: parseOptionalFirestoreDate(d['previousExpiryDate']),
      renewalDate: parseFirestoreDate(d['renewalDate']),
      durationAdded: (d['durationAdded'] ?? '').toString(),
      newExpiryDate: parseFirestoreDate(d['newExpiryDate']),
      renewedBy: (d['renewedBy'] ?? '').toString(),
      actionType: (d['actionType'] ?? 'Renewal').toString(),
    );
  }
}

class AnjumanModel {
  final String id;
  final String ngoName;
  final String shortCode;
  final String abbreviation;
  final String adminUsername;
  final String adminName;
  final String contactNumber;
  final String email;
  final String operatingDuration;
  final String city;
  final String state;
  final String address;
  final int declaredMemberCount;
  final double shareAmount;
  final double availableBalance;
  final double totalRemainingLoan;
  final int nextMemberNumber;
  final String status; // 'Active' | 'Approved' | 'Suspended'
  final bool isEnabled;
  final DateTime createdAt;

  // Subscription & License fields
  final DateTime? subscriptionStartDate;
  final DateTime? subscriptionExpiryDate;
  final String licenseDuration;
  final String subscriptionStatus; // 'Active' | 'Expired'
  final DateTime? lastRenewalDate;

  const AnjumanModel({
    required this.id,
    required this.ngoName,
    required this.shortCode,
    required this.abbreviation,
    required this.adminUsername,
    required this.adminName,
    required this.contactNumber,
    required this.email,
    required this.operatingDuration,
    this.city = '',
    this.state = '',
    this.address = '',
    required this.declaredMemberCount,
    required this.shareAmount,
    required this.availableBalance,
    required this.totalRemainingLoan,
    required this.nextMemberNumber,
    required this.status,
    this.isEnabled = true,
    required this.createdAt,
    this.subscriptionStartDate,
    this.subscriptionExpiryDate,
    this.licenseDuration = '1 Month',
    this.subscriptionStatus = 'Active',
    this.lastRenewalDate,
  });

  bool get isAccountEnabled =>
      isEnabled && status != 'Suspended' && status != 'Disabled';

  int remainingSubscriptionDays({DateTime? now}) =>
      SubscriptionHelper.remainingDays(subscriptionExpiryDate, now: now);

  bool isExpired({DateTime? now}) {
    if (subscriptionExpiryDate == null) return false;
    return !subscriptionExpiryDate!.isAfter(now ?? DateTime.now());
  }

  bool isExpiringSoon({DateTime? now}) {
    if (!isAccountEnabled || isExpired(now: now)) return false;
    final days = remainingSubscriptionDays(now: now);
    return days > 0 && days <= 15;
  }

  /// Effective status shown in Super Admin list:
  /// Disabled (Grey), Expired (Red), Expiring Soon (Orange), Active (Green)
  String effectiveDisplayStatus({DateTime? now}) {
    if (!isAccountEnabled) return 'Disabled';
    if (isExpired(now: now)) return 'Expired';
    if (isExpiringSoon(now: now)) return 'Expiring Soon';
    return 'Active';
  }

  factory AnjumanModel.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    final shortCode = (d['shortCode'] ?? doc.id).toString();
    final status = (d['status'] ?? 'Active').toString();
    final isEnabledFlag = d['isEnabled'] is bool
        ? d['isEnabled'] as bool
        : (status != 'Suspended' && status != 'Disabled');

    return AnjumanModel(
      id: doc.id,
      ngoName: (d['ngoName'] ?? '').toString(),
      shortCode: shortCode,
      abbreviation: (d['abbreviation'] ?? shortCode.toUpperCase()).toString(),
      adminUsername: (d['adminUsername'] ?? '${shortCode}admin').toString(),
      adminName: (d['adminName'] ?? '').toString(),
      contactNumber: (d['contactNumber'] ?? '').toString(),
      email: (d['email'] ?? '').toString(),
      operatingDuration: (d['operatingDuration'] ?? '').toString(),
      city: (d['city'] ?? '').toString(),
      state: (d['state'] ?? '').toString(),
      address: (d['address'] ?? '').toString(),
      declaredMemberCount: (d['declaredMemberCount'] as num?)?.toInt() ?? 0,
      shareAmount: (d['shareAmount'] as num?)?.toDouble() ?? 1000,
      availableBalance: (d['availableBalance'] as num?)?.toDouble() ?? 0,
      totalRemainingLoan: (d['totalRemainingLoan'] as num?)?.toDouble() ?? 0,
      nextMemberNumber: (d['nextMemberNumber'] as num?)?.toInt() ?? 1,
      status: status,
      isEnabled: isEnabledFlag,
      createdAt: parseFirestoreDate(d['createdAt']),
      subscriptionStartDate: parseOptionalFirestoreDate(d['subscriptionStartDate']),
      subscriptionExpiryDate: parseOptionalFirestoreDate(d['subscriptionExpiryDate']),
      licenseDuration: (d['licenseDuration'] ?? '1 Month').toString(),
      subscriptionStatus: (d['subscriptionStatus'] ?? 'Active').toString(),
      lastRenewalDate: parseOptionalFirestoreDate(d['lastRenewalDate']),
    );
  }

  Map<String, dynamic> toMap() => {
        'ngoName': ngoName,
        'shortCode': shortCode,
        'abbreviation': abbreviation,
        'adminUsername': adminUsername,
        'adminName': adminName,
        'contactNumber': contactNumber,
        'email': email,
        'operatingDuration': operatingDuration,
        'city': city,
        'state': state,
        'address': address,
        'declaredMemberCount': declaredMemberCount,
        'shareAmount': shareAmount,
        'availableBalance': availableBalance,
        'totalRemainingLoan': totalRemainingLoan,
        'nextMemberNumber': nextMemberNumber,
        'status': status,
        'isEnabled': isEnabled,
        'createdAt': createdAt,
        'subscriptionStartDate': subscriptionStartDate,
        'subscriptionExpiryDate': subscriptionExpiryDate,
        'licenseDuration': licenseDuration,
        'subscriptionStatus': subscriptionStatus,
        'lastRenewalDate': lastRenewalDate,
      };
}
