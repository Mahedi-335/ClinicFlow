import '../api/clinicflow_api_client.dart';
import '../models/audit_models.dart';
import '../session/session.dart' show RoleAssignment;
import 'api_repositories.dart';

/// Audit log API (`GET /audit`, reports.controller). The viewer
/// lives in More > Audit log only (one thing, one place).
///
/// Permission shape, mirrored by the UI: `audit.read` only, checked
/// against the query's facility — an organization-wide grant may
/// omit `facilityId` and see everything, while a facility-scoped
/// grant must pass its facility and sees only that facility.
/// Owners, medical directors and auditors hold `audit.read` in the
/// backend role map; clinic administrators do not.
extension AuditRepositories on ApiRepositories {
  Future<AuditPage> auditSearch(AuditQuery query) async {
    final json = asMap(
      await client.getJson(
        ApiPaths.audit,
        query: {
          if (query.actorUserId != null) 'actorUserId': query.actorUserId!,
          if (query.action != null && query.action!.trim().isNotEmpty)
            'action': query.action!.trim(),
          if (query.entityType != null) 'entityType': query.entityType!,
          if (query.facilityId != null) 'facilityId': query.facilityId!,
          if (query.fromUtc != null)
            'from': query.fromUtc!.toUtc().toIso8601String(),
          if (query.toUtc != null) 'to': query.toUtc!.toUtc().toIso8601String(),
          'page': '${query.page}',
          'pageSize': '${query.pageSize}',
        },
      ),
    );
    final items = [
      for (final item in asMapList(json)) auditEntryFromJson(item),
    ];
    return AuditPage(
      items: items,
      total: _int(json['total'], items.length),
      page: _int(json['page'], query.page),
      pageSize: _int(json['pageSize'], query.pageSize),
    );
  }
}

int _int(dynamic value, int fallback) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

String? _text(dynamic value) {
  final text = value?.toString().trim();
  return (text == null || text.isEmpty) ? null : text;
}

/// Same secret-key rule as the backend `stripSecrets`
/// (reports.service.ts). The backend already strips `after`
/// metadata; stripping again here means a token/password can never
/// reach the screen even if a future backend change regresses.
final _secretKey =
    RegExp(r'password|token|secret|hash|otp|pin', caseSensitive: false);

dynamic stripAuditSecrets(dynamic value) {
  if (value is List) return [for (final item in value) stripAuditSecrets(item)];
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        if (!_secretKey.hasMatch('${entry.key}'))
          '${entry.key}': stripAuditSecrets(entry.value),
    };
  }
  return value;
}

AuditEntry auditEntryFromJson(Map<String, dynamic> json) {
  final after = stripAuditSecrets(json['after']);
  return AuditEntry(
    id: '${json['id'] ?? ''}',
    facilityId: _text(json['facilityId']),
    actorUserId: _text(json['actorUserId']),
    action: '${json['action'] ?? ''}',
    entityType: '${json['entityType'] ?? ''}',
    entityId: _text(json['entityId']),
    after: after is Map<String, dynamic> && after.isNotEmpty ? after : null,
    createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
  );
}

/* Permission mirror --------------------------------------------------- */

/// Whether the role holds `audit.read` at any scope (More entry
/// gate; the screen resolves the facility scope it may read).
bool canOpenAuditLog(List<RoleAssignment> roles) =>
    roles.any((r) => r.permissions.contains('audit.read'));

/// The facility the audit search must be scoped to, or null when
/// an organization-wide grant allows the whole organization.
/// [allowed] is false when there is no `audit.read` grant at all.
/// A facility-scoped grant prefers the session facility when it is
/// one of the scoped facilities, else the first scoped facility —
/// the backend refuses an unscoped search for scoped grants.
({bool allowed, String? facilityId}) auditAccess(
  List<RoleAssignment> roles, {
  String? sessionFacilityId,
}) {
  final grants = [
    for (final role in roles)
      if (role.permissions.contains('audit.read')) role,
  ];
  if (grants.isEmpty) return (allowed: false, facilityId: null);
  if (grants.any((r) => r.facilityId == null)) {
    return (allowed: true, facilityId: null);
  }
  final scoped = [for (final r in grants) r.facilityId!];
  return (
    allowed: true,
    facilityId:
        scoped.contains(sessionFacilityId) ? sessionFacilityId : scoped.first,
  );
}

/* Demo audit log ------------------------------------------------------ */

/// Demo audit entries: clearly labelled sample data, local only,
/// nothing leaves the device. Search mirrors the backend filters
/// (actor, action substring, facility, date range, newest first,
/// paginated) so the same screen renders both paths. Facility ids
/// match the departments demo seed.
class DemoAuditLog {
  DemoAuditLog._() {
    reset();
  }
  static final instance = DemoAuditLog._();

  List<AuditEntry> _entries = const [];

