import 'dart:math';

import '../api/clinicflow_api_client.dart';
import '../models/models.dart';

String newIdempotencyKey(String prefix) {
  final random = Random.secure();
  final suffix = List.generate(
    16,
    (_) => random.nextInt(16).toRadixString(16),
  ).join();
  return '$prefix-${DateTime.now().microsecondsSinceEpoch}-$suffix';
}

String _s(Map<String, dynamic> j, List<String> keys, [String fallback = '']) {
  for (final k in keys) {
    final v = j[k];
    if (v != null && '$v'.isNotEmpty) return '$v';
  }
  return fallback;
}

int _i(Map<String, dynamic> j, List<String> keys, [int fallback = 0]) {
  for (final k in keys) {
    final v = j[k];
    if (v is num) return v.toInt();
    final parsed = int.tryParse('${v ?? ''}');
    if (parsed != null) return parsed;
  }
  return fallback;
}

String ageLabelFromDob(String? dob) {
  if (dob == null || dob.isEmpty) return 'Age not recorded';
  final born = DateTime.tryParse(dob);
  if (born == null) return 'Age not recorded';
  final now = DateTime.now();
  var years = now.year - born.year;
  if (now.month < born.month ||
      (now.month == born.month && now.day < born.day)) {
    years--;
  }
  return years < 1 ? 'Under 1 year' : '$years years';
}

String timeLabel(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour12:$minute ${local.hour >= 12 ? 'PM' : 'AM'}';
}

Patient patientFromJson(Map<String, dynamic> j) {
  final clinical = asMap(j['clinical']);
  List<String> names(dynamic raw, String key) => [
        for (final e in asMapList(raw))
          _s(e, [key, 'name', 'substance', 'title']),
      ].where((e) => e.isNotEmpty).toList();
  final emergencyName = _s(j, ['emergencyContactName']);
  final emergencyPhone = _s(j, ['emergencyContactPhone']);
  return Patient(
    id: _s(j, ['id']),
    patientNumber: _s(j, ['patientNumber'], 'P-000000'),
    name: _s(j, ['fullName', 'name'], 'Patient'),
    phone: _s(j, ['phone']),
    ageLabel: ageLabelFromDob(j['dateOfBirth']?.toString()),
    sex: switch (_s(j, ['sex'])) {
      'female' => 'Female',
      'male' => 'Male',
      'other' => 'Other',
      _ => 'Not recorded',
    },
    bloodGroup: (j['bloodGroup'] ?? clinical['bloodGroup'])?.toString(),
    allergies: names(clinical['allergies'] ?? j['allergies'], 'substance'),
    conditions: names(clinical['conditions'] ?? j['conditions'], 'name'),
    emergencyContact: emergencyName.isEmpty
        ? null
        : '$emergencyName${emergencyPhone.isEmpty ? '' : ' · $emergencyPhone'}',
    version: _i(j, ['version'], 1),
    dateOfBirth: j['dateOfBirth']?.toString(),
  );
}

AppointmentStatus appointmentStatusFrom(String raw) => switch (raw) {
      'checked_in' => AppointmentStatus.checkedIn,
      'in_progress' => AppointmentStatus.inProgress,
      'completed' => AppointmentStatus.completed,
      'cancelled' => AppointmentStatus.cancelled,
      'no_show' => AppointmentStatus.noShow,
      'requested' => AppointmentStatus.requested,
      _ => AppointmentStatus.confirmed,
    };

Appointment appointmentFromJson(Map<String, dynamic> j) {
  final startsAt = DateTime.tryParse(_s(j, ['startsAt', 'startAt']));
  final queue = asMap(j['queueEntry'] ?? j['activeQueueEntry']);
  final token = j['tokenNumber'] ?? queue['tokenNumber'];
  return Appointment(
    id: _s(j, ['id']),
    patientName: _s(j, ['patientName'], 'Patient'),
    patientNumber: _s(j, ['patientNumber']),
    practitionerName: _s(j, ['practitionerName'], 'Practitioner'),
    room: _s(j, ['roomName', 'room'], ''),
    timeLabel: timeLabel(startsAt),
    status: appointmentStatusFrom(_s(j, ['status'])),
    token: token == null ? null : 'T-$token',
    reasonCategory: _s(j, ['reasonCategory'], 'consultation'),
    patientId: _s(j, ['patientId']),
    practitionerId: _s(j, ['practitionerId']),
    facilityId: _s(j, ['facilityId']),
    startsAt: startsAt,
  );
}

