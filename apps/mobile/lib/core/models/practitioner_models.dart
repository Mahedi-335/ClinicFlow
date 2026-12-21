/// Practitioner management models mirroring the backend shapes in
/// services/api/src/clinic/store.ts (PractitionerRecord,
/// CredentialRecord, AssignmentRecord, AvailabilityRecord,
/// ExceptionRecord, CapacityRuleRecord) and
/// packages/shared/src/clinic.ts schemas.
///
/// `dayOfWeek` follows the backend: 0 = Sunday … 6 = Saturday
/// (JS `getUTCDay()` in clinic.service.ts). Times are facility-local
/// wall time "HH:MM"; dates are "YYYY-MM-DD".
library;

class Practitioner {
  const Practitioner({
    required this.id,
    required this.fullName,
    this.title,
    this.specialty,
    this.registrationNumber,
    this.phone,
    this.email,
    this.consultationFeeMinor,
    this.consultationFeeCurrency,
    this.status = 'active',
    this.version = 1,
    this.credentials = const [],
    this.assignments = const [],
    this.availability = const [],
    this.exceptions = const [],
    this.capacityRules = const [],
  });

  final String id;
  final String fullName;
  final String? title;
  final String? specialty;
  final String? registrationNumber;
  final String? phone;
  final String? email;
  final int? consultationFeeMinor;
  final String? consultationFeeCurrency;

  /// active | inactive | on_leave
  final String status;
  final int version;

  /// Sub-resources; only present on the detail response
  /// (`GET /practitioners/:id`), empty on list rows.
  final List<PractitionerCredential> credentials;
  final List<PractitionerAssignment> assignments;
  final List<PractitionerAvailability> availability;
  final List<PractitionerException> exceptions;
  final List<PractitionerCapacityRule> capacityRules;

