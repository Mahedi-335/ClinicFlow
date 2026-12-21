import '../api/clinicflow_api_client.dart';
import '../models/practitioner_models.dart';
import '../session/session.dart' show Facility;
import 'api_repositories.dart';

/// Practitioner management API (services/api practitioners.controller).
///
/// Permission shape, mirrored by the UI:
/// - Reads (`GET /practitioners`, `GET /practitioners/:id`) need
///   `patients.read` (facility context optional).
/// - Create/update practitioner, credential add/edit/delete,
///   assignment update/delete, availability update/delete,
///   exceptions and capacity rules need
///   an org-wide `facility.manage` grant (the routes carry no
///   facility id, so a facility-scoped grant does not satisfy them).
/// - Assignment add and availability add need `facility.manage`
///   for the target facility (body.facilityId), so a facility-scoped
///   grant works there.
extension PractitionerRepositories on ApiRepositories {
  Future<List<Practitioner>> practitionerList({
    String query = '',
    String? facilityId,
  }) async {
    final json = await client.getJson(
      ApiPaths.practitioners,
      query: {
        if (facilityId != null) 'facilityId': facilityId,
        if (query.trim().isNotEmpty) 'query': query.trim(),
        'page': '1',
        'pageSize': '50',
      },
    );
    return [for (final p in asMapList(json)) practitionerFromJson(p)];
  }

  /// Detail with credentials/assignments/availability/exceptions/
  /// capacityRules embedded.
  Future<Practitioner> practitionerDetail(String id) async =>
      practitionerFromJson(
        asMap(await client.getJson('${ApiPaths.practitioners}/$id')),
      );

