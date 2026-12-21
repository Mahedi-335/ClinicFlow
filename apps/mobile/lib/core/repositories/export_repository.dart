import 'dart:convert';

import '../api/clinicflow_api_client.dart';
import '../models/export_models.dart';
import '../session/session.dart' show RoleAssignment;
import 'api_repositories.dart';

/// Data export + report export API (reports.controller). The one
/// owner place is More > Data export.
///
/// Permission shape, mirrored by the UI: every route needs
/// `exports.manage`, and because the data-export routes (and
/// report-export list/process/download) carry no facility, only an
/// organization-wide grant satisfies them — a facility-scoped
/// grant can create a report export for its own facility but
/// cannot list or download anything. In the backend role map only
/// the organization owner and clinic administrator hold
/// `exports.manage`. A data export must be decided by a different
/// user than the requester, and clinical content enters a patient
/// bundle only when the approver holds organization-wide
/// `encounters.read` (so an administrator's approval produces a
/// bundle without clinical notes). The `audit` report type
/// additionally needs `audit.read`.
extension ExportRepositories on ApiRepositories {
  Future<List<DataExportRequest>> dataExportRequests() async => [
        for (final item
            in asMapList(await client.getJson(ApiPaths.dataExports)))
          dataExportFromJson(item),
      ];

  Future<DataExportRequest> createDataExportRequest({
    required String scope,
    String? patientId,
    String? reason,
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.dataExports,
        body: {
          'scope': scope,
          if (scope == 'patient' && patientId != null) 'patientId': patientId,
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
        },
      ),
    );
    return dataExportFromJson(json);
  }

  Future<DataExportRequest> decideDataExportRequest(
    String id, {
    required bool approve,
    String? note,
  }) async {
    final json = asMap(
      await client.postJson(
        '${ApiPaths.dataExports}/$id/${approve ? 'approve' : 'reject'}',
        body: {
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      ),
    );
    return dataExportFromJson(json);
  }

  /// The ready bundle as a JSON file. The backend returns the
  /// request plus `bundle`; the file content is the bundle only.
  Future<ExportDownload> downloadDataExport(String id) async {
    final json = asMap(
      await client.getJson('${ApiPaths.dataExports}/$id/download'),
    );
    final bundle = json['bundle'];
    final scope = '${json['scope'] ?? 'data'}';
    return ExportDownload(
      filename: 'clinicflow-$scope-export-$id.json',
      contentType: 'application/json',
      content: const JsonEncoder.withIndent('  ').convert(bundle),
    );
  }

  Future<List<ReportExportJob>> reportExportJobs() async => [
        for (final item
            in asMapList(await client.getJson(ApiPaths.reportExports)))
          reportExportFromJson(item),
      ];

  Future<ReportExportJob> createReportExportJob({
    required String reportType,
    required String format,
    String? facilityId,
    required String from,
    required String to,
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.reportExports,
        body: {
          'reportType': reportType,
          'format': format,
          if (facilityId != null) 'facilityId': facilityId,
          'from': from,
          'to': to,
        },
      ),
    );
    return reportExportFromJson(json);
  }

  Future<ReportExportJob> processReportExportJob(String id) async {
    final json = asMap(
      await client.postJson(
        '${ApiPaths.reportExports}/$id/process',
        body: const {},
      ),
    );
    return reportExportFromJson(json);
  }

  Future<ExportDownload> downloadReportExport(String id) async {
    final json = asMap(
      await client.getJson('${ApiPaths.reportExports}/$id/download'),
    );
    return ExportDownload(
      filename: '${json['filename'] ?? 'clinicflow-export-$id'}',
      contentType: '${json['contentType'] ?? 'text/plain'}',
      content: '${json['content'] ?? ''}',
      rowCount: _intOrNull(json['rowCount']),
    );
  }
}

int? _intOrNull(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}');
}

String? _text(dynamic value) {
  final text = value?.toString().trim();
  return (text == null || text.isEmpty || text == 'null') ? null : text;
}

DateTime? _date(dynamic value) => DateTime.tryParse('${value ?? ''}');

DataExportRequest dataExportFromJson(Map<String, dynamic> json) =>
    DataExportRequest(
      id: '${json['id'] ?? ''}',
      scope: '${json['scope'] ?? 'organization'}',
      status: '${json['status'] ?? 'requested'}',
      requestedByUserId: '${json['requestedByUserId'] ?? ''}',
      patientId: _text(json['patientId']),
      reason: _text(json['reason']),
      decidedByUserId: _text(json['decidedByUserId']),
      decidedAt: _date(json['decidedAt']),
      decisionNote: _text(json['decisionNote']),
      hasBundle: json['hasBundle'] == true || json['bundle'] != null,
      createdAt: _date(json['createdAt']),
      updatedAt: _date(json['updatedAt']),
    );