  /// Test/screenshot isolation: back to the seeded samples, timed
  /// relative to now so Today / Last 7 days filters have results.
  void reset() {
    final now = DateTime.now();
    AuditEntry entry(
      int index,
      Duration ago, {
      required String actorId,
      required String actorName,
      required String action,
      required String entityType,
      String? entityId,
      String? facilityId = 'demo-fac-main',
      Map<String, dynamic>? after,
    }) =>
        AuditEntry(
          id: 'demo-audit-$index',
          facilityId: facilityId,
          actorUserId: actorId,
          actorName: actorName,
          action: action,
          entityType: entityType,
          entityId: entityId,
          after: after,
          createdAt: now.subtract(ago),
        );

    const admin = ('demo-user-admin', 'Demo Administrator');
    const doctor = ('demo-user-doctor', 'Dr. Demo Rahman');
    const reception = ('demo-user-reception', 'Demo Receptionist');
    const billing = ('demo-user-billing', 'Demo Billing Officer');

    _entries = [
      entry(
        1,
        const Duration(minutes: 18),
        actorId: reception.$1,
        actorName: reception.$2,
        action: 'patient.created',
        entityType: 'patient',
        entityId: 'demo-patient-1042',
        after: {'patientNumber': 'P-001042', 'source': 'walk_in'},
      ),
      entry(
        2,
        const Duration(minutes: 42),
        actorId: doctor.$1,
        actorName: doctor.$2,
        action: 'prescription.signed',
        entityType: 'prescription',
        entityId: 'demo-rx-318',
        after: {'items': 3, 'encounterId': 'demo-enc-512'},
      ),
      entry(
        3,
        const Duration(hours: 1, minutes: 5),
        actorId: billing.$1,
        actorName: billing.$2,
        action: 'billing.invoice.issued',
        entityType: 'invoice',
        entityId: 'demo-inv-9021',
        after: {'totalMinor': 80000, 'currency': 'BDT'},
      ),
      entry(
        4,
        const Duration(hours: 2),
        actorId: reception.$1,
        actorName: reception.$2,
        action: 'appointment.created',
        entityType: 'appointment',
        entityId: 'demo-appt-771',
        after: {'serviceDate': 'today', 'source': 'phone'},
      ),
      entry(
        5,
        const Duration(hours: 3),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'auth.login',
        entityType: 'user',
        entityId: admin.$1,
        facilityId: null,
        after: {'method': 'email'},
      ),
      entry(
        6,
        const Duration(hours: 5),
        actorId: doctor.$1,
        actorName: doctor.$2,
        action: 'diagnostic_order.created',
        entityType: 'diagnostic_order',
        entityId: 'demo-order-220',
        after: {
          'tests': ['CBC', 'FBS'],
        },
      ),
      entry(
        7,
        const Duration(hours: 7),
        actorId: billing.$1,
        actorName: billing.$2,
        action: 'billing.payment.recorded',
        entityType: 'payment',
        entityId: 'demo-pay-5510',
        after: {'amountMinor': 80000, 'method': 'cash'},
      ),
      entry(
        8,
        const Duration(days: 1, hours: 2),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'user.invited',
        entityType: 'membership',
        entityId: 'demo-member-9',
        facilityId: null,
        after: {'role': 'nurse', 'facilityId': 'demo-fac-main'},
      ),
      entry(
        9,
        const Duration(days: 1, hours: 4),
        actorId: reception.$1,
        actorName: reception.$2,
        action: 'patient.updated',
        entityType: 'patient',
        entityId: 'demo-patient-0987',
        after: {
          'fields': ['phone'],
        },
      ),
      entry(
        10,
        const Duration(days: 1, hours: 6),
        actorId: doctor.$1,
        actorName: doctor.$2,
        action: 'encounter.completed',
        entityType: 'encounter',
        entityId: 'demo-enc-498',
        after: {'diagnoses': 1},
      ),
      entry(
        11,
        const Duration(days: 2, hours: 1),
        actorId: billing.$1,
        actorName: billing.$2,
        action: 'billing.invoice.adjusted',
        entityType: 'invoice',
        entityId: 'demo-inv-8990',
        facilityId: 'demo-fac-north',
        after: {'adjustmentMinor': -10000, 'reason': 'discount'},
      ),
      entry(
        12,
        const Duration(days: 2, hours: 3),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'department.created',
        entityType: 'department',
        entityId: 'demo-dept-paeds',
        after: {'name': 'Paediatrics', 'code': 'PAED'},
      ),
      entry(
        13,
        const Duration(days: 2, hours: 8),
        actorId: reception.$1,
        actorName: reception.$2,
        action: 'appointment.rescheduled',
        entityType: 'appointment',
        entityId: 'demo-appt-702',
        after: {'from': 'morning', 'to': 'evening'},
      ),
      entry(
        14,
        const Duration(days: 3, hours: 2),
        actorId: doctor.$1,
        actorName: doctor.$2,
        action: 'clinical_note.signed',
        entityType: 'clinical_note',
        entityId: 'demo-note-640',
        after: {'encounterId': 'demo-enc-470'},
      ),
      entry(
        15,
        const Duration(days: 3, hours: 5),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'auth.login_failed',
        entityType: 'user',
        entityId: admin.$1,
        facilityId: null,
        after: {'reason': 'invalid_credentials'},
      ),
      entry(
        16,
        const Duration(days: 4, hours: 1),
        actorId: billing.$1,
        actorName: billing.$2,
        action: 'billing.refund.requested',
        entityType: 'refund',
        entityId: 'demo-refund-31',
        after: {'amountMinor': 25000},
      ),
      entry(
        17,
        const Duration(days: 4, hours: 6),
        actorId: reception.$1,
        actorName: reception.$2,
        action: 'queue.checked_in',
        entityType: 'queue_entry',
        entityId: 'demo-queue-88',
        after: {'queueNumber': 'A-12'},
      ),
      entry(
        18,
        const Duration(days: 5, hours: 2),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'user.roles_changed',
        entityType: 'membership',
        entityId: 'demo-member-4',
        facilityId: null,
        after: {
          'roles': [
            {'role': 'doctor', 'facilityId': 'demo-fac-main'},
          ],
        },
      ),
      entry(
        19,
        const Duration(days: 5, hours: 12),
        actorId: doctor.$1,
        actorName: doctor.$2,
        action: 'patient.clinical_profile_read',
        entityType: 'patient',
        entityId: 'demo-patient-0815',
      ),
      entry(
        20,
        const Duration(days: 8, hours: 2),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'reports.export.requested',
        entityType: 'report_export_job',
        entityId: 'demo-export-7',
        facilityId: null,
        after: {'reportType': 'revenue', 'format': 'csv'},
      ),
      entry(
        21,
        const Duration(days: 9, hours: 4),
        actorId: billing.$1,
        actorName: billing.$2,
        action: 'billing.service_catalog.updated',
        entityType: 'service_catalog_item',
        entityId: 'demo-svc-consult',
        facilityId: null,
        after: {'code': 'CONS-GEN', 'priceMinor': 80000},
      ),
      entry(
        22,
        const Duration(days: 11, hours: 1),
        actorId: reception.$1,
        actorName: reception.$2,
        action: 'patient.document_uploaded',
        entityType: 'patient_document',
        entityId: 'demo-doc-119',
        after: {'kind': 'lab_report'},
      ),
      entry(
        23,
        const Duration(days: 13, hours: 5),
        actorId: doctor.$1,
        actorName: doctor.$2,
        action: 'diagnostic_result.authorized',
        entityType: 'diagnostic_order',
        entityId: 'demo-order-190',
        facilityId: 'demo-fac-north',
        after: {'items': 2},
      ),
      entry(
        24,
        const Duration(days: 16, hours: 2),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'facility.updated',
        entityType: 'facility',
        entityId: 'demo-fac-main',
        after: {
          'fields': ['phone'],
        },
      ),
      entry(
        25,
        const Duration(days: 21, hours: 3),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'data_export.requested',
        entityType: 'data_export_request',
        entityId: 'demo-data-export-2',
        facilityId: null,
        after: {'scope': 'patient'},
      ),
      entry(
        26,
        const Duration(days: 34, hours: 2),
        actorId: admin.$1,
        actorName: admin.$2,
        action: 'organization.registered',
        entityType: 'organization',
        entityId: 'demo-org',
        facilityId: null,
        after: {'timezone': 'Asia/Dhaka'},
      ),
    ];
  }