  Future<Practitioner> createPractitioner({
    required String fullName,
    String? title,
    String? specialty,
    String? registrationNumber,
    String? phone,
    String? email,
    int? consultationFeeMinor,
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.practitioners,
        body: {
          'fullName': fullName.trim(),
          if (_text(title) != null) 'title': _text(title),
          if (_text(specialty) != null) 'specialty': _text(specialty),
          if (_text(registrationNumber) != null)
            'registrationNumber': _text(registrationNumber),
          if (_text(phone) != null) 'phone': _text(phone),
          if (_text(email) != null) 'email': _text(email),
          if (consultationFeeMinor != null)
            'consultationFeeMinor': consultationFeeMinor,
          if (consultationFeeMinor != null) 'consultationFeeCurrency': 'BDT',
        },
      ),
    );
    return practitionerFromJson(json);
  }

  /// [version] is the optimistic-lock version last read (required by
  /// practitionerUpdateSchema); a stale version returns 409.
  Future<Practitioner> updatePractitioner(
    String id, {
    required int version,
    required String fullName,
    String? title,
    String? specialty,
    String? registrationNumber,
    String? phone,
    String? email,
    int? consultationFeeMinor,
    String? status,
  }) async {
    final json = asMap(
      await client.patchJson(
        '${ApiPaths.practitioners}/$id',
        body: {
          'version': version,
          'fullName': fullName.trim(),
          'title': _text(title),
          'specialty': _text(specialty),
          'registrationNumber': _text(registrationNumber),
          'phone': _text(phone),
          'email': _text(email),
          'consultationFeeMinor': consultationFeeMinor,
          if (consultationFeeMinor != null) 'consultationFeeCurrency': 'BDT',
          if (status != null) 'status': status,
        },
      ),
    );
    return practitionerFromJson(json);
  }

  Future<PractitionerCredential> addPractitionerCredential(
    String practitionerId, {
    required String credentialType,
    required String credentialNumber,
    String? issuingAuthority,
    String? issuedOn,
    String? expiresOn,
    bool verified = false,
  }) async {
    final json = asMap(
      await client.postJson(
        '${ApiPaths.practitioners}/$practitionerId/credentials',
        body: _credentialBody(
          credentialType: credentialType,
          credentialNumber: credentialNumber,
          issuingAuthority: issuingAuthority,
          issuedOn: issuedOn,
          expiresOn: expiresOn,
          verified: verified,
        ),
      ),
    );
    return credentialFromJson(json);
  }

  /// Full-replace edit (PATCH .../credentials/:id); same body shape
  /// as add, so cleared optional fields stay cleared.
  Future<PractitionerCredential> updatePractitionerCredential(
    String practitionerId,
    String credentialId, {
    required String credentialType,
    required String credentialNumber,
    String? issuingAuthority,
    String? issuedOn,
    String? expiresOn,
    bool verified = false,
  }) async {
    final json = asMap(
      await client.patchJson(
        '${ApiPaths.practitioners}/$practitionerId/credentials/$credentialId',
        body: _credentialBody(
          credentialType: credentialType,
          credentialNumber: credentialNumber,
          issuingAuthority: issuingAuthority,
          issuedOn: issuedOn,
          expiresOn: expiresOn,
          verified: verified,
        ),
      ),
    );
    return credentialFromJson(json);
  }

  Future<void> deletePractitionerCredential(
    String practitionerId,
    String credentialId,
  ) async {
    await client.deleteJson(
      '${ApiPaths.practitioners}/$practitionerId/credentials/$credentialId',
    );
  }

  Future<PractitionerAssignment> addPractitionerAssignment(
    String practitionerId, {
    required String facilityId,
    String? departmentId,
    String? roomId,
    bool isPrimary = false,
  }) async {
    final json = asMap(
      await client.postJson(
        '${ApiPaths.practitioners}/$practitionerId/assignments',
        body: {
          'facilityId': facilityId,
          'departmentId': departmentId,
          'roomId': roomId,
          'isPrimary': isPrimary,
        },
      ),
    );
    return assignmentFromJson(json);
  }

  Future<void> deletePractitionerAssignment(
    String practitionerId,
    String assignmentId,
  ) async {
    await client.deleteJson(
      '${ApiPaths.practitioners}/$practitionerId/assignments/$assignmentId',
    );
  }

  Future<PractitionerAvailability> addPractitionerAvailability(
    String practitionerId, {
    required String facilityId,
    required int dayOfWeek,
    required String startsAt,
    required String endsAt,
    int slotMinutes = 15,
    int? maxPatients,
  }) async {
    final json = asMap(
      await client.postJson(
        '${ApiPaths.practitioners}/$practitionerId/availability',
        body: {
          'facilityId': facilityId,
          'dayOfWeek': dayOfWeek,
          'startsAt': startsAt,
          'endsAt': endsAt,
          'slotMinutes': slotMinutes,
          'maxPatients': maxPatients,
        },
      ),
    );
    return availabilityFromJson(json);
  }

  /// The backend PATCH cannot move a session to another facility or
  /// day; only times/slot/capacity/effective dates change.
  Future<PractitionerAvailability> updatePractitionerAvailability(
    String practitionerId,
    String availabilityId, {
    required String startsAt,
    required String endsAt,
    int slotMinutes = 15,
    int? maxPatients,
  }) async {
    final json = asMap(
      await client.patchJson(
        '${ApiPaths.practitioners}/$practitionerId/availability/$availabilityId',
        body: {
          'startsAt': startsAt,
          'endsAt': endsAt,
          'slotMinutes': slotMinutes,
          'maxPatients': maxPatients,
        },
      ),
    );
    return availabilityFromJson(json);
  }

  Future<void> deletePractitionerAvailability(
    String practitionerId,
    String availabilityId,
  ) async {
    await client.deleteJson(
      '${ApiPaths.practitioners}/$practitionerId/availability/$availabilityId',
    );
  }

  Future<PractitionerException> addPractitionerException(
    String practitionerId, {
    String? facilityId,
    required String kind,
    required String startsOn,
    required String endsOn,
    String? startsAt,
    String? endsAt,
    String? reason,
  }) async {
    final json = asMap(
      await client.postJson(
        '${ApiPaths.practitioners}/$practitionerId/exceptions',
        body: {
          'facilityId': facilityId,
          'kind': kind,
          'startsOn': startsOn,
          'endsOn': endsOn,
          'startsAt': startsAt,
          'endsAt': endsAt,
          'reason': _text(reason),
        },
      ),
    );
    return exceptionFromJson(json);
  }

  Future<void> deletePractitionerException(
    String practitionerId,
    String exceptionId,
  ) async {
    await client.deleteJson(
      '${ApiPaths.practitioners}/$practitionerId/exceptions/$exceptionId',
    );
  }

  /// PUT upserts the rule for practitioner + facility (null facility
  /// = all facilities).
  Future<PractitionerCapacityRule> setPractitionerCapacityRule(
    String practitionerId, {
    String? facilityId,
    int? maxPerSession,
    int? maxPerDay,
    String? effectiveFrom,
    String? effectiveTo,
  }) async {
    final json = asMap(
      await client.putJson(
        '${ApiPaths.practitioners}/$practitionerId/capacity-rules',
        body: {
          'facilityId': facilityId,
          'maxPerSession': maxPerSession,
          'maxPerDay': maxPerDay,
          'effectiveFrom': effectiveFrom,
          'effectiveTo': effectiveTo,
        },
      ),
    );
    return capacityRuleFromJson(json);
  }

  /// Departments + rooms for the assignment editor. The existing
  /// repositories return the whole organization; the editor filters
  /// by facility/department locally.
  Future<
      ({
        List<FacilityUnitOption> departments,
        List<FacilityUnitOption> rooms
      })> practitionerFacilityUnits() async {
    final results = await Future.wait([departments(), rooms()]);
    FacilityUnitOption option(Map<String, dynamic> j) => FacilityUnitOption(
          id: '${j['id'] ?? ''}',
          facilityId: '${j['facilityId'] ?? ''}',
          name: '${j['name'] ?? ''}',
          departmentId: j['departmentId']?.toString(),
        );
    return (
      departments: [for (final d in results[0]) option(d)],
      rooms: [for (final r in results[1]) option(r)],
    );
  }
}

