import 'dart:math';

import '../api/clinicflow_api_client.dart';
import '../models/models.dart';
import '../models/report_models.dart';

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

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "20 Dec 2026, 10:24 AM" in local time; empty when unknown.
String dateTimeLabel(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  return '${local.day} ${_monthNames[local.month - 1]} ${local.year}, '
      '${timeLabel(local)}';
}

/// "20 Dec 2026" in local time; empty when unknown.
String dateLabel(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  return '${local.day} ${_monthNames[local.month - 1]} ${local.year}';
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
    createdAt: DateTime.tryParse(_s(j, ['createdAt'])),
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
  final refunds = [
    for (final r in asMapList(j['refunds']))
      InvoiceRefund(
        id: _s(r, ['id']),
        amountMinor: _i(r, ['amountMinor']),
        reason: _s(r, ['reason']),
        status: _s(r, ['status'], 'requested'),
        method: _s(r, ['method'], 'cash'),
        requestedByUserId: _s(r, ['requestedByUserId']),
        decisionNote: r['decisionNote']?.toString(),
        createdAt: DateTime.tryParse(_s(r, ['requestedAt', 'createdAt'])),
      ),
  ];
  final adjustments = [
    for (final a in asMapList(j['adjustments']))
      InvoiceAdjustment(
        id: _s(a, ['id']),
        kind: _s(a, ['kind'], 'credit'),
        amountMinor: _i(a, ['amountMinor']),
        reason: _s(a, ['reason']),
        createdAt: DateTime.tryParse(_s(a, ['createdAt'])),
      ),
  ];
  return Invoice(
    id: _s(j, ['id']),
    number: _s(j, ['invoiceNumber', 'number'], 'Draft invoice'),
    patientName: _s(j, ['patientName'], 'Patient'),
    lines: lines,
    discountMinor: _i(j, ['discountMinor']),
    taxMinor: _i(j, ['taxMinor']),
    paidMinor: _i(j, ['paidMinor']),
    refundState: refunds.isEmpty ? null : refunds.last.status,
    status: _s(j, ['status'], 'issued'),
    patientId: _s(j, ['patientId']),
    currency: _s(j, ['currency'], 'BDT'),
    createdAt: DateTime.tryParse(_s(j, ['createdAt', 'issuedAt'])),
    // Server signed sum; fall back to summing the entries.
    adjustmentMinor: j['adjustmentMinor'] is num
        ? _i(j, ['adjustmentMinor'])
        : adjustments.fold<int>(0, (sum, a) => sum + a.signedMinor),
    adjustments: adjustments,
    refunds: refunds,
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
        createdAt: DateTime.tryParse(_s(order, ['createdAt'])),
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
          createdAt: DateTime.tryParse(_s(order, ['createdAt'])),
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
    this.readAt,
    this.failureReason,
  });
  final String id;
  final String title;
  final String body;
  final String status;
  final String channel;
  final DateTime? createdAt;

  /// Centre read state from the backend; null = unread.
  final DateTime? readAt;
  final String? failureReason;

  bool get isUnread => readAt == null;

  /// Backend retry accepts only failed/suppressed rows.
  bool get canRetry => status == 'failed' || status == 'suppressed';

  AppNotification copyWith({String? status, DateTime? readAt}) =>
      AppNotification(
        id: id,
        title: title,
        body: body,
        status: status ?? this.status,
        channel: channel,
        createdAt: createdAt,
        readAt: readAt ?? this.readAt,
        failureReason: status == 'pending' ? null : failureReason,
      );

  factory AppNotification.fromJson(Map<String, dynamic> j) {
    final vars = asMap(j['variables']);
    return AppNotification(
      id: _s(j, ['id']),
      // Backend rows carry top-level title/body; variables is only a
      // fallback for older payloads.
      title: _s(j, ['title'], _s(vars, ['title'], 'Notification')),
      body: _s(j, ['body'], _s(vars, ['body', 'message'])),
      status: _s(j, ['status'], 'scheduled'),
      channel: _s(j, ['channel'], 'in_app'),
      createdAt: DateTime.tryParse(_s(j, ['createdAt', 'scheduledAt'])),
      readAt: DateTime.tryParse(_s(j, ['readAt'])),
      failureReason: j['failureReason']?.toString(),
    );
  }
}

/// Patient notification channels, in profile display order. Values
/// match the backend NOTIFICATION_CHANNELS enum exactly.
const patientNotificationChannels = ['sms', 'email', 'push', 'in_app'];