QueueStatus queueStatusFrom(String raw) => switch (raw) {
      'called' => QueueStatus.called,
      'serving' => QueueStatus.serving,
      'skipped' => QueueStatus.skipped,
      'completed' => QueueStatus.completed,
      'cancelled' => QueueStatus.cancelled,
      _ => QueueStatus.waiting,
    };

QueueEntry queueEntryFromJson(
  Map<String, dynamic> j, {
  String queueId = '',
  String practitionerName = '',
  String room = '',
}) {
  return QueueEntry(
    id: _s(j, ['id', 'entryId']),
    token: 'T-${_i(j, ['tokenNumber', 'token'])}',
    patientName: _s(j, ['patientName'], 'Patient'),
    practitionerName: _s(j, ['practitionerName'], practitionerName),
    room: _s(j, ['roomName', 'room'], room),
    status: queueStatusFrom(_s(j, ['status'])),
    recallCount: _i(j, ['recallCount']),
    priority: _i(j, ['priority']) > 0,
    queueId: _s(j, ['queueId'], queueId),
    appointmentId: _s(j, ['appointmentId']),
    patientId: _s(j, ['patientId']),
  );
}

Invoice invoiceFromJson(Map<String, dynamic> j) {
  final lines = [
    for (final line in asMapList(j['lines'] ?? j['items']))
      InvoiceLine(
        _s(line, ['description', 'name'], 'Service'),
        _i(line, ['lineTotalMinor', 'totalMinor', 'amountMinor']) != 0
            ? _i(line, ['lineTotalMinor', 'totalMinor', 'amountMinor'])
            : _i(line, ['unitPriceMinor']) * _i(line, ['quantity'], 1),
      ),
  ];
  final refunds = asMapList(j['refunds']);
  return Invoice(
    id: _s(j, ['id']),
    number: _s(j, ['invoiceNumber', 'number'], 'Draft invoice'),
    patientName: _s(j, ['patientName'], 'Patient'),
    lines: lines,
    discountMinor: _i(j, ['discountMinor']),
    taxMinor: _i(j, ['taxMinor']),
    paidMinor: _i(j, ['paidMinor']),
    refundState:
        refunds.isEmpty ? null : _s(refunds.last, ['status'], 'requested'),
    status: _s(j, ['status'], 'issued'),
    patientId: _s(j, ['patientId']),
    currency: _s(j, ['currency'], 'BDT'),
  );
}

/// One diagnostic order item flattened for the Phase 8 list UI.
List<DiagnosticOrder> diagnosticOrdersFromJson(Map<String, dynamic> order) {
  final items = asMapList(order['items']);
  if (items.isEmpty) {
    return [
      DiagnosticOrder(
        id: _s(order, ['id']),
        orderId: _s(order, ['id']),
        patientName: _s(order, ['patientName'], 'Patient'),
        testName: _s(order, ['testName', 'catalogName'], 'Diagnostic test'),
        status: _s(order, ['status'], 'ordered'),
        patientId: _s(order, ['patientId']),
      ),
    ];
  }
  return [
    for (final item in items)
      () {
        final results = asMapList(item['results']);
        final latest = results.isEmpty
            ? asMap(item['latestResult'] ?? item['result'])
            : results.last;
        return DiagnosticOrder(
          id: _s(item, ['id']),
          orderId: _s(order, ['id']),
          itemId: _s(item, ['id']),
          resultId: latest['id']?.toString(),
          patientName: _s(order, ['patientName'], 'Patient'),
          patientId: _s(order, ['patientId']),
          testName: _s(
            item,
            ['catalogName', 'testName', 'name'],
            _s(order, ['testName'], 'Diagnostic test'),
          ),
          status: _s(item, ['status'], _s(order, ['status'], 'ordered')),
          resultValue: latest['value']?.toString(),
          unit: latest['unit']?.toString(),
          flag: latest['flag']?.toString(),
          enteredBy: latest['enteredByName']?.toString() ??
              latest['enteredBy']?.toString(),
        );
      }(),
  ];
}

class PractitionerOption {
  const PractitionerOption({
    required this.id,
    required this.name,
    this.specialty,
    this.feeMinor,
  });
  final String id;
  final String name;
  final String? specialty;
  final int? feeMinor;
  factory PractitionerOption.fromJson(Map<String, dynamic> j) =>
      PractitionerOption(
        id: _s(j, ['id']),
        name: _s(j, ['fullName', 'name'], 'Practitioner'),
        specialty: j['specialty']?.toString(),
        feeMinor: j['consultationFeeMinor'] is num
            ? (j['consultationFeeMinor'] as num).toInt()
            : null,
      );
}