Map<String, dynamic> _credentialBody({
  required String credentialType,
  required String credentialNumber,
  String? issuingAuthority,
  String? issuedOn,
  String? expiresOn,
  required bool verified,
}) =>
    {
      'credentialType': credentialType,
      'credentialNumber': credentialNumber.trim(),
      'issuingAuthority': _text(issuingAuthority),
      'issuedOn': issuedOn,
      'expiresOn': expiresOn,
      'verified': verified,
    };

String? _text(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

String? _nullable(Map<String, dynamic> j, String key) {
  final value = j[key]?.toString().trim();
  return (value == null || value.isEmpty) ? null : value;
}

int? _nullableInt(Map<String, dynamic> j, String key) {
  final value = j[key];
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}');
}

Practitioner practitionerFromJson(Map<String, dynamic> j) => Practitioner(
      id: '${j['id'] ?? ''}',
      fullName: '${j['fullName'] ?? j['name'] ?? 'Practitioner'}',
      title: _nullable(j, 'title'),
      specialty: _nullable(j, 'specialty'),
      registrationNumber: _nullable(j, 'registrationNumber'),
      phone: _nullable(j, 'phone'),
      email: _nullable(j, 'email'),
      consultationFeeMinor: _nullableInt(j, 'consultationFeeMinor'),
      consultationFeeCurrency: _nullable(j, 'consultationFeeCurrency'),
      status: '${j['status'] ?? 'active'}',
      version: _nullableInt(j, 'version') ?? 1,
      credentials: [
        for (final c in asMapList(j['credentials'])) credentialFromJson(c),
      ],
      assignments: [
        for (final a in asMapList(j['assignments'])) assignmentFromJson(a),
      ],
      availability: [
        for (final a in asMapList(j['availability'])) availabilityFromJson(a),
      ],
      exceptions: [
        for (final e in asMapList(j['exceptions'])) exceptionFromJson(e),
      ],
      capacityRules: [
        for (final r in asMapList(j['capacityRules'])) capacityRuleFromJson(r),
      ],
    );