  /// Demo actors for the actor filter, in first-seen order.
  List<({String id, String name})> get actors {
    final seen = <String, String>{};
    for (final entry in _entries) {
      final id = entry.actorUserId;
      if (id != null) seen.putIfAbsent(id, () => entry.actorName ?? id);
    }
    return [for (final e in seen.entries) (id: e.key, name: e.value)];
  }

  /// Mirrors the backend search: actor exact, action substring
  /// (case-insensitive), entity/facility exact, `from` inclusive,
  /// `to` exclusive, newest first, then the requested page.
  AuditPage search(AuditQuery query) {
    final action = query.action?.trim().toLowerCase();
    final all = _entries.where((entry) {
      final created = entry.createdAt;
      return (query.actorUserId == null ||
              entry.actorUserId == query.actorUserId) &&
          (action == null ||
              action.isEmpty ||
              entry.action.toLowerCase().contains(action)) &&
          (query.entityType == null || entry.entityType == query.entityType) &&
          (query.facilityId == null || entry.facilityId == query.facilityId) &&
          (query.fromUtc == null ||
              (created != null && !created.isBefore(query.fromUtc!))) &&
          (query.toUtc == null ||
              (created != null && created.isBefore(query.toUtc!)));
    }).toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    final start = (query.page - 1) * query.pageSize;
    return AuditPage(
      items: start >= all.length
          ? const []
          : all.sublist(
              start,
              start + query.pageSize > all.length
                  ? all.length
                  : start + query.pageSize,
            ),
      total: all.length,
      page: query.page,
      pageSize: query.pageSize,
    );
  }
}