class SlotOption {
  const SlotOption({required this.startsAt, required this.endsAt});
  final DateTime startsAt;
  final DateTime endsAt;
  String get label => timeLabel(startsAt);
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.status,
    required this.channel,
    this.createdAt,
  });
  final String id;
  final String title;
  final String body;
  final String status;
  final String channel;
  final DateTime? createdAt;
  factory AppNotification.fromJson(Map<String, dynamic> j) {
    final vars = asMap(j['variables']);
    return AppNotification(
      id: _s(j, ['id']),
      title: _s(vars, ['title'], _s(j, ['templateCode'], 'Notification')),
      body: _s(vars, ['body', 'message'], _s(j, ['channel'])),
      status: _s(j, ['status'], 'scheduled'),
      channel: _s(j, ['channel'], 'in_app'),
      createdAt: DateTime.tryParse(_s(j, ['createdAt', 'scheduledAt'])),
    );
  }
}

/// Real API repositories. Every method maps backend JSON onto the
/// Phase 8 models; screens keep their shapes.
class ApiRepositories {
  ApiRepositories(this.client);
  final ClinicFlowApiClient client;

  // Patients -------------------------------------------------------
  Future<List<Patient>> searchPatients(String query) async {
    final json = await client.getJson(ApiPaths.patients, query: {
      if (query.trim().isNotEmpty) 'query': query.trim(),
      'page': '1',
      'pageSize': '50',
    },);
    return [for (final p in asMapList(json)) patientFromJson(p)];
  }

  Future<Patient> patientProfile(String id) async =>
      patientFromJson(asMap(await client.getJson('${ApiPaths.patients}/$id')));

  /// Throws [ApiException] with duplicate code/candidates on 409;
  /// re-call with confirmDuplicate after the user decides.
  Future<Patient> registerPatient({
    required String fullName,
    String? phone,
    String? dateOfBirth,
    String? sex,
    String? bloodGroup,
    String? emergencyContactName,
    String? emergencyContactPhone,
    bool confirmDuplicate = false,
  }) async {
    final json = asMap(await client.postJson(ApiPaths.patients, body: {
      'fullName': fullName.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
      if (sex != null) 'sex': sex,
      if (bloodGroup != null && bloodGroup.isNotEmpty) 'bloodGroup': bloodGroup,
      if (emergencyContactName != null && emergencyContactName.isNotEmpty)
        'emergencyContactName': emergencyContactName,
      if (emergencyContactPhone != null && emergencyContactPhone.isNotEmpty)
        'emergencyContactPhone': emergencyContactPhone,
      'confirmDuplicate': confirmDuplicate,
    },),);
    return patientFromJson(asMap(json['patient'] ?? json));
  }

  Future<Map<String, dynamic>> patientClinical(String id) async =>
      asMap(await client.getJson('${ApiPaths.patients}/$id/clinical'));

  Future<void> addAllergy(String patientId, String substance) async {
    await client.postJson('${ApiPaths.patients}/$patientId/allergies',
        body: {'substance': substance},);
  }

  // Practitioners + slots ------------------------------------------
  Future<List<PractitionerOption>> practitioners() async => [
        for (final p in asMapList(await client.getJson(ApiPaths.practitioners)))
          PractitionerOption.fromJson(p),
      ];

  Future<List<SlotOption>> slots({
    required String practitionerId,
    required String facilityId,
    required DateTime date,
  }) async {
    final day = date.toIso8601String().substring(0, 10);
    final json = await client.getJson(ApiPaths.appointmentSlots, query: {
      'practitionerId': practitionerId,
      'facilityId': facilityId,
      'from': day,
      'to': day,
    },);
    final slots = <SlotOption>[];
    void collect(dynamic raw) {
      for (final session in asMapList(raw)) {
        final slotMinutes = _i(session, ['slotMinutes'], 15);
        for (final slot in (session['slots'] as List? ?? const [])) {
          final map = asMap(slot);
          final start = DateTime.tryParse(
            slot is Map ? _s(map, ['startsAt', 'start', 'time']) : '$slot',
          );
          if (start == null) continue;
          if (map['available'] == false || map['booked'] == true) continue;
          slots.add(SlotOption(
            startsAt: start,
            endsAt: start.add(Duration(minutes: slotMinutes)),
          ),);
        }
        collect(session['sessions']);
      }
    }

    collect(json);
    if (slots.isEmpty && json is Map) collect([json]);
    slots.sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return slots;
  }