PractitionerCredential credentialFromJson(Map<String, dynamic> j) =>
    PractitionerCredential(
      id: '${j['id'] ?? ''}',
      credentialType: '${j['credentialType'] ?? 'other'}',
      credentialNumber: '${j['credentialNumber'] ?? ''}',
      issuingAuthority: _nullable(j, 'issuingAuthority'),
      issuedOn: _nullable(j, 'issuedOn'),
      expiresOn: _nullable(j, 'expiresOn'),
      verified: j['verified'] == true,
    );

PractitionerAssignment assignmentFromJson(Map<String, dynamic> j) =>
    PractitionerAssignment(
      id: '${j['id'] ?? ''}',
      facilityId: '${j['facilityId'] ?? ''}',
      departmentId: _nullable(j, 'departmentId'),
      roomId: _nullable(j, 'roomId'),
      isPrimary: j['isPrimary'] == true,
    );

PractitionerAvailability availabilityFromJson(Map<String, dynamic> j) =>
    PractitionerAvailability(
      id: '${j['id'] ?? ''}',
      facilityId: '${j['facilityId'] ?? ''}',
      dayOfWeek: _nullableInt(j, 'dayOfWeek') ?? 0,
      startsAt: '${j['startsAt'] ?? ''}'.padRight(5).substring(0, 5),
      endsAt: '${j['endsAt'] ?? ''}'.padRight(5).substring(0, 5),
      slotMinutes: _nullableInt(j, 'slotMinutes') ?? 15,
      maxPatients: _nullableInt(j, 'maxPatients'),
      effectiveFrom: _nullable(j, 'effectiveFrom'),
      effectiveTo: _nullable(j, 'effectiveTo'),
    );

PractitionerException exceptionFromJson(Map<String, dynamic> j) =>
    PractitionerException(
      id: '${j['id'] ?? ''}',
      facilityId: _nullable(j, 'facilityId'),
      kind: '${j['kind'] ?? 'exception'}',
      startsOn: '${j['startsOn'] ?? ''}',
      endsOn: '${j['endsOn'] ?? ''}',
      startsAt: _nullable(j, 'startsAt')?.padRight(5).substring(0, 5),
      endsAt: _nullable(j, 'endsAt')?.padRight(5).substring(0, 5),
      reason: _nullable(j, 'reason'),
    );

PractitionerCapacityRule capacityRuleFromJson(Map<String, dynamic> j) =>
    PractitionerCapacityRule(
      id: '${j['id'] ?? ''}',
      facilityId: _nullable(j, 'facilityId'),
      maxPerSession: _nullableInt(j, 'maxPerSession'),
      maxPerDay: _nullableInt(j, 'maxPerDay'),
      effectiveFrom: _nullable(j, 'effectiveFrom'),
      effectiveTo: _nullable(j, 'effectiveTo'),
    );

/// Demo practitioners: clearly labelled demo data, local mutations
/// only, nothing leaves the device. Mirrors the live shapes so the
/// same screens render both paths.
class DemoPractitioners {
  DemoPractitioners._();
  static final instance = DemoPractitioners._();

  static const facilities = [
    Facility(id: 'demo-fac-main', name: 'Main Chamber'),
    Facility(id: 'demo-fac-north', name: 'North Branch'),
  ];

  static const departments = [
    FacilityUnitOption(
      id: 'demo-dept-medicine',
      facilityId: 'demo-fac-main',
      name: 'Medicine',
    ),
    FacilityUnitOption(
      id: 'demo-dept-paeds',
      facilityId: 'demo-fac-main',
      name: 'Paediatrics',
    ),
    FacilityUnitOption(
      id: 'demo-dept-cardio',
      facilityId: 'demo-fac-north',
      name: 'Cardiology',
    ),
  ];

  static const rooms = [
    FacilityUnitOption(
      id: 'demo-room-3',
      facilityId: 'demo-fac-main',
      departmentId: 'demo-dept-medicine',
      name: 'Room 3',
    ),
    FacilityUnitOption(
      id: 'demo-room-4',
      facilityId: 'demo-fac-main',
      departmentId: 'demo-dept-medicine',
      name: 'Room 4',
    ),
    FacilityUnitOption(
      id: 'demo-room-5',
      facilityId: 'demo-fac-main',
      departmentId: 'demo-dept-paeds',
      name: 'Room 5',
    ),
    FacilityUnitOption(
      id: 'demo-room-n1',
      facilityId: 'demo-fac-north',
      departmentId: 'demo-dept-cardio',
      name: 'Room N1',
    ),
  ];