/// One patient's channel opt-outs from
/// `GET /notifications/preferences/:patientId`. A channel with no
/// stored row is enabled (the backend default); only an explicit
/// opted-out row suppresses sending on that channel.
class PatientNotificationPreferences {
  const PatientNotificationPreferences({required this.optedOutByChannel});

  final Map<String, bool> optedOutByChannel;

  bool isEnabled(String channel) => !(optedOutByChannel[channel] ?? false);

  PatientNotificationPreferences withChannel(String channel, bool enabled) =>
      PatientNotificationPreferences(
        optedOutByChannel: {...optedOutByChannel, channel: !enabled},
      );

  factory PatientNotificationPreferences.fromJson(
    Map<String, dynamic> json,
  ) =>
      PatientNotificationPreferences(
        optedOutByChannel: {
          for (final row in asMapList(json['preferences']))
            if (patientNotificationChannels.contains(row['channel']))
              '${row['channel']}': row['optedOut'] == true,
        },
      );
}

/// Backend document rules (docs/patients-practitioners.md): PDF, PNG,
/// JPEG or WebP only, 10 MB max, content sniffed server-side.
const maxPatientDocumentBytes = 10 * 1024 * 1024;

const patientDocumentTypes = [
  'prescription',
  'lab_report',
  'imaging',
  'referral',
  'consent',
  'identity',
  'other',
];

/// MIME type the backend accepts for [fileName], or null when the
/// extension is not an allowed document type.
String? mimeTypeForFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0) return null;
  return switch (fileName.substring(dot + 1).toLowerCase()) {
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    _ => null,
  };
}

PatientDocument patientDocumentFromJson(Map<String, dynamic> j) =>
    PatientDocument(
      id: _s(j, ['id']),
      patientId: _s(j, ['patientId']),
      documentType: _s(j, ['documentType'], 'other'),
      title: _s(j, ['title'], 'Document'),
      mimeType: _s(j, ['mimeType']),
      sizeBytes: _i(j, ['sizeBytes']),
      createdAt: DateTime.tryParse(_s(j, ['createdAt'])),
    );

/// Signed download link from
/// `GET /patients/:id/documents/:documentId/download-url`.
/// Memory storage returns a relative path; [url] is already resolved
/// against the API origin so it can be opened directly.
class DocumentDownloadLink {
  const DocumentDownloadLink({
    required this.url,
    required this.expiresInSeconds,
  });
  final String url;
  final int expiresInSeconds;
}

String _statusLabel(String raw) => raw
    .split('_')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