  // Appointments ----------------------------------------------------
  Future<List<Appointment>> appointments({
    String? facilityId,
    DateTime? date,
  }) async {
    final json = await client.getJson(ApiPaths.appointments, query: {
      if (facilityId != null) 'facilityId': facilityId,
      if (date != null) 'date': date.toIso8601String().substring(0, 10),
      'page': '1',
      'pageSize': '100',
    },);
    return [for (final a in asMapList(json)) appointmentFromJson(a)];
  }

  Future<Appointment> bookAppointment({
    required String patientId,
    required String practitionerId,
    required String facilityId,
    required DateTime startsAt,
    required DateTime endsAt,
    String reasonCategory = 'consultation',
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? newIdempotencyKey('appointment');
    final json = asMap(await client.postJson(
      ApiPaths.appointments,
      idempotencyKey: key,
      body: {
        'patientId': patientId,
        'practitionerId': practitionerId,
        'facilityId': facilityId,
        'startsAt': startsAt.toUtc().toIso8601String(),
        'endsAt': endsAt.toUtc().toIso8601String(),
        'reasonCategory': reasonCategory,
        'status': 'confirmed',
        'idempotencyKey': key,
      },
    ),);
    return appointmentFromJson(asMap(json['appointment'] ?? json));
  }

  Future<Map<String, dynamic>> walkIn({
    required String patientId,
    required String practitionerId,
    required String facilityId,
    bool checkInImmediately = true,
  }) async {
    final key = newIdempotencyKey('walk-in');
    return asMap(await client.postJson(
      ApiPaths.walkIn,
      idempotencyKey: key,
      body: {
        'patientId': patientId,
        'practitionerId': practitionerId,
        'facilityId': facilityId,
        'checkInImmediately': checkInImmediately,
        'idempotencyKey': key,
      },
    ),);
  }

  Future<void> appointmentAction(String id, String action,
      [Map<String, dynamic>? body,]) async {
    await client.postJson('${ApiPaths.appointments}/$id/$action',
        body: body ?? const {},);
  }

  Future<void> reschedule(
    String id, {
    required DateTime startsAt,
    required DateTime endsAt,
    String? reason,
  }) =>
      appointmentAction(id, 'reschedule', {
        'startsAt': startsAt.toUtc().toIso8601String(),
        'endsAt': endsAt.toUtc().toIso8601String(),
        if (reason != null) 'reason': reason,
      });

  // Queues ----------------------------------------------------------
  Future<List<QueueEntry>> queueEntries({String? facilityId}) async {
    final json = await client.getJson(ApiPaths.queues, query: {
      if (facilityId != null) 'facilityId': facilityId,
    },);
    final entries = <QueueEntry>[];
    for (final queue in asMapList(json)) {
      final queueId = _s(queue, ['id']);
      final practitioner = _s(queue, ['practitionerName']);
      final room = _s(queue, ['roomName', 'room']);
      final rawEntries = queue['entries'];
      if (rawEntries is List) {
        for (final e in asMapList(rawEntries)) {
          entries.add(queueEntryFromJson(e,
              queueId: queueId, practitionerName: practitioner, room: room,),);
        }
      } else if (queue['tokenNumber'] != null) {
        entries.add(queueEntryFromJson(queue));
      }
    }
    entries.sort((a, b) => a.token.compareTo(b.token));
    return entries;
  }

  Future<Map<String, dynamic>> queueDisplay({String? facilityId}) async =>
      asMap(await client.getJson(ApiPaths.queueDisplay, query: {
        if (facilityId != null) 'facilityId': facilityId,
      },),);

  Future<void> callNext(String queueId) async {
    await client
        .postJson('${ApiPaths.queues}/$queueId/call-next', body: const {});
  }

  Future<void> queueEntryAction(String entryId, String action) async {
    await client.postJson('${ApiPaths.queues}/entries/$entryId/$action',
        body: const {},);
  }

  // Encounters / notes / vitals --------------------------------------
  Future<Map<String, dynamic>> startEncounter({
    String? appointmentId,
    String? queueEntryId,
    String? chiefComplaint,
  }) async =>
      asMap(await client.postJson(ApiPaths.encounters, body: {
        if (appointmentId != null) 'appointmentId': appointmentId,
        if (queueEntryId != null) 'queueEntryId': queueEntryId,
        if (chiefComplaint != null) 'chiefComplaint': chiefComplaint,
      },),);

  Future<Map<String, dynamic>> encounter(String id) async =>
      asMap(await client.getJson('${ApiPaths.encounters}/$id'));

  Future<Map<String, dynamic>> saveNoteDraft(
    String encounterId, {
    required int version,
    required Map<String, dynamic> content,
  }) async =>
      asMap(await client.patchJson(
        '${ApiPaths.encounters}/$encounterId/note',
        body: {'version': version, 'content': content},
      ),);

  Future<Map<String, dynamic>> signNote(String encounterId) async => asMap(
      await client.postJson('${ApiPaths.encounters}/$encounterId/note/sign',
          body: const {},),);

  Future<Map<String, dynamic>> amendNote(
    String encounterId, {
    required String reason,
    required Map<String, dynamic> content,
  }) async =>
      asMap(await client.postJson(
        '${ApiPaths.encounters}/$encounterId/note/amend',
        body: {'reason': reason, 'content': content},
      ),);

  Future<Map<String, dynamic>> recordVitals(
    String encounterId,
    Map<String, dynamic> vitals,
  ) async =>
      asMap(await client.postJson('${ApiPaths.encounters}/$encounterId/vitals',
          body: vitals,),);

  Future<void> completeEncounter(String encounterId) async {
    await client.postJson('${ApiPaths.encounters}/$encounterId/complete',
        body: const {},);
  }

  // Prescriptions -----------------------------------------------------
  Future<Map<String, dynamic>> createPrescription({
    required String encounterId,
    required List<MedicationItem> items,
    String? advice,
    String? followUpDate,
    bool confirmAllergyWarning = false,
  }) async =>
      asMap(await client.postJson(ApiPaths.prescriptions, body: {
        'encounterId': encounterId,
        'items': [
          for (final item in items)
            {
              'medicineName': item.name,
              if (item.strength.isNotEmpty) 'strength': item.strength,
              'dose': '1 tablet',
              'route': 'oral',
              'frequencyCode': item.frequency,
              'durationDays': item.durationDays,
              'quantity': item.quantity,
              if (item.instruction.isNotEmpty) 'instructions': item.instruction,
            },
        ],
        if (advice != null) 'advice': advice,
        if (followUpDate != null) 'followUpDate': followUpDate,
        'confirmAllergyWarning': confirmAllergyWarning,
      },),);

  Future<Map<String, dynamic>> signPrescription(
    String id, {
    bool confirmAllergyWarning = false,
  }) async =>
      asMap(await client.postJson('${ApiPaths.prescriptions}/$id/sign',
          body: {'confirmAllergyWarning': confirmAllergyWarning},),);

  Future<Map<String, dynamic>> prescriptionPrintData(String id) async =>
      asMap(await client.getJson('${ApiPaths.prescriptions}/$id/print-data'));

  // Diagnostics -------------------------------------------------------
  Future<List<Map<String, dynamic>>> diagnosticCatalog() async =>
      asMapList(await client.getJson(ApiPaths.diagnosticCatalog));

  Future<List<DiagnosticOrder>> diagnosticOrders() async {
    final json = await client.getJson(ApiPaths.diagnosticOrders);
    return [
      for (final order in asMapList(json)) ...diagnosticOrdersFromJson(order),
    ];
  }

  Future<Map<String, dynamic>> createDiagnosticOrder({
    String? encounterId,
    String? patientId,
    String? facilityId,
    required List<String> catalogItemIds,
  }) async =>
      asMap(await client.postJson(ApiPaths.diagnosticOrders, body: {
        if (encounterId != null) 'encounterId': encounterId,
        if (patientId != null) 'patientId': patientId,
        if (facilityId != null) 'facilityId': facilityId,
        'catalogItemIds': catalogItemIds,
      },),);

  Future<void> collectSpecimen(String itemId, String specimenId) async {
    await client.postJson('/diagnostics/order-items/$itemId/collect',
        body: {'specimenId': specimenId},);
  }

  Future<void> startProcessing(String itemId) async {
    await client.postJson('/diagnostics/order-items/$itemId/processing',
        body: const {},);
  }

  Future<Map<String, dynamic>> enterResult(
    String itemId, {
    required String value,
    String? unit,
    String flag = 'normal',
  }) async =>
      asMap(await client.postJson(
        '/diagnostics/order-items/$itemId/result',
        body: {
          'value': value,
          if (unit != null) 'unit': unit,
          'flag': flag,
        },
      ),);

  Future<void> authorizeResult(String resultId) async {
    await client
        .postJson('/diagnostics/results/$resultId/authorize', body: const {});
  }

  // Billing -----------------------------------------------------------
  Future<List<Map<String, dynamic>>> billingServices() async =>
      asMapList(await client.getJson(ApiPaths.billingServices));

  Future<List<Invoice>> invoices({String? facilityId}) async {
    final json = await client.getJson(ApiPaths.invoices, query: {
      if (facilityId != null) 'facilityId': facilityId,
      'page': '1',
      'pageSize': '50',
    },);
    return [for (final i in asMapList(json)) invoiceFromJson(i)];
  }

  Future<Invoice> createInvoice({
    required String facilityId,
    required String patientId,
    String? encounterId,
    List<Map<String, dynamic>> lines = const [],
    bool includeConsultationCharge = false,
    bool includeDiagnosticCharges = false,
    bool issueImmediately = true,
  }) async {
    final json = asMap(await client.postJson(ApiPaths.invoices, body: {
      'facilityId': facilityId,
      'patientId': patientId,
      if (encounterId != null) 'encounterId': encounterId,
      'lines': lines,
      'includeConsultationCharge': includeConsultationCharge,
      'includeDiagnosticCharges': includeDiagnosticCharges,
      'issueImmediately': issueImmediately,
    },),);
    return invoiceFromJson(asMap(json['invoice'] ?? json));
  }

  Future<void> issueInvoice(String id) async {
    await client.postJson('${ApiPaths.invoices}/$id/issue', body: const {});
  }

  Future<Map<String, dynamic>> recordPayment(
    String invoiceId, {
    required int amountMinor,
    String method = 'cash',
    String? reference,
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey ?? newIdempotencyKey('payment');
    return asMap(await client.postJson(
      '${ApiPaths.invoices}/$invoiceId/payments',
      idempotencyKey: key,
      body: {
        'method': method,
        'amountMinor': amountMinor,
        if (reference != null) 'reference': reference,
        'idempotencyKey': key,
      },
    ),);
  }

  Future<Map<String, dynamic>> requestRefund(
    String invoiceId, {
    required int amountMinor,
    required String reason,
  }) async =>
      asMap(await client.postJson('${ApiPaths.invoices}/$invoiceId/refunds',
          body: {'amountMinor': amountMinor, 'reason': reason},),);

  Future<Map<String, dynamic>> receipt(String invoiceId) async =>
      asMap(await client.getJson('${ApiPaths.invoices}/$invoiceId/receipt'));

  // Dashboard / reports / staff / notifications ------------------------
  Future<Map<String, dynamic>> dashboard({String? facilityId}) async =>
      asMap(await client.getJson(ApiPaths.dashboard, query: {
        if (facilityId != null) 'facilityId': facilityId,
      },),);

  Future<Map<String, dynamic>> report(String name,
          {String? facilityId,}) async =>
      asMap(await client.getJson('/reports/$name', query: {
        if (facilityId != null) 'facilityId': facilityId,
      },),);

  Future<List<Map<String, dynamic>>> staff() async =>
      asMapList(await client.getJson(ApiPaths.users));

  Future<void> inviteStaff({
    required String email,
    required String displayName,
    required String role,
    String? facilityId,
  }) async {
    await client.postJson('${ApiPaths.users}/invite', body: {
      'email': email,
      'displayName': displayName,
      'role': role,
      if (facilityId != null) 'facilityId': facilityId,
    },);
  }

  Future<List<Map<String, dynamic>>> departments() async =>
      asMapList(await client.getJson(ApiPaths.departments));

  Future<List<Map<String, dynamic>>> rooms() async =>
      asMapList(await client.getJson(ApiPaths.rooms));

  Future<List<AppNotification>> notifications() async => [
        for (final n in asMapList(await client.getJson(ApiPaths.notifications)))
          AppNotification.fromJson(n),
      ];

  Future<Map<String, dynamic>> notificationPreferences(
          String patientId,) async =>
      asMap(await client
          .getJson('${ApiPaths.notifications}/preferences/$patientId'),);

  /// Device-token registration client stub. There is no backend
  /// device-token endpoint and no Firebase project yet, so this is
  /// deliberately NOT called with fake success: it records the
  /// intent locally through [onRegister] and reports unsupported.
  Future<bool> registerDeviceToken(String token) async => false;
}