  String get initials {
    final parts = fullName
        .replaceAll(RegExp(r'^(Dr\.?|Prof\.?)\s+', caseSensitive: false), '')
        .trim()
        .split(RegExp(r'\s+'))
      ..removeWhere((e) => e.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Practitioner copyWith({
    String? fullName,
    String? title,
    String? specialty,
    String? registrationNumber,
    String? phone,
    String? email,
    int? consultationFeeMinor,
    String? consultationFeeCurrency,
    String? status,
    int? version,
    List<PractitionerCredential>? credentials,
    List<PractitionerAssignment>? assignments,
    List<PractitionerAvailability>? availability,
    List<PractitionerException>? exceptions,
    List<PractitionerCapacityRule>? capacityRules,
  }) {
    return Practitioner(
      id: id,
      fullName: fullName ?? this.fullName,
      title: title ?? this.title,
      specialty: specialty ?? this.specialty,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      consultationFeeMinor: consultationFeeMinor ?? this.consultationFeeMinor,
      consultationFeeCurrency:
          consultationFeeCurrency ?? this.consultationFeeCurrency,
      status: status ?? this.status,
      version: version ?? this.version,
      credentials: credentials ?? this.credentials,
      assignments: assignments ?? this.assignments,
      availability: availability ?? this.availability,
      exceptions: exceptions ?? this.exceptions,
      capacityRules: capacityRules ?? this.capacityRules,
    );
  }
}

/// One credential on the practitioner detail (medical registration,
/// degree, licence…). Mirrors CredentialRecord /
/// practitionerCredentialInputSchema.
class PractitionerCredential {
  const PractitionerCredential({
    required this.id,
    required this.credentialType,
    required this.credentialNumber,
    this.issuingAuthority,
    this.issuedOn,
    this.expiresOn,
    this.verified = false,
  });

  final String id;

  /// medical_registration | degree | specialist | license | other
  final String credentialType;
  final String credentialNumber;
  final String? issuingAuthority;

  /// "YYYY-MM-DD" or null when not recorded.
  final String? issuedOn;
  final String? expiresOn;
  final bool verified;
}

/// Backend credentialType enum, in display order.
const practitionerCredentialTypes = [
  'medical_registration',
  'degree',
  'specialist',
  'license',
  'other',
];

enum CredentialExpiry { none, valid, expiringSoon, expired }

/// Expiry state for the detail chip. [expiresOn] is "YYYY-MM-DD";
/// expiring within 90 days counts as soon so renewal is not missed.
/// The expiry day itself is still valid.
CredentialExpiry credentialExpiryStatus(String? expiresOn, {DateTime? today}) {
  if (expiresOn == null || expiresOn.trim().isEmpty) {
    return CredentialExpiry.none;
  }
  final expiry = DateTime.tryParse(expiresOn.trim());
  if (expiry == null) return CredentialExpiry.none;
  final now = today ?? DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  final expiryDay = DateTime(expiry.year, expiry.month, expiry.day);
  if (expiryDay.isBefore(day)) return CredentialExpiry.expired;
  if (expiryDay.difference(day).inDays <= 90) {
    return CredentialExpiry.expiringSoon;
  }
  return CredentialExpiry.valid;
}

class PractitionerAssignment {
  const PractitionerAssignment({
    required this.id,
    required this.facilityId,
    this.departmentId,
    this.roomId,
    this.isPrimary = false,
  });

  final String id;
  final String facilityId;
  final String? departmentId;
  final String? roomId;
  final bool isPrimary;
}

class PractitionerAvailability {
  const PractitionerAvailability({
    required this.id,
    required this.facilityId,
    required this.dayOfWeek,
    required this.startsAt,
    required this.endsAt,
    this.slotMinutes = 15,
    this.maxPatients,
    this.effectiveFrom,
    this.effectiveTo,
  });

  final String id;
  final String facilityId;

  /// 0 = Sunday … 6 = Saturday (backend convention).
  final int dayOfWeek;

  /// "HH:MM" facility-local wall time.
  final String startsAt;
  final String endsAt;
  final int slotMinutes;
  final int? maxPatients;
  final String? effectiveFrom;
  final String? effectiveTo;
}

class PractitionerException {
  const PractitionerException({
    required this.id,
    required this.kind,
    required this.startsOn,
    required this.endsOn,
    this.facilityId,
    this.startsAt,
    this.endsAt,
    this.reason,
  });

  final String id;

  /// Null = applies to every facility.
  final String? facilityId;

  /// leave | holiday | exception | extra_session
  final String kind;

  /// "YYYY-MM-DD"
  final String startsOn;
  final String endsOn;

  /// Null times = whole day.
  final String? startsAt;
  final String? endsAt;
  final String? reason;

  bool get isWholeDay => startsAt == null || endsAt == null;
}

class PractitionerCapacityRule {
  const PractitionerCapacityRule({
    required this.id,
    this.facilityId,
    this.maxPerSession,
    this.maxPerDay,
    this.effectiveFrom,
    this.effectiveTo,
  });

  final String id;

  /// Null = applies to every facility.
  final String? facilityId;
  final int? maxPerSession;
  final int? maxPerDay;
  final String? effectiveFrom;
  final String? effectiveTo;
}

/// Department / room option for the assignment editor
/// (`GET /departments`, `GET /rooms`).
class FacilityUnitOption {
  const FacilityUnitOption({
    required this.id,
    required this.facilityId,
    required this.name,
    this.departmentId,
  });

  final String id;
  final String facilityId;
  final String name;

  /// Rooms only: the department the room belongs to, when set.
  final String? departmentId;
}

/// Display order for the weekly editor: Saturday first (Bangladesh
/// work week), Friday last. Values stay backend 0=Sunday.
const practitionerWeekOrder = [6, 0, 1, 2, 3, 4, 5];

/// Translation key for a backend dayOfWeek value.
String practitionerDayKey(int dayOfWeek) => switch (dayOfWeek) {
      0 => 'day_sunday',
      1 => 'day_monday',
      2 => 'day_tuesday',
      3 => 'day_wednesday',
      4 => 'day_thursday',
      5 => 'day_friday',
      _ => 'day_saturday',
    };

/// "10:00" (24h) -> "10:00 AM". Passes through anything unexpected.
String practitionerTimeLabel(String hhmm) {
  final parts = hhmm.split(':');
  if (parts.length < 2) return hhmm;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1].substring(0, 2));
  if (hour == null || minute == null) return hhmm;
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$hour12:${minute.toString().padLeft(2, '0')} '
      '${hour >= 12 ? 'PM' : 'AM'}';
}

/// DateTime -> "YYYY-MM-DD" (backend dateOnly).
String practitionerDateOnly(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