  final _items = <Practitioner>[
    const Practitioner(
      id: 'demo-prac-1',
      fullName: 'Dr. Farhana Rahman Chowdhury',
      title: 'MBBS, FCPS',
      specialty: 'Medicine',
      registrationNumber: 'BMDC-48213',
      phone: '01712-000111',
      email: 'farhana@demo.clinic',
      consultationFeeMinor: 80000,
      consultationFeeCurrency: 'BDT',
      credentials: [
        PractitionerCredential(
          id: 'demo-cred-1',
          credentialType: 'medical_registration',
          credentialNumber: 'BMDC-48213',
          issuingAuthority: 'BMDC',
          issuedOn: '2018-03-12',
          expiresOn: '2028-03-11',
          verified: true,
        ),
        PractitionerCredential(
          id: 'demo-cred-2',
          credentialType: 'specialist',
          credentialNumber: 'FCPS-MED-2291',
          issuingAuthority: 'BCPS',
          issuedOn: '2022-07-01',
          verified: true,
        ),
      ],
      assignments: [
        PractitionerAssignment(
          id: 'demo-asg-1',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-medicine',
          roomId: 'demo-room-3',
          isPrimary: true,
        ),
      ],
      availability: [
        PractitionerAvailability(
          id: 'demo-av-1',
          facilityId: 'demo-fac-main',
          dayOfWeek: 6,
          startsAt: '10:00',
          endsAt: '13:00',
          maxPatients: 20,
        ),
        PractitionerAvailability(
          id: 'demo-av-2',
          facilityId: 'demo-fac-main',
          dayOfWeek: 0,
          startsAt: '10:00',
          endsAt: '13:00',
          maxPatients: 20,
        ),
        PractitionerAvailability(
          id: 'demo-av-3',
          facilityId: 'demo-fac-main',
          dayOfWeek: 1,
          startsAt: '17:00',
          endsAt: '20:00',
          slotMinutes: 20,
        ),
        PractitionerAvailability(
          id: 'demo-av-4',
          facilityId: 'demo-fac-main',
          dayOfWeek: 3,
          startsAt: '10:00',
          endsAt: '13:00',
          maxPatients: 20,
        ),
      ],
      exceptions: [
        PractitionerException(
          id: 'demo-ex-1',
          kind: 'leave',
          startsOn: '2026-12-27',
          endsOn: '2026-12-29',
          reason: 'Family leave (demo)',
        ),
      ],
      capacityRules: [
        PractitionerCapacityRule(
          id: 'demo-cap-1',
          facilityId: 'demo-fac-main',
          maxPerSession: 20,
          maxPerDay: 40,
        ),
      ],
    ),
    const Practitioner(
      id: 'demo-prac-2',
      fullName: 'Dr. Tanvir Hasan',
      title: 'MBBS, DCH',
      specialty: 'Paediatrics',
      registrationNumber: 'BMDC-51987',
      phone: '01812-000222',
      consultationFeeMinor: 60000,
      consultationFeeCurrency: 'BDT',
      credentials: [
        PractitionerCredential(
          id: 'demo-cred-3',
          credentialType: 'medical_registration',
          credentialNumber: 'BMDC-51987',
          issuingAuthority: 'BMDC',
          issuedOn: '2020-02-10',
          expiresOn: '2027-02-09',
          verified: true,
        ),
      ],
      assignments: [
        PractitionerAssignment(
          id: 'demo-asg-2',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-paeds',
          roomId: 'demo-room-5',
          isPrimary: true,
        ),
      ],
      availability: [
        PractitionerAvailability(
          id: 'demo-av-5',
          facilityId: 'demo-fac-main',
          dayOfWeek: 6,
          startsAt: '16:00',
          endsAt: '19:00',
        ),
        PractitionerAvailability(
          id: 'demo-av-6',
          facilityId: 'demo-fac-main',
          dayOfWeek: 2,
          startsAt: '16:00',
          endsAt: '19:00',
        ),
      ],
    ),
    const Practitioner(
      id: 'demo-prac-3',
      fullName: 'Dr. Ariful Islam',
      title: 'MBBS, MD',
      specialty: 'Cardiology',
      phone: '01912-000333',
      consultationFeeMinor: 100000,
      consultationFeeCurrency: 'BDT',
      status: 'on_leave',
      assignments: [
        PractitionerAssignment(
          id: 'demo-asg-3',
          facilityId: 'demo-fac-north',
          departmentId: 'demo-dept-cardio',
          roomId: 'demo-room-n1',
          isPrimary: true,
        ),
      ],
    ),
  ];