ReportExportJob reportExportFromJson(Map<String, dynamic> json) {
  final params = asMap(json['params']);
  return ReportExportJob(
    id: '${json['id'] ?? ''}',
    reportType: '${json['reportType'] ?? ''}',
    format: '${json['format'] ?? 'csv'}',
    status: '${json['status'] ?? 'pending'}',
    requestedByUserId: '${json['requestedByUserId'] ?? ''}',
    facilityId: _text(json['facilityId'] ?? params['facilityId']),
    from: _text(params['from']),
    to: _text(params['to']),
    practitionerId: _text(params['practitionerId']),
    resultSizeBytes: _intOrNull(json['resultSizeBytes']),
    rowCount: _intOrNull(json['rowCount']),
    error: _text(json['error']),
    hasResult: json['hasResult'] == true,
    createdAt: _date(json['createdAt']),
    completedAt: _date(json['completedAt']),
  );
}

/* Permission mirror --------------------------------------------------- */

/// Whether the role holds `exports.manage` at any scope (More
/// entry gate; the screen then requires the organization-wide
/// grant the backend routes actually accept).
bool canOpenDataExport(List<RoleAssignment> roles) =>
    roles.any((r) => r.permissions.contains('exports.manage'));

bool _orgWide(List<RoleAssignment> roles, String permission) => roles.any(
      (r) => r.facilityId == null && r.permissions.contains(permission),
    );

/// Organization-wide `exports.manage`: the grant every list,
/// decision and download route requires.
bool canManageExports(List<RoleAssignment> roles) =>
    _orgWide(roles, 'exports.manage');

/// Whether approving a patient export with these roles would put
/// clinical content in the bundle (organization-wide
/// `encounters.read`, exactly as the backend checks it).
bool approverIncludesClinical(List<RoleAssignment> roles) =>
    _orgWide(roles, 'encounters.read');

/// The `audit` report type additionally needs `audit.read` for
/// the export's facility (organization-wide when none is chosen).
bool canExportAuditReport(
  List<RoleAssignment> roles, {
  String? facilityId,
}) =>
    roles.any(
      (r) =>
          r.permissions.contains('audit.read') &&
          (r.facilityId == null ||
              (facilityId != null && r.facilityId == facilityId)),
    );

/* Demo exports -------------------------------------------------------- */

/// The demo signed-in user. Demo requests made from this device
/// are requested by this id, so the self-approval block is real in
/// demo too; approval of your own request is only possible through
/// the clearly labelled simulated approval by [demoExportOwnerId].
const demoExportSelfId = 'demo-user-you';
const demoExportOwnerId = 'demo-user-owner';
const demoExportOwnerName = 'Demo Owner';

/// Demo exports: clearly labelled sample data, local only, nothing
/// leaves the device. The store mirrors the backend rules —
/// different-user decision, clinical content only when the
/// approver has clinical access, download only when ready/
/// completed — so the same screen renders both paths.
class DemoExports {
  DemoExports._() {
    reset();
  }
  static final instance = DemoExports._();

  List<DataExportRequest> _requests = const [];
  List<ReportExportJob> _jobs = const [];

  /// requestId -> clinical content was included at approval.
  final _clinicalIncluded = <String, bool>{};

  /// jobId -> generated file content.
  final _jobContent = <String, String>{};
  var _nextId = 100;