/// Builds the live patient timeline from real records only, newest
/// first. Every source is optional: a source the caller's role cannot
/// read (e.g. clinical for receptionist/billing) is simply absent,
/// never invented. Lists are filtered to [patient] again here even
/// though the API also accepts a patientId query.
List<TimelineEvent> buildPatientTimeline({
  required Patient patient,
  List<Appointment> appointments = const [],
  Map<String, dynamic>? clinical,
  List<DiagnosticOrder> diagnosticOrders = const [],
  List<Invoice> invoices = const [],
  List<PatientDocument> documents = const [],
}) {
  final events = <TimelineEvent>[];
  void add(String title, String subtitle, DateTime? at, String kind) {
    events.add(
      TimelineEvent(
        title: title,
        subtitle: subtitle,
        when: dateTimeLabel(at),
        kind: kind,
        at: at,
      ),
    );
  }

  for (final a in appointments.where((a) => a.patientId == patient.id)) {
    final at = a.startsAt;
    add(
      'Appointment ${_statusLabel(a.status.name == 'checkedIn' ? 'checked_in' : a.status.name == 'inProgress' ? 'in_progress' : a.status.name == 'noShow' ? 'no_show' : a.status.name).toLowerCase()}',
      [
        a.practitionerName,
        if (a.room.isNotEmpty) a.room,
        _statusLabel(a.reasonCategory),
      ].join(' · '),
      at,
      'appointment',
    );
  }

  if (clinical != null) {
    for (final allergy in asMapList(clinical['allergies'])) {
      final reaction = _s(allergy, ['reaction']);
      final severity = _s(allergy, ['severity']);
      add(
        'Allergy recorded: ${_s(allergy, ['substance'], 'Allergen')}',
        [
          if (reaction.isNotEmpty) reaction,
          if (severity.isNotEmpty) _statusLabel(severity),
        ].join(' · '),
        DateTime.tryParse(_s(allergy, ['createdAt'])),
        'allergy',
      );
    }
    for (final condition in asMapList(clinical['conditions'])) {
      add(
        'Condition: ${_s(condition, ['name'], 'Condition')}',
        [
          _statusLabel(_s(condition, ['status'], 'active')),
          if (_s(condition, ['code']).isNotEmpty) _s(condition, ['code']),
        ].join(' · '),
        DateTime.tryParse(
          _s(condition, ['diagnosedOn', 'createdAt']),
        ),
        'condition',
      );
    }
    for (final history in asMapList(clinical['medicalHistory'])) {
      add(
        _s(history, ['title'], 'Medical history'),
        [
          _statusLabel(_s(history, ['category'])),
          if (_s(history, ['description']).isNotEmpty)
            _s(history, ['description']),
        ].where((e) => e.isNotEmpty).join(' · '),
        DateTime.tryParse(_s(history, ['occurredOn', 'createdAt'])),
        'history',
      );
    }
  }

  for (final order
      in diagnosticOrders.where((o) => o.patientId == patient.id)) {
    final result = order.resultValue == null
        ? _statusLabel(order.status)
        : '${order.resultValue}${order.unit == null ? '' : ' ${order.unit}'}'
            '${order.flag == null ? '' : ' · ${order.flag}'}';
    add(
      '${order.testName} ${_statusLabel(order.status).toLowerCase()}',
      result,
      order.createdAt,
      'result',
    );
  }

  for (final invoice in invoices.where((i) => i.patientId == patient.id)) {
    add(
      'Invoice ${invoice.number} ${_statusLabel(invoice.status).toLowerCase()}',
      '${formatMoney(invoice.totalMinor)} · '
          'paid ${formatMoney(invoice.paidMinor)}'
          '${invoice.balanceMinor > 0 ? ' · due ${formatMoney(invoice.balanceMinor)}' : ''}',
      invoice.createdAt,
      'invoice',
    );
  }

  for (final document in documents.where((d) => d.patientId == patient.id)) {
    add(
      document.title,
      '${document.typeLabel} · ${document.sizeLabel}',
      document.createdAt,
      'document',
    );
  }

  if (patient.createdAt != null) {
    add(
      'Patient registered',
      patient.patientNumber,
      patient.createdAt,
      'registration',
    );
  }

  events.sort((a, b) {
    if (a.at == null && b.at == null) return 0;
    if (a.at == null) return 1;
    if (b.at == null) return -1;
    return b.at!.compareTo(a.at!);
  });
  return events;
}

/// Live timeline plus which sources failed, so the UI can show what
/// loaded and offer retry instead of crashing or hiding the gap.
/// A 403 source is expected for restricted roles and is NOT counted
/// as a failure.
class PatientTimelineResult {
  const PatientTimelineResult({
    required this.events,
    required this.failedSources,
  });
  final List<TimelineEvent> events;
  final List<String> failedSources;
  bool get isPartial => failedSources.isNotEmpty;
}

/// Real API repositories. Every method maps backend JSON onto the
/// Phase 8 models; screens keep their shapes.
class ApiRepositories {
  ApiRepositories(this.client);
  final ClinicFlowApiClient client;