  List<Practitioner> list(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return List.unmodifiable(_items);
    return _items
        .where(
          (p) =>
              p.fullName.toLowerCase().contains(q) ||
              (p.specialty ?? '').toLowerCase().contains(q),
        )
        .toList();
  }

  Practitioner? detail(String id) {
    for (final p in _items) {
      if (p.id == id) return p;
    }
    return null;
  }

  String _newId(String prefix) =>
      'demo-$prefix-${DateTime.now().microsecondsSinceEpoch}';

  Practitioner create({
    required String fullName,
    String? title,
    String? specialty,
    String? registrationNumber,
    String? phone,
    String? email,
    int? consultationFeeMinor,
  }) {
    final practitioner = Practitioner(
      id: _newId('prac'),
      fullName: fullName.trim(),
      title: _text(title),
      specialty: _text(specialty),
      registrationNumber: _text(registrationNumber),
      phone: _text(phone),
      email: _text(email),
      consultationFeeMinor: consultationFeeMinor,
      consultationFeeCurrency: consultationFeeMinor == null ? null : 'BDT',
    );
    _items.add(practitioner);
    return practitioner;
  }

  void _replace(Practitioner next) {
    final i = _items.indexWhere((p) => p.id == next.id);
    if (i >= 0) _items[i] = next;
  }

  Practitioner? update(
    String id, {
    required String fullName,
    String? title,
    String? specialty,
    String? registrationNumber,
    String? phone,
    String? email,
    int? consultationFeeMinor,
    String? status,
  }) {
    final current = detail(id);
    if (current == null) return null;
    final next = Practitioner(
      id: current.id,
      fullName: fullName.trim(),
      title: _text(title),
      specialty: _text(specialty),
      registrationNumber: _text(registrationNumber),
      phone: _text(phone),
      email: _text(email),
      consultationFeeMinor: consultationFeeMinor,
      consultationFeeCurrency: consultationFeeMinor == null ? null : 'BDT',
      status: status ?? current.status,
      version: current.version + 1,
      credentials: current.credentials,
      assignments: current.assignments,
      availability: current.availability,
      exceptions: current.exceptions,
      capacityRules: current.capacityRules,
    );
    _replace(next);
    return next;
  }

