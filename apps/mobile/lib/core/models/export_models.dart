/// Typed shapes for the backend export endpoints
/// (services/api/src/clinic/reports.controller.ts +
/// reports.service.ts, verified Dec 2026):
///
/// Data export requests — `exports.manage` (organization-wide grant
/// only; the routes carry no facility, so a facility-scoped grant
/// never satisfies them):
/// - `POST /data-exports` {scope: patient|organization, patientId?,
///   reason?} → status `requested`. patientId is required for the
///   patient scope.
/// - `GET /data-exports` → {items, total}, newest first, no bundle.
/// - `POST /data-exports/:id/approve|reject` {note?} — a different
///   user than the requester only (403 `data_export_self_approval`);
///   already decided → 409 `data_export_decided`. Approval builds
///   the bundle immediately and moves the request to `ready`;
///   clinical content (notes, prescription items/advice, blood
///   group) is included only when the approver holds
///   organization-wide `encounters.read`. The organization bundle
///   is a bounded summary, never clinical, not a database dump.
/// - `GET /data-exports/:id/download` → the request plus `bundle`
///   (JSON) once `ready`, else 409 `data_export_not_ready`.
///
/// Report export jobs — `exports.manage` (create may use a
/// facility-scoped grant when facilityId matches it; list/process/
/// download need the organization-wide grant). The `audit` report
/// type additionally needs `audit.read`:
/// - `POST /reports/exports` {reportType, format: csv|json,
///   facilityId?, from, to, practitionerId?} → status `pending`.
/// - `GET /reports/exports` → {items, total}, no result content.
/// - `POST /reports/exports/:id/process` → runs the job inline:
///   `completed` with rowCount/resultSizeBytes, or `failed` with
///   `error` (content is capped at 1 MB). Processing an already
///   completed job returns it unchanged.
/// - `GET /reports/exports/:id/download` → {filename, contentType,
///   sizeBytes, rowCount, content} once completed.
library;

import 'dart:convert';

/// Backend REPORT_TYPES (packages/shared/src/billing.ts).
const exportReportTypes = [
  'revenue',
  'no_show',
  'workload',
  'queue_wait',
  'audit',
];

class DataExportRequest {
  const DataExportRequest({
    required this.id,
    required this.scope,
    required this.status,
    required this.requestedByUserId,
    this.patientId,
    this.reason,
    this.decidedByUserId,
    this.decidedAt,
    this.decisionNote,
    this.hasBundle = false,
    this.createdAt,
    this.updatedAt,
    this.patientName,
    this.requestedByName,
    this.decidedByName,
  });

  final String id;

  /// `patient` or `organization`.
  final String scope;

  /// `requested`, `ready` or `rejected`.
  final String status;
  final String requestedByUserId;
  final String? patientId;
  final String? reason;
  final String? decidedByUserId;
  final DateTime? decidedAt;
  final String? decisionNote;
  final bool hasBundle;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Display names. The backend returns ids only, so live names are
  /// resolved by the screen (staff/patient lists); demo seed fills
  /// these directly. Null means "show the short id".
  final String? patientName;
  final String? requestedByName;
  final String? decidedByName;

  bool get isPatientScope => scope == 'patient';
  bool get isRequested => status == 'requested';
  bool get isReady => status == 'ready';
  bool get isRejected => status == 'rejected';

  DataExportRequest copyWith({
    String? status,
    String? decidedByUserId,
    DateTime? decidedAt,
    String? decisionNote,
    bool? hasBundle,
    DateTime? updatedAt,
    String? decidedByName,
  }) =>
      DataExportRequest(
        id: id,
        scope: scope,
        status: status ?? this.status,
        requestedByUserId: requestedByUserId,
        patientId: patientId,
        reason: reason,
        decidedByUserId: decidedByUserId ?? this.decidedByUserId,
        decidedAt: decidedAt ?? this.decidedAt,
        decisionNote: decisionNote ?? this.decisionNote,
        hasBundle: hasBundle ?? this.hasBundle,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        patientName: patientName,
        requestedByName: requestedByName,
        decidedByName: decidedByName ?? this.decidedByName,
      );
}

class ReportExportJob {
  const ReportExportJob({
    required this.id,
    required this.reportType,
    required this.format,
    required this.status,
    required this.requestedByUserId,
    this.facilityId,
    this.from,
    this.to,
    this.practitionerId,
    this.resultSizeBytes,
    this.rowCount,
    this.error,
    this.hasResult = false,
    this.createdAt,
    this.completedAt,
    this.requestedByName,
  });

  final String id;

  /// One of [exportReportTypes].
  final String reportType;

  /// `csv` or `json`.
  final String format;

  /// `pending`, `processing`, `completed` or `failed`.
  final String status;
  final String requestedByUserId;
  final String? facilityId;

  /// yyyy-MM-dd, facility-local, from the job params.
  final String? from;
  final String? to;
  final String? practitionerId;
  final int? resultSizeBytes;
  final int? rowCount;
  final String? error;
  final bool hasResult;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final String? requestedByName;

  bool get isPending => status == 'pending';
  bool get isProcessing => status == 'processing';
  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed';

  ReportExportJob copyWith({
    String? status,
    int? resultSizeBytes,
    int? rowCount,
    String? error,
    bool clearError = false,
    bool? hasResult,
    DateTime? completedAt,
  }) =>
      ReportExportJob(
        id: id,
        reportType: reportType,
        format: format,
        status: status ?? this.status,
        requestedByUserId: requestedByUserId,
        facilityId: facilityId,
        from: from,
        to: to,
        practitionerId: practitionerId,
        resultSizeBytes: resultSizeBytes ?? this.resultSizeBytes,
        rowCount: rowCount ?? this.rowCount,
        error: clearError ? null : (error ?? this.error),
        hasResult: hasResult ?? this.hasResult,
        createdAt: createdAt,
        completedAt: completedAt ?? this.completedAt,
        requestedByName: requestedByName,
      );
}

/// Downloaded export content, ready to save / share / copy.
class ExportDownload {
  const ExportDownload({
    required this.filename,
    required this.contentType,
    required this.content,
    this.rowCount,
  });

  final String filename;
  final String contentType;
  final String content;
  final int? rowCount;

  int get sizeBytes => utf8.encode(content).length;
}