  // Patients -------------------------------------------------------
  Future<List<Patient>> searchPatients(
    String query, {
    String? facilityId,
  }) async {
    final json = await client.getJson(
      ApiPaths.patients,
      query: {
        // Facility context for facility-scoped staff (backend also
        // implies it for single-facility grants when omitted).
        if (facilityId != null) 'facilityId': facilityId,
        if (query.trim().isNotEmpty) 'query': query.trim(),
        'page': '1',
        'pageSize': '50',
      },
    );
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
    String? facilityId,
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.patients,
        body: {
          'fullName': fullName.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
          if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
          if (sex != null) 'sex': sex,
          if (bloodGroup != null && bloodGroup.isNotEmpty)
            'bloodGroup': bloodGroup,
          if (emergencyContactName != null && emergencyContactName.isNotEmpty)
            'emergencyContactName': emergencyContactName,
          if (emergencyContactPhone != null && emergencyContactPhone.isNotEmpty)
            'emergencyContactPhone': emergencyContactPhone,
          'confirmDuplicate': confirmDuplicate,
          if (facilityId != null) 'facilityId': facilityId,
        },
      ),
    );
    return patientFromJson(asMap(json['patient'] ?? json));
  }

  Future<Map<String, dynamic>> patientClinical(String id) async =>
      asMap(await client.getJson('${ApiPaths.patients}/$id/clinical'));

  Future<void> addAllergy(String patientId, String substance) async {
    await client.postJson(
      '${ApiPaths.patients}/$patientId/allergies',
      body: {'substance': substance},
    );
  }

  // Patient documents -------------------------------------------------
  // POST/GET /patients/:id/documents and
  // GET /patients/:id/documents/:documentId/download-url
  // (docs/patients-practitioners.md). Upload is base64 JSON; list and
  // download need encounters.read or patients.update, upload needs
  // patients.update or encounters.create (enforced server-side).

  Future<List<PatientDocument>> patientDocuments(String id) async {
    final json = await client.getJson('${ApiPaths.patients}/$id/documents');
    final documents = [
      for (final d in asMapList(json)) patientDocumentFromJson(d),
    ];
    documents.sort(
      (a, b) =>
          (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
    );
    return documents;
  }

  Future<PatientDocument> uploadPatientDocument(
    String id, {
    required String fileName,
    required String mimeType,
    required String base64,
    String? title,
    String documentType = 'other',
    String? facilityId,
  }) async {
    // Backend caps title/fileName at 200 characters.
    String capped(String value) =>
        value.length > 200 ? value.substring(0, 200) : value;
    final displayTitle =
        (title == null || title.trim().isEmpty) ? fileName : title.trim();
    final json = asMap(
      await client.postJson(
        '${ApiPaths.patients}/$id/documents',
        body: {
          'documentType': documentType,
          'title': capped(displayTitle),
          'fileName': capped(fileName),
          'mimeType': mimeType,
          'contentBase64': base64,
          if (facilityId != null) 'facilityId': facilityId,
        },
      ),
    );
    return patientDocumentFromJson(json);
  }

  Future<DocumentDownloadLink> patientDocumentDownloadUrl(
    String id,
    String documentId,
  ) async {
    final json = asMap(
      await client.getJson(
        '${ApiPaths.patients}/$id/documents/$documentId/download-url',
      ),
    );
    var url = _s(json, ['url']);
    if (url.startsWith('/')) {
      // Memory storage returns /api/v1/patient-documents/download/<token>;
      // resolve it against the API origin (S3 URLs are already absolute).
      var origin = client.config.baseUrl.replaceAll(RegExp(r'/+$'), '');
      if (origin.endsWith('/api/v1')) {
        origin = origin.substring(0, origin.length - '/api/v1'.length);
      }
      url = '$origin$url';
    }
    return DocumentDownloadLink(
      url: url,
      expiresInSeconds: _i(json, ['expiresInSeconds'], 300),
    );
  }

  /// Live timeline for one patient. Each source is fetched on its own;
  /// a 403 (role cannot read that source) degrades to "absent", other
  /// failures are reported in [PatientTimelineResult.failedSources].
  Future<PatientTimelineResult> patientTimeline(Patient patient) async {
    final failed = <String>[];
    Future<T?> source<T>(String name, Future<T> Function() run) async {
      try {
        return await run();
      } on ApiException catch (e) {
        if (e.statusCode != 403) failed.add(name);
        return null;
      } catch (_) {
        failed.add(name);
        return null;
      }
    }

    final results = await Future.wait([
      source('appointments', () => appointments(patientId: patient.id)),
      source('clinical', () => patientClinical(patient.id)),
      source('diagnostics', () => diagnosticOrders(patientId: patient.id)),
      source('invoices', () => invoices(patientId: patient.id)),
      source('documents', () => patientDocuments(patient.id)),
    ]);
    return PatientTimelineResult(
      events: buildPatientTimeline(
        patient: patient,
        appointments: (results[0] as List<Appointment>?) ?? const [],
        clinical: results[1] as Map<String, dynamic>?,
        diagnosticOrders: (results[2] as List<DiagnosticOrder>?) ?? const [],
        invoices: (results[3] as List<Invoice>?) ?? const [],
        documents: (results[4] as List<PatientDocument>?) ?? const [],
      ),
      failedSources: failed,
    );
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
    final json = await client.getJson(
      ApiPaths.appointmentSlots,
      query: {
        'practitionerId': practitionerId,
        'facilityId': facilityId,
        'from': day,
        'to': day,
      },
    );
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
          slots.add(
            SlotOption(
              startsAt: start,
              endsAt: start.add(Duration(minutes: slotMinutes)),
            ),
          );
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
    String? patientId,
  }) async {
    final json = await client.getJson(
      ApiPaths.appointments,
      query: {
        if (facilityId != null) 'facilityId': facilityId,
        if (patientId != null) 'patientId': patientId,
        if (date != null) 'date': date.toIso8601String().substring(0, 10),
        'page': '1',
        'pageSize': '100',
      },
    );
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

    /// Reminder offsets from More > Settings; null lets the backend
    /// default (24h + 2h) apply, empty means no reminders.
    List<int>? reminderOffsetsMinutes,
  }) async {
    final key = idempotencyKey ?? newIdempotencyKey('appointment');
    final json = asMap(
      await client.postJson(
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
          if (reminderOffsetsMinutes != null)
            'reminderOffsetsMinutes': reminderOffsetsMinutes,
          'idempotencyKey': key,
        },
      ),
    );
    return appointmentFromJson(asMap(json['appointment'] ?? json));
  }

  Future<Map<String, dynamic>> walkIn({
    required String patientId,
    required String practitionerId,
    required String facilityId,
    bool checkInImmediately = true,
  }) async {
    final key = newIdempotencyKey('walk-in');
    return asMap(
      await client.postJson(
        ApiPaths.walkIn,
        idempotencyKey: key,
        body: {
          'patientId': patientId,
          'practitionerId': practitionerId,
          'facilityId': facilityId,
          'checkInImmediately': checkInImmediately,
          'idempotencyKey': key,
        },
      ),
    );
  }

  Future<void> appointmentAction(
    String id,
    String action, [
    Map<String, dynamic>? body,
  ]) async {
    await client.postJson(
      '${ApiPaths.appointments}/$id/$action',
      body: body ?? const {},
    );
  }

  /// POST /appointments/:id/confirm with the Settings reminder
  /// offsets (null = backend default 24h + 2h, empty = none).
  Future<void> confirmAppointment(
    String id, {
    List<int>? reminderOffsetsMinutes,
  }) =>
      appointmentAction(id, 'confirm', {
        if (reminderOffsetsMinutes != null)
          'reminderOffsetsMinutes': reminderOffsetsMinutes,
      });

  Future<void> reschedule(
    String id, {
    required DateTime startsAt,
    required DateTime endsAt,
    String? reason,
    List<int>? reminderOffsetsMinutes,
  }) =>
      appointmentAction(id, 'reschedule', {
        'startsAt': startsAt.toUtc().toIso8601String(),
        'endsAt': endsAt.toUtc().toIso8601String(),
        if (reason != null) 'reason': reason,
        if (reminderOffsetsMinutes != null)
          'reminderOffsetsMinutes': reminderOffsetsMinutes,
      });

  // Queues ----------------------------------------------------------
  Future<List<QueueEntry>> queueEntries({String? facilityId}) async {
    final json = await client.getJson(
      ApiPaths.queues,
      query: {
        if (facilityId != null) 'facilityId': facilityId,
      },
    );
    final entries = <QueueEntry>[];
    for (final queue in asMapList(json)) {
      final queueId = _s(queue, ['id']);
      final practitioner = _s(queue, ['practitionerName']);
      final room = _s(queue, ['roomName', 'room']);
      final rawEntries = queue['entries'];
      if (rawEntries is List) {
        for (final e in asMapList(rawEntries)) {
          entries.add(
            queueEntryFromJson(
              e,
              queueId: queueId,
              practitionerName: practitioner,
              room: room,
            ),
          );
        }
      } else if (queue['tokenNumber'] != null) {
        entries.add(queueEntryFromJson(queue));
      }
    }
    entries.sort((a, b) => a.token.compareTo(b.token));
    return entries;
  }

  /// Privacy-safe waiting-room payload (tokens only). The backend
  /// filters by [practitionerId] when given.
  Future<Map<String, dynamic>> queueDisplay({
    String? facilityId,
    String? practitionerId,
  }) async =>
      asMap(
        await client.getJson(
          ApiPaths.queueDisplay,
          query: {
            if (facilityId != null) 'facilityId': facilityId,
            if (practitionerId != null) 'practitionerId': practitionerId,
          },
        ),
      );

  Future<void> callNext(String queueId) async {
    await client
        .postJson('${ApiPaths.queues}/$queueId/call-next', body: const {});
  }

  Future<void> queueEntryAction(String entryId, String action) async {
    await client.postJson(
      '${ApiPaths.queues}/entries/$entryId/$action',
      body: const {},
    );
  }

  // Encounters / notes / vitals --------------------------------------
  Future<Map<String, dynamic>> startEncounter({
    String? appointmentId,
    String? queueEntryId,
    String? chiefComplaint,
  }) async =>
      asMap(
        await client.postJson(
          ApiPaths.encounters,
          body: {
            if (appointmentId != null) 'appointmentId': appointmentId,
            if (queueEntryId != null) 'queueEntryId': queueEntryId,
            if (chiefComplaint != null) 'chiefComplaint': chiefComplaint,
          },
        ),
      );

  Future<Map<String, dynamic>> encounter(String id) async =>
      asMap(await client.getJson('${ApiPaths.encounters}/$id'));

  Future<Map<String, dynamic>> saveNoteDraft(
    String encounterId, {
    required int version,
    required Map<String, dynamic> content,
  }) async =>
      asMap(
        await client.patchJson(
          '${ApiPaths.encounters}/$encounterId/note',
          body: {'version': version, 'content': content},
        ),
      );

  Future<Map<String, dynamic>> signNote(String encounterId) async => asMap(
        await client.postJson(
          '${ApiPaths.encounters}/$encounterId/note/sign',
          body: const {},
        ),
      );

  Future<Map<String, dynamic>> amendNote(
    String encounterId, {
    required String reason,
    required Map<String, dynamic> content,
  }) async =>
      asMap(
        await client.postJson(
          '${ApiPaths.encounters}/$encounterId/note/amend',
          body: {'reason': reason, 'content': content},
        ),
      );

  Future<Map<String, dynamic>> recordVitals(
    String encounterId,
    Map<String, dynamic> vitals,
  ) async =>
      asMap(
        await client.postJson(
          '${ApiPaths.encounters}/$encounterId/vitals',
          body: vitals,
        ),
      );

  Future<void> completeEncounter(String encounterId) async {
    await client.postJson(
      '${ApiPaths.encounters}/$encounterId/complete',
      body: const {},
    );
  }

  // Prescriptions -----------------------------------------------------
  Future<Map<String, dynamic>> createPrescription({
    required String encounterId,
    required List<MedicationItem> items,
    String? advice,
    String? followUpDate,
    bool confirmAllergyWarning = false,
  }) async =>
      asMap(
        await client.postJson(
          ApiPaths.prescriptions,
          body: {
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
                  if (item.instruction.isNotEmpty)
                    'instructions': item.instruction,
                },
            ],
            if (advice != null) 'advice': advice,
            if (followUpDate != null) 'followUpDate': followUpDate,
            'confirmAllergyWarning': confirmAllergyWarning,
          },
        ),
      );

  Future<Map<String, dynamic>> signPrescription(
    String id, {
    bool confirmAllergyWarning = false,
  }) async =>
      asMap(
        await client.postJson(
          '${ApiPaths.prescriptions}/$id/sign',
          body: {'confirmAllergyWarning': confirmAllergyWarning},
        ),
      );

  Future<Map<String, dynamic>> prescriptionPrintData(String id) async =>
      asMap(await client.getJson('${ApiPaths.prescriptions}/$id/print-data'));

  // Diagnostics -------------------------------------------------------
  Future<List<Map<String, dynamic>>> diagnosticCatalog() async =>
      asMapList(await client.getJson(ApiPaths.diagnosticCatalog));

  Future<List<DiagnosticOrder>> diagnosticOrders({String? patientId}) async {
    final json = await client.getJson(
      ApiPaths.diagnosticOrders,
      query: {
        if (patientId != null) 'patientId': patientId,
      },
    );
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
      asMap(
        await client.postJson(
          ApiPaths.diagnosticOrders,
          body: {
            if (encounterId != null) 'encounterId': encounterId,
            if (patientId != null) 'patientId': patientId,
            if (facilityId != null) 'facilityId': facilityId,
            'catalogItemIds': catalogItemIds,
          },
        ),
      );

  Future<void> collectSpecimen(String itemId, String specimenId) async {
    await client.postJson(
      '/diagnostics/order-items/$itemId/collect',
      body: {'specimenId': specimenId},
    );
  }

  Future<void> startProcessing(String itemId) async {
    await client.postJson(
      '/diagnostics/order-items/$itemId/processing',
      body: const {},
    );
  }

  Future<Map<String, dynamic>> enterResult(
    String itemId, {
    required String value,
    String? unit,
    String flag = 'normal',
  }) async =>
      asMap(
        await client.postJson(
          '/diagnostics/order-items/$itemId/result',
          body: {
            'value': value,
            if (unit != null) 'unit': unit,
            'flag': flag,
          },
        ),
      );

  Future<void> authorizeResult(String resultId) async {
    await client
        .postJson('/diagnostics/results/$resultId/authorize', body: const {});
  }

  // Billing -----------------------------------------------------------
  Future<List<Map<String, dynamic>>> billingServices() async =>
      asMapList(await client.getJson(ApiPaths.billingServices));

  Future<List<Invoice>> invoices({
    String? facilityId,
    String? patientId,
  }) async {
    final json = await client.getJson(
      ApiPaths.invoices,
      query: {
        if (facilityId != null) 'facilityId': facilityId,
        if (patientId != null) 'patientId': patientId,
        'page': '1',
        'pageSize': '50',
      },
    );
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
    final json = asMap(
      await client.postJson(
        ApiPaths.invoices,
        body: {
          'facilityId': facilityId,
          'patientId': patientId,
          if (encounterId != null) 'encounterId': encounterId,
          'lines': lines,
          'includeConsultationCharge': includeConsultationCharge,
          'includeDiagnosticCharges': includeDiagnosticCharges,
          'issueImmediately': issueImmediately,
        },
      ),
    );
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
    return asMap(
      await client.postJson(
        '${ApiPaths.invoices}/$invoiceId/payments',
        idempotencyKey: key,
        body: {
          'method': method,
          'amountMinor': amountMinor,
          if (reference != null) 'reference': reference,
          'idempotencyKey': key,
        },
      ),
    );
  }

  /// Append-only adjustment: kind credit | write_off | debit.
  /// Needs billing.create; the server recomputes the balance.
  Future<Map<String, dynamic>> addInvoiceAdjustment(
    String invoiceId, {
    required String kind,
    required int amountMinor,
    required String reason,
  }) async =>
      asMap(
        await client.postJson(
          '${ApiPaths.invoices}/$invoiceId/adjustments',
          body: {'kind': kind, 'amountMinor': amountMinor, 'reason': reason},
        ),
      );

  Future<Map<String, dynamic>> requestRefund(
    String invoiceId, {
    required int amountMinor,
    required String reason,
    String method = 'cash',
  }) async {
    final key = newIdempotencyKey('refund');
    return asMap(
      await client.postJson(
        '${ApiPaths.invoices}/$invoiceId/refunds',
        idempotencyKey: key,
        body: {
          'amountMinor': amountMinor,
          'reason': reason,
          'method': method,
          'idempotencyKey': key,
        },
      ),
    );
  }

  /// Refund decisions need refunds.approve and a different user
  /// than the requester; the backend enforces both (403).
  Future<Map<String, dynamic>> decideRefund(
    String refundId, {
    required bool approve,
    String? note,
  }) async =>
      asMap(
        await client.postJson(
          '/billing/refunds/$refundId/${approve ? 'approve' : 'reject'}',
          body: {if (note != null && note.isNotEmpty) 'note': note},
        ),
      );

  Future<Map<String, dynamic>> receipt(String invoiceId) async =>
      asMap(await client.getJson('${ApiPaths.invoices}/$invoiceId/receipt'));

  // Dashboard / reports / staff / notifications ------------------------
  /// Backend dashboardQuerySchema requires facilityId; [date]
  /// (yyyy-MM-dd, facility-local) defaults to facility today.
  Future<Map<String, dynamic>> dashboard({
    String? facilityId,
    String? date,
  }) async =>
      asMap(
        await client.getJson(
          ApiPaths.dashboard,
          query: {
            if (facilityId != null) 'facilityId': facilityId,
            if (date != null) 'date': date,
          },
        ),
      );

  /// Backend reportQuerySchema requires [from]/[to] (yyyy-MM-dd,
  /// facility-local); names are revenue, no-show, workload, queue-wait.
  Future<Map<String, dynamic>> report(
    String name, {
    String? facilityId,
    String? from,
    String? to,
  }) async =>
      asMap(
        await client.getJson(
          '/reports/$name',
          query: {
            if (facilityId != null) 'facilityId': facilityId,
            if (from != null) 'from': from,
            if (to != null) 'to': to,
          },
        ),
      );

  /// One Reports-screen load: today's dashboard KPIs plus the four
  /// range reports, in parallel. A 403 (no reports.read) is thrown so
  /// the screen shows its permission state; other single-source
  /// failures degrade to a partial result named in
  /// [ReportsData.failedSources]. If every source fails, the first
  /// error is thrown for the error + retry state.
  Future<ReportsData> reportsData({
    required String facilityId,
    required DateTime from,
    required DateTime to,
  }) async {
    final fromText = reportDate(from);
    final toText = reportDate(to);
    Future<Map<String, dynamic>> ranged(String name) =>
        report(name, facilityId: facilityId, from: fromText, to: toText);

    final sources = <String, Future<Map<String, dynamic>>>{
      'dashboard': dashboard(facilityId: facilityId),
      'revenue': ranged('revenue'),
      'no-show': ranged('no-show'),
      'workload': ranged('workload'),
      'queue-wait': ranged('queue-wait'),
    };
    final results = <String, Map<String, dynamic>>{};
    final failed = <String>[];
    Object? firstError;
    await Future.wait([
      for (final entry in sources.entries)
        () async {
          try {
            results[entry.key] = await entry.value;
          } on ApiException catch (error) {
            if (error.statusCode == 403) rethrow;
            firstError ??= error;
            failed.add(entry.key);
          } catch (error) {
            firstError ??= error;
            failed.add(entry.key);
          }
        }(),
    ]);
    if (results.isEmpty && firstError != null) throw firstError!;

    final revenueJson = results['revenue'];
    final noShowJson = results['no-show'];
    final workloadJson = results['workload'];
    final queueWaitJson = results['queue-wait'];
    final dashboardJson = results['dashboard'];
    return ReportsData(
      from: from,
      to: to,
      kpis:
          dashboardJson == null ? null : DashboardKpis.fromJson(dashboardJson),
      revenue: revenueJson == null ? null : RevenueReport.fromJson(revenueJson),
      noShows:
          noShowJson == null ? const [] : noShowsByPractitioner(noShowJson),
      totalNoShows:
          noShowJson == null ? 0 : reportSummaryInt(noShowJson, 'totalNoShows'),
      workload: workloadJson == null
          ? const []
          : workloadByPractitioner(workloadJson),
      totalConsultations: workloadJson == null
          ? 0
          : reportSummaryInt(workloadJson, 'totalConsultations'),
      queueWait:
          queueWaitJson == null ? const [] : queueWaitDays(queueWaitJson),
      totalQueueEntries: queueWaitJson == null
          ? 0
          : reportSummaryInt(queueWaitJson, 'totalEntries'),
      failedSources: failed,
    );
  }

  // Staff list/invite/roles/status live in staff_repository.dart
  // (typed StaffMember extension on this class).

  // Typed department/room CRUD lives in facility_repository.dart
  // (extension on this class). These untyped lists stay for the
  // practitioner assignment editor.
  Future<List<Map<String, dynamic>>> departments() async =>
      asMapList(await client.getJson(ApiPaths.departments));

  Future<List<Map<String, dynamic>>> rooms() async =>
      asMapList(await client.getJson(ApiPaths.rooms));

  Future<List<AppNotification>> notifications() async => [
        for (final n in asMapList(await client.getJson(ApiPaths.notifications)))
          AppNotification.fromJson(n),
      ];

  /// POST /notifications/:id/mark-read (idempotent server-side).
  Future<AppNotification> markNotificationRead(String id) async =>
      AppNotification.fromJson(
        asMap(await client.postJson('${ApiPaths.notifications}/$id/mark-read')),
      );

  /// POST /notifications/:id/retry — re-queues a failed/suppressed
  /// notification. Backend requires exports.manage/organization.manage.
  Future<AppNotification> retryNotification(String id) async =>
      AppNotification.fromJson(
        asMap(await client.postJson('${ApiPaths.notifications}/$id/retry')),
      );

  /// GET /notifications/preferences/:patientId — channel opt-outs
  /// for one patient. Backend needs patients.read or reports.read.
  Future<PatientNotificationPreferences> notificationPreferences(
    String patientId,
  ) async =>
      PatientNotificationPreferences.fromJson(
        asMap(
          await client
              .getJson('${ApiPaths.notifications}/preferences/$patientId'),
        ),
      );

  /// PUT /notifications/preferences/:patientId — set one channel's
  /// opt-out. Backend needs patients.update or reports.read and
  /// audits the change. Throws [ApiException] on failure so the
  /// profile toggle can stay unchanged.
  Future<void> setNotificationPreference(
    String patientId, {
    required String channel,
    required bool optedOut,
  }) async {
    await client.putJson(
      '${ApiPaths.notifications}/preferences/$patientId',
      body: {'channel': channel, 'optedOut': optedOut},
    );
  }

  /// Device-token registration client stub. There is no backend
  /// device-token endpoint and no Firebase project yet, so this is
  /// deliberately NOT called with fake success: it records the
  /// intent locally through [onRegister] and reports unsupported.
  Future<bool> registerDeviceToken(String token) async => false;
}