  void addCredential(
    String practitionerId, {
    required String credentialType,
    required String credentialNumber,
    String? issuingAuthority,
    String? issuedOn,
    String? expiresOn,
    bool verified = false,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        credentials: [
          ...current.credentials,
          PractitionerCredential(
            id: _newId('cred'),
            credentialType: credentialType,
            credentialNumber: credentialNumber.trim(),
            issuingAuthority: _text(issuingAuthority),
            issuedOn: issuedOn,
            expiresOn: expiresOn,
            verified: verified,
          ),
        ],
      ),
    );
  }

  void updateCredential(
    String practitionerId,
    String credentialId, {
    required String credentialType,
    required String credentialNumber,
    String? issuingAuthority,
    String? issuedOn,
    String? expiresOn,
    bool verified = false,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        credentials: [
          for (final c in current.credentials)
            if (c.id == credentialId)
              PractitionerCredential(
                id: c.id,
                credentialType: credentialType,
                credentialNumber: credentialNumber.trim(),
                issuingAuthority: _text(issuingAuthority),
                issuedOn: issuedOn,
                expiresOn: expiresOn,
                verified: verified,
              )
            else
              c,
        ],
      ),
    );
  }

  void deleteCredential(String practitionerId, String credentialId) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        credentials:
            current.credentials.where((c) => c.id != credentialId).toList(),
      ),
    );
  }

  void addAssignment(
    String practitionerId, {
    required String facilityId,
    String? departmentId,
    String? roomId,
    bool isPrimary = false,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        assignments: [
          ...current.assignments,
          PractitionerAssignment(
            id: _newId('asg'),
            facilityId: facilityId,
            departmentId: departmentId,
            roomId: roomId,
            isPrimary: isPrimary,
          ),
        ],
      ),
    );
  }

  void deleteAssignment(String practitionerId, String assignmentId) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        assignments:
            current.assignments.where((a) => a.id != assignmentId).toList(),
      ),
    );
  }

  void addAvailability(
    String practitionerId, {
    required String facilityId,
    required int dayOfWeek,
    required String startsAt,
    required String endsAt,
    int slotMinutes = 15,
    int? maxPatients,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        availability: [
          ...current.availability,
          PractitionerAvailability(
            id: _newId('av'),
            facilityId: facilityId,
            dayOfWeek: dayOfWeek,
            startsAt: startsAt,
            endsAt: endsAt,
            slotMinutes: slotMinutes,
            maxPatients: maxPatients,
          ),
        ],
      ),
    );
  }

  void updateAvailability(
    String practitionerId,
    String availabilityId, {
    required String startsAt,
    required String endsAt,
    int slotMinutes = 15,
    int? maxPatients,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        availability: [
          for (final a in current.availability)
            if (a.id == availabilityId)
              PractitionerAvailability(
                id: a.id,
                facilityId: a.facilityId,
                dayOfWeek: a.dayOfWeek,
                startsAt: startsAt,
                endsAt: endsAt,
                slotMinutes: slotMinutes,
                maxPatients: maxPatients,
                effectiveFrom: a.effectiveFrom,
                effectiveTo: a.effectiveTo,
              )
            else
              a,
        ],
      ),
    );
  }

  void deleteAvailability(String practitionerId, String availabilityId) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        availability:
            current.availability.where((a) => a.id != availabilityId).toList(),
      ),
    );
  }

  void addException(
    String practitionerId, {
    String? facilityId,
    required String kind,
    required String startsOn,
    required String endsOn,
    String? startsAt,
    String? endsAt,
    String? reason,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        exceptions: [
          ...current.exceptions,
          PractitionerException(
            id: _newId('ex'),
            facilityId: facilityId,
            kind: kind,
            startsOn: startsOn,
            endsOn: endsOn,
            startsAt: startsAt,
            endsAt: endsAt,
            reason: _text(reason),
          ),
        ],
      ),
    );
  }

  void deleteException(String practitionerId, String exceptionId) {
    final current = detail(practitionerId);
    if (current == null) return;
    _replace(
      current.copyWith(
        exceptions:
            current.exceptions.where((e) => e.id != exceptionId).toList(),
      ),
    );
  }

  void setCapacityRule(
    String practitionerId, {
    String? facilityId,
    int? maxPerSession,
    int? maxPerDay,
    String? effectiveFrom,
    String? effectiveTo,
  }) {
    final current = detail(practitionerId);
    if (current == null) return;
    final existing = current.capacityRules
        .where((r) => r.facilityId == facilityId)
        .firstOrNull;
    _replace(
      current.copyWith(
        capacityRules: [
          for (final r in current.capacityRules)
            if (r.facilityId != facilityId) r,
          PractitionerCapacityRule(
            id: existing?.id ?? _newId('cap'),
            facilityId: facilityId,
            maxPerSession: maxPerSession,
            maxPerDay: maxPerDay,
            effectiveFrom: effectiveFrom,
            effectiveTo: effectiveTo,
          ),
        ],
      ),
    );
  }
}