  void reset() {
    _clinicalIncluded.clear();
    _jobContent.clear();
    _nextId = 100;
    final now = DateTime.now();
    _requests = [
      // Another user asked; you may approve or reject it. You are
      // the demo administrator (no clinical access), so approving
      // this patient export excludes clinical content — the dialog
      // says so, mirroring the backend.
      DataExportRequest(
        id: 'demo-data-export-4',
        scope: 'patient',
        status: 'requested',
        requestedByUserId: demoExportOwnerId,
        requestedByName: demoExportOwnerName,
        patientId: 'p2',
        patientName: 'আয়েশা সিদ্দিকা খাতুন',
        reason: 'Patient asked for a copy of her records',
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      // Your own request: self-approval is blocked; only the
      // labelled simulated approval by the Demo Owner can move it.
      DataExportRequest(
        id: 'demo-data-export-3',
        scope: 'organization',
        status: 'requested',
        requestedByUserId: demoExportSelfId,
        reason: 'Monthly backup summary',
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now.subtract(const Duration(hours: 5)),
      ),
      DataExportRequest(
        id: 'demo-data-export-2',
        scope: 'patient',
        status: 'ready',
        requestedByUserId: demoExportSelfId,
        patientId: 'p1',
        patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
        reason: 'Referral to district hospital',
        decidedByUserId: demoExportOwnerId,
        decidedByName: demoExportOwnerName,
        decidedAt: now.subtract(const Duration(days: 1, hours: 1)),
        decisionNote: 'Verified with the patient',
        hasBundle: true,
        createdAt: now.subtract(const Duration(days: 1, hours: 3)),
        updatedAt: now.subtract(const Duration(days: 1, hours: 1)),
      ),
      DataExportRequest(
        id: 'demo-data-export-1',
        scope: 'organization',
        status: 'rejected',
        requestedByUserId: demoExportSelfId,
        reason: 'Full database copy',
        decidedByUserId: demoExportOwnerId,
        decidedByName: demoExportOwnerName,
        decidedAt: now.subtract(const Duration(days: 3)),
        decisionNote: 'Use the summary export instead',
        createdAt: now.subtract(const Duration(days: 3, hours: 2)),
        updatedAt: now.subtract(const Duration(days: 3)),
      ),
    ];
    _clinicalIncluded['demo-data-export-2'] = true;

    String day(int daysAgo) {
      final date = now.subtract(Duration(days: daysAgo));
      return '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';
    }

    _jobs = [
      ReportExportJob(
        id: 'demo-report-export-3',
        reportType: 'revenue',
        format: 'csv',
        status: 'pending',
        requestedByUserId: demoExportSelfId,
        facilityId: 'demo-fac-main',
        from: day(6),
        to: day(0),
        createdAt: now.subtract(const Duration(minutes: 20)),
      ),
      ReportExportJob(
        id: 'demo-report-export-2',
        reportType: 'workload',
        format: 'json',
        status: 'completed',
        requestedByUserId: demoExportOwnerId,
        requestedByName: demoExportOwnerName,
        from: day(13),
        to: day(7),
        rowCount: 3,
        hasResult: true,
        createdAt: now.subtract(const Duration(days: 1, hours: 4)),
        completedAt: now.subtract(const Duration(days: 1, hours: 4)),
      ),
      ReportExportJob(
        id: 'demo-report-export-1',
        reportType: 'queue_wait',
        format: 'csv',
        status: 'failed',
        requestedByUserId: demoExportSelfId,
        facilityId: 'demo-fac-north',
        from: day(30),
        to: day(0),
        error: 'export exceeds 1000000 bytes; narrow the date range',
        createdAt: now.subtract(const Duration(days: 2)),
        completedAt: now.subtract(const Duration(days: 2)),
      ),
    ];
    _jobContent['demo-report-export-2'] = _demoReportContent(_jobs[1]);
    _jobs = [
      _jobs[0],
      _jobs[1].copyWith(
        resultSizeBytes:
            utf8.encode(_jobContent['demo-report-export-2']!).length,
      ),
      _jobs[2],
    ];
  }

  List<DataExportRequest> get requests => List.unmodifiable(_requests);
  List<ReportExportJob> get jobs => List.unmodifiable(_jobs);

  DataExportRequest createDataExport({
    required String scope,
    String? patientId,
    String? patientName,
    String? reason,
  }) {
    if (scope == 'patient' && (patientId == null || patientId.isEmpty)) {
      throw const ApiException(
        statusCode: 400,
        message: 'patientId is required for a patient data export',
      );
    }
    final now = DateTime.now();
    final request = DataExportRequest(
      id: 'demo-data-export-${_nextId++}',
      scope: scope,
      status: 'requested',
      requestedByUserId: demoExportSelfId,
      patientId: scope == 'patient' ? patientId : null,
      patientName: scope == 'patient' ? patientName : null,
      reason: (reason == null || reason.trim().isEmpty) ? null : reason.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _requests = [request, ..._requests];
    return request;
  }

  /// Mirrors the backend decision: already decided → 409, the
  /// requester deciding their own → 403 self-approval. Approval
  /// builds the (demo) bundle at once; clinical content only when
  /// [approverHasClinical].
  DataExportRequest decideDataExport(
    String id, {
    required bool approve,
    String? note,
    String approverId = demoExportSelfId,
    String? approverName,
    bool approverHasClinical = false,
  }) {
    final index = _requests.indexWhere((r) => r.id == id);
    if (index < 0) {
      throw const ApiException(
        statusCode: 404,
        message: 'data export request not found',
      );
    }
    final request = _requests[index];
    if (!request.isRequested) {
      throw const ApiException(
        statusCode: 409,
        code: 'data_export_decided',
        message: 'data export request has already been decided',
      );
    }
    if (request.requestedByUserId == approverId) {
      throw const ApiException(
        statusCode: 403,
        code: 'data_export_self_approval',
        message: 'the requester cannot approve their own data export',
      );
    }
    final now = DateTime.now();
    final updated = request.copyWith(
      status: approve ? 'ready' : 'rejected',
      decidedByUserId: approverId,
      decidedByName: approverName,
      decidedAt: now,
      decisionNote: (note == null || note.trim().isEmpty) ? null : note.trim(),
      hasBundle: approve,
      updatedAt: now,
    );
    if (approve) {
      _clinicalIncluded[id] = approverHasClinical && request.isPatientScope;
    }
    _requests = [..._requests]..[index] = updated;
    return updated;
  }

  ExportDownload downloadDataExport(String id) {
    final request = _requests.where((r) => r.id == id).firstOrNull;
    if (request == null) {
      throw const ApiException(
        statusCode: 404,
        message: 'data export request not found',
      );
    }
    if (!request.isReady) {
      throw ApiException(
        statusCode: 409,
        code: 'data_export_not_ready',
        message: 'data export is not ready',
        body: {'status': request.status},
      );
    }
    final clinical = _clinicalIncluded[id] ?? false;
    final bundle = request.isPatientScope
        ? {
            'demo': true,
            'scope': 'patient',
            'generatedAt': DateTime.now().toUtc().toIso8601String(),
            'clinicalContentIncluded': clinical,
            'patient': {
              'id': request.patientId,
              'fullName': request.patientName ?? 'Demo patient',
              if (clinical) 'bloodGroup': 'B+',
            },
            'appointments': [
              {'status': 'completed', 'source': 'walk_in'},
            ],
            'encounters': [
              {
                'status': 'completed',
                if (clinical) 'note': 'Demo clinical note (sample only).',
              },
            ],
            'note': 'Demo bundle — sample data only, nothing real.',
          }
        : {
            'demo': true,
            'scope': 'organization',
            'generatedAt': DateTime.now().toUtc().toIso8601String(),
            'clinicalContentIncluded': false,
            'organization': {'name': 'Demo Care Clinic'},
            'patientCountSample': 128,
            'invoiceCount': 342,
            'note':
                'Demo bundle — bounded summary sample, not a full database dump.',
          };
    return ExportDownload(
      filename: 'clinicflow-${request.scope}-export-$id.json',
      contentType: 'application/json',
      content: const JsonEncoder.withIndent('  ').convert(bundle),
    );
  }

  ReportExportJob createReportExport({
    required String reportType,
    required String format,
    String? facilityId,
    required String from,
    required String to,
    bool canAudit = false,
  }) {
    if (reportType == 'audit' && !canAudit) {
      throw const ApiException(
        statusCode: 403,
        message: 'missing permission: one of audit.read',
      );
    }
    final job = ReportExportJob(
      id: 'demo-report-export-${_nextId++}',
      reportType: reportType,
      format: format,
      status: 'pending',
      requestedByUserId: demoExportSelfId,
      facilityId: facilityId,
      from: from,
      to: to,
      createdAt: DateTime.now(),
    );
    _jobs = [job, ..._jobs];
    return job;
  }

  ReportExportJob processReportExport(String id) {
    final index = _jobs.indexWhere((j) => j.id == id);
    if (index < 0) {
      throw const ApiException(
        statusCode: 404,
        message: 'export job not found',
      );
    }
    final job = _jobs[index];
    if (job.isCompleted) return job;
    final content = _demoReportContent(job);
    _jobContent[id] = content;
    final updated = job.copyWith(
      status: 'completed',
      resultSizeBytes: utf8.encode(content).length,
      rowCount: job.format == 'csv' ? content.trim().split('\n').length - 1 : 3,
      clearError: true,
      hasResult: true,
      completedAt: DateTime.now(),
    );
    _jobs = [..._jobs]..[index] = updated;
    return updated;
  }

  ExportDownload downloadReportExport(String id) {
    final job = _jobs.where((j) => j.id == id).firstOrNull;
    if (job == null) {
      throw const ApiException(
        statusCode: 404,
        message: 'export job not found',
      );
    }
    if (!job.isCompleted) {
      throw ApiException(
        statusCode: 409,
        code: 'export_not_ready',
        message: 'export job is not completed',
        body: {'status': job.status},
      );
    }
    return ExportDownload(
      filename:
          'clinicflow-${job.reportType}-${job.from}-${job.to}.${job.format}',
      contentType: job.format == 'json' ? 'application/json' : 'text/csv',
      content: _jobContent[id] ?? _demoReportContent(job),
      rowCount: job.rowCount,
    );
  }

  String _demoReportContent(ReportExportJob job) {
    if (job.format == 'json') {
      return const JsonEncoder.withIndent('  ').convert({
        'demo': true,
        'reportType': job.reportType,
        'from': job.from,
        'to': job.to,
        'rows': [
          {'label': 'Demo row 1', 'value': 12},
          {'label': 'Demo row 2', 'value': 9},
          {'label': 'Demo row 3', 'value': 4},
        ],
        'note': 'Demo export — sample data only.',
      });
    }
    return 'date,report,value\n'
        '${job.from},${job.reportType},12\n'
        '${job.to},${job.reportType},9\n';
  }
}
