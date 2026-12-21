import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/export_models.dart';
import '../../core/models/models.dart' show Patient;
import '../../core/models/report_models.dart' show reportDate;
import '../../core/repositories/api_repositories.dart'
    show dateLabel, dateTimeLabel;
import '../../core/repositories/export_repository.dart';
import '../../core/repositories/facility_repository.dart'
    show DemoFacilityStructure;
import '../../core/repositories/repositories.dart' show DemoClinicData;
import '../../core/repositories/staff_repository.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart' show Facility, RoleAssignment;
import '../../core/share/share_copy_buttons.dart'
    show CopyTextFn, copyToClipboard;
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Shares a downloaded export as a real file. Injectable for tests.
typedef ExportShareFn = Future<void> Function(ExportDownload download);

/// Saves a downloaded export to device storage; true when saved,
/// false when the user cancelled. Injectable for tests.
typedef ExportSaveFn = Future<bool> Function(ExportDownload download);

Future<void> shareExportFile(ExportDownload download) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          Uint8List.fromList(utf8.encode(download.content)),
          name: download.filename,
          mimeType: download.contentType,
        ),
      ],
      fileNameOverrides: [download.filename],
      subject: download.filename,
    ),
  );
}

Future<bool> saveExportFile(ExportDownload download) async {
  final saved = await FilePicker.saveFile(
    fileName: download.filename,
    bytes: Uint8List.fromList(utf8.encode(download.content)),
    mimeType: download.contentType,
  );
  return saved != null;
}

/// Data export — the one owner place is More > Data export.
///
/// Mirrors the backend exactly: organization-wide `exports.manage`
/// only (owner / clinic administrator in the role map; a
/// facility-scoped grant gets its own honest state). Data export
/// requests are decided by a different user — your own request
/// shows the block, never an approve button — and clinical
/// content enters a patient bundle only when the approver holds
/// organization-wide `encounters.read`, which the approve dialog
/// states before confirming. Report exports cover the supported
/// types/formats; the audit type needs `audit.read` as well.
/// Completed/ready files open a download sheet: save to device,
/// share as a file, or copy the full content as the fallback.
///
/// Demo mode is a labelled local flow: the demo administrator can
/// request and decide other users' requests, and your own request
/// can only move through the clearly labelled simulated approval
/// by the Demo Owner (who has clinical access). Nothing leaves
/// the device.
class DataExportScreen extends StatefulWidget {
  const DataExportScreen({
    super.key,
    this.shareFn = shareExportFile,
    this.saveFn = saveExportFile,
    this.copyFn = copyToClipboard,
  });

  final ExportShareFn shareFn;
  final ExportSaveFn saveFn;
  final CopyTextFn copyFn;

  @override
  State<DataExportScreen> createState() => _DataExportScreenState();
}

class _DataExportScreenState extends State<DataExportScreen> {
  List<DataExportRequest> _requests = const [];
  List<ReportExportJob> _jobs = const [];
  bool _loading = true;
  bool _forbidden = false;
  bool _requestsFailed = false;
  bool _jobsFailed = false;
  final _busy = <String>{};

  /// User id -> display name (signed-in user, staff list, demo).
  final _actorLabels = <String, String>{};

  /// Patient id -> display name, resolved best-effort live.
  final _patientLabels = <String, String>{};

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  List<RoleAssignment> get _roles => _live
      ? (_data.session.user?.roles ?? const [])
      : [
          RoleAssignment(
            role: _shell.role.value.name,
            facilityId: null,
            // The demo administrator stands in for the clinic
            // administrator: exports.manage, no clinical access,
            // no audit access — same shape as the backend role.
            permissions: _shell.role.value == ClinicRole.administrator
                ? {'exports.manage'}
                : const {},
          ),
        ];

  bool get _allowed => canManageExports(_roles);

  /// Live user with only a facility-scoped exports grant.
  bool get _scopedOnly => _live && !_allowed && canOpenDataExport(_roles);

  String get _myId =>
      _live ? (_data.session.user?.userId ?? '') : demoExportSelfId;

  bool get _clinicalApprover => _live && approverIncludesClinical(_roles);

  bool _canAuditFor(String? facilityId) =>
      _live && canExportAuditReport(_roles, facilityId: facilityId);

  List<Facility> get _facilities =>
      _live ? _data.session.facilities : DemoFacilityStructure.facilities;

  String? _facilityName(String? facilityId) {
    if (facilityId == null) return 'all_facilities'.tr;
    for (final facility in _facilities) {
      if (facility.id == facilityId) return facility.name;
    }
    return null;
  }

  String _actorLabel(String? userId, {String? name}) {
    if (userId != null && userId == _myId) return 'you'.tr;
    if (name != null && name.isNotEmpty) return name;
    final known = userId == null ? null : _actorLabels[userId];
    if (known != null) return known;
    final short = (userId ?? '').length > 8
        ? (userId ?? '').substring(0, 8)
        : (userId ?? '');
    return 'export_user_id'.trParams({'id': short});
  }

  String? _patientLabel(DataExportRequest request) {
    if (!request.isPatientScope) return null;
    return request.patientName ??
        _patientLabels[request.patientId] ??
        request.patientId;
  }

  @override
  void initState() {
    super.initState();
    if (!_live) {
      _actorLabels[demoExportOwnerId] = demoExportOwnerName;
    } else {
      final user = _data.session.user;
      if (user != null) _actorLabels[user.userId] = user.displayName;
      _loadStaffNames();
    }
    _load();
  }

  /// Best-effort names from the staff list; only roles with
  /// organization-wide `users.manage` may read it, and a failure
  /// simply leaves short user ids.
  Future<void> _loadStaffNames() async {
    final user = _data.session.user;
    if (user == null || !user.hasPermission('users.manage')) return;
    try {
      final staff = await _data.repositories.staffList();
      if (!mounted) return;
      setState(() {
        for (final member in staff) {
          _actorLabels[member.userId] = member.displayName;
        }
      });
    } catch (_) {
      // Names are a nicety; the export lists still load.
    }
  }

  Future<void> _load() async {
    if (!_allowed) {
      setState(() => _loading = false);
      return;
    }
    if (!_live) {
      setState(() {
        _requests = DemoExports.instance.requests;
        _jobs = DemoExports.instance.jobs;
        _loading = false;
        _requestsFailed = false;
        _jobsFailed = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _forbidden = false;
      _requestsFailed = false;
      _jobsFailed = false;
    });
    var forbidden = false;
    Future<List<DataExportRequest>?> loadRequests() async {
      try {
        return await _data.repositories.dataExportRequests();
      } on ApiException catch (error) {
        if (error.statusCode == 403) forbidden = true;
        return null;
      } catch (_) {
        return null;
      }
    }

    Future<List<ReportExportJob>?> loadJobs() async {
      try {
        return await _data.repositories.reportExportJobs();
      } on ApiException catch (error) {
        if (error.statusCode == 403) forbidden = true;
        return null;
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait([loadRequests(), loadJobs()]);
    if (!mounted) return;
    final requests = results[0] as List<DataExportRequest>?;
    final jobs = results[1] as List<ReportExportJob>?;
    setState(() {
      _loading = false;
      _forbidden = forbidden;
      if (requests != null) _requests = requests;
      if (jobs != null) _jobs = jobs;
      _requestsFailed = requests == null && !forbidden;
      _jobsFailed = jobs == null && !forbidden;
    });
    if (requests != null) _resolvePatientNames(requests);
  }

  /// Patient names for patient-scope requests, best-effort and
  /// capped; failures leave the patient id on the card.
  Future<void> _resolvePatientNames(
    List<DataExportRequest> requests,
  ) async {
    final ids = <String>{
      for (final request in requests)
        if (request.isPatientScope &&
            request.patientId != null &&
            request.patientName == null &&
            !_patientLabels.containsKey(request.patientId))
          request.patientId!,
    }.take(10);
    for (final id in ids) {
      try {
        final patient = await _data.repositories.patientProfile(id);
        if (!mounted) return;
        setState(() => _patientLabels[id] = patient.name);
      } catch (_) {
        // Keep the id; the request itself is unaffected.
      }
    }
  }

  void _replaceRequest(DataExportRequest updated) {
    setState(() {
      _requests = [
        for (final request in _requests)
          if (request.id == updated.id) updated else request,
      ];
    });
  }

  void _replaceJob(ReportExportJob updated) {
    setState(() {
      _jobs = [
        for (final job in _jobs)
          if (job.id == updated.id) updated else job,
      ];
    });
  }

  Future<void> _runBusy(
    String id,
    Future<void> Function() work,
  ) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await work();
    } on ApiException catch (error) {
      showClinicSnack(error.message);
      // A decision race (already decided / self-approval) means
      // the list is stale; refresh it so the card tells the truth.
      if (error.code == 'data_export_decided' ||
          error.code == 'data_export_self_approval' ||
          error.code == 'data_export_not_ready' ||
          error.code == 'export_not_ready') {
        await _load();
      }
    } catch (_) {
      showClinicSnack('export_could_not_load'.tr);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  /* Actions ------------------------------------------------------- */

  Future<void> _newDataRequest() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DataRequestSheet(
        searchPatients: (query) => _live
            ? _data.repositories
                .searchPatients(query, facilityId: _data.facilityId)
            : Future.value(DemoClinicData.instance.search(query)),
        onSubmit: (scope, patient, reason) async {
          if (_live) {
            await _data.repositories.createDataExportRequest(
              scope: scope,
              patientId: patient?.id,
              reason: reason,
            );
          } else {
            DemoExports.instance.createDataExport(
              scope: scope,
              patientId: patient?.id,
              patientName: patient?.name,
              reason: reason,
            );
          }
        },
      ),
    );
    if (created != true || !mounted) return;
    await _load();
    showClinicSnack(
      _live ? 'export_request_sent'.tr : 'demo_export_request_sent'.tr,
    );
  }

  Future<void> _decide(DataExportRequest request, bool approve) async {
    final note = await showDialog<String?>(
      context: context,
      builder: (_) => _DecisionDialog(
        approve: approve,
        clinicalMessage: !approve
            ? null
            : !request.isPatientScope
                ? 'export_clinical_org'.tr
                : _clinicalApprover
                    ? 'export_clinical_included'.tr
                    : 'export_clinical_excluded'.tr,
      ),
    );
    // Null = dialog cancelled; empty string = decided, no note.
    if (note == null || !mounted) return;
    await _runBusy(request.id, () async {
      final updated = _live
          ? await _data.repositories.decideDataExportRequest(
              request.id,
              approve: approve,
              note: note,
            )
          : DemoExports.instance.decideDataExport(
              request.id,
              approve: approve,
              note: note,
            );
      if (!mounted) return;
      _replaceRequest(updated);
      showClinicSnack(
        approve
            ? (_live ? 'export_approved_msg'.tr : 'demo_export_approved_msg'.tr)
            : (_live
                ? 'export_rejected_msg'.tr
                : 'demo_export_rejected_msg'.tr),
      );
    });
  }

  /// Demo only: the labelled simulated approval of your own
  /// request by another user (the Demo Owner, who has clinical
  /// access, so a patient bundle includes clinical content).
  Future<void> _simulateApproval(DataExportRequest request) async {
    await _runBusy(request.id, () async {
      final updated = DemoExports.instance.decideDataExport(
        request.id,
        approve: true,
        approverId: demoExportOwnerId,
        approverName: demoExportOwnerName,
        approverHasClinical: true,
      );
      if (!mounted) return;
      _replaceRequest(updated);
      showClinicSnack('export_demo_simulated'.tr);
    });
  }

  Future<void> _newReportExport() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReportExportSheet(
        facilities: _facilities,
        initialFacilityId: _live ? _data.facilityId : 'demo-fac-main',
        canAuditFor: _canAuditFor,
        onSubmit: (reportType, format, facilityId, from, to) async {
          if (_live) {
            await _data.repositories.createReportExportJob(
              reportType: reportType,
              format: format,
              facilityId: facilityId,
              from: reportDate(from),
              to: reportDate(to),
            );
          } else {
            DemoExports.instance.createReportExport(
              reportType: reportType,
              format: format,
              facilityId: facilityId,
              from: reportDate(from),
              to: reportDate(to),
              canAudit: _canAuditFor(facilityId),
            );
          }
        },
      ),
    );
    if (created != true || !mounted) return;
    await _load();
    showClinicSnack(
      _live ? 'export_created_msg'.tr : 'demo_export_created_msg'.tr,
    );
  }

  Future<void> _process(ReportExportJob job) async {
    await _runBusy(job.id, () async {
      final updated = _live
          ? await _data.repositories.processReportExportJob(job.id)
          : DemoExports.instance.processReportExport(job.id);
      if (!mounted) return;
      _replaceJob(updated);
      showClinicSnack(
        updated.isFailed
            ? 'export_process_failed_msg'.tr
            : (_live
                ? 'export_processed_msg'.tr
                : 'demo_export_processed_msg'.tr),
      );
    });
  }

  Future<void> _downloadData(DataExportRequest request) async {
    // Busy covers the fetch only; holding it while the sheet is
    // open would leave a spinner running behind the sheet.
    ExportDownload? download;
    await _runBusy(request.id, () async {
      download = _live
          ? await _data.repositories.downloadDataExport(request.id)
          : DemoExports.instance.downloadDataExport(request.id);
    });
    if (!mounted || download == null) return;
    await _showDownload(download!);
  }

  Future<void> _downloadJob(ReportExportJob job) async {
    ExportDownload? download;
    await _runBusy(job.id, () async {
      download = _live
          ? await _data.repositories.downloadReportExport(job.id)
          : DemoExports.instance.downloadReportExport(job.id);
    });
    if (!mounted || download == null) return;
    await _showDownload(download!);
  }

  Future<void> _showDownload(ExportDownload download) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DownloadSheet(
        download: download,
        demo: !_live,
        shareFn: widget.shareFn,
        saveFn: widget.saveFn,
        copyFn: widget.copyFn,
      ),
    );
  }

  /* Build --------------------------------------------------------- */

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'data_export'.tr,
      subtitle: _live ? 'data_export_sub'.tr : 'demo_data_export_sub'.tr,
      children: [
        if (!_live || _allowed) ...[
          Row(
            children: [
              if (!_live)
                StatusChip(
                  label: 'demo_data'.tr,
                  icon: Icons.science_rounded,
                  color: ClinicColors.amber,
                  soft: ClinicColors.amberSoft,
                )
              else
                const Spacer(),
              const Spacer(),
              if (_live && _allowed)
                IconButton(
                  tooltip: 'export_refresh'.tr,
                  onPressed: _loading ? null : _load,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: ClinicColors.ink,
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
        ],
        if (!_allowed || _forbidden)
          StateView(
            icon: Icons.lock_rounded,
            title: 'export_no_access'.tr,
            message: _scopedOnly && !_forbidden
                ? 'export_scoped_sub'.tr
                : 'export_no_access_sub'.tr,
          )
        else if (_loading)
          const LoadingView()
        else ...[
          SectionHeader(
            title: 'export_requests_title'.tr,
            subtitle: 'export_requests_sub'.tr,
            actionLabel: 'export_new_request'.tr,
            onAction: _newDataRequest,
          ),
          const SizedBox(height: Space.md),
          if (_requestsFailed)
            _SectionError(onRetry: _load)
          else if (_requests.isEmpty)
            _EmptyCard(
              icon: Icons.outbox_rounded,
              title: 'export_no_requests'.tr,
              message: 'export_no_requests_sub'.tr,
            )
          else
            for (final request in _requests) ...[
              _requestCard(request),
              const SizedBox(height: Space.md),
            ],
          const SizedBox(height: Space.lg),
          SectionHeader(
            title: 'export_reports_title'.tr,
            subtitle: 'export_reports_sub'.tr,
            actionLabel: 'export_new_report'.tr,
            onAction: _newReportExport,
          ),
          const SizedBox(height: Space.md),
          if (_jobsFailed)
            _SectionError(onRetry: _load)
          else if (_jobs.isEmpty)
            _EmptyCard(
              icon: Icons.description_outlined,
              title: 'export_no_reports'.tr,
              message: 'export_no_reports_sub'.tr,
            )
          else
            for (final job in _jobs) ...[
              _jobCard(job),
              const SizedBox(height: Space.md),
            ],
        ],
      ],
    );
  }

  Widget _requestCard(DataExportRequest request) {
    final mine = request.requestedByUserId == _myId;
    final busy = _busy.contains(request.id);
    final patient = _patientLabel(request);
    final meta = [
      'export_requested_by'.trParams({
        'name': _actorLabel(
          request.requestedByUserId,
          name: request.requestedByName,
        ),
      }),
      if (request.createdAt != null) dateTimeLabel(request.createdAt),
    ].join(' · ');
    final decided = request.decidedByUserId == null
        ? null
        : [
            (request.isRejected ? 'export_rejected_by' : 'export_approved_by')
                .trParams({
              'name': _actorLabel(
                request.decidedByUserId,
                name: request.decidedByName,
              ),
            }),
            if (request.decidedAt != null) dateTimeLabel(request.decidedAt),
          ].join(' · ');
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.isPatientScope
                          ? 'export_scope_patient'.tr
                          : 'export_scope_organization'.tr,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    if (patient != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        patient,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: ClinicColors.slate,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              _statusChip(request.status),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(
            meta,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: ClinicColors.slate,
              height: 1.35,
            ),
          ),
          if (request.reason != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              request.reason!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: ClinicColors.ink,
                height: 1.35,
              ),
            ),
          ],
          if (decided != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              decided,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: ClinicColors.slate,
                height: 1.35,
              ),
            ),
          ],
          if (request.decisionNote != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              request.decisionNote!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: ClinicColors.slate,
                height: 1.35,
              ),
            ),
          ],
          if (request.isRequested && mine) ...[
            const SizedBox(height: Space.md),
            _NoteRow(
              icon: Icons.lock_outline_rounded,
              text: 'export_self_blocked'.tr,
            ),
            if (!_live) ...[
              const SizedBox(height: Space.md),
              OutlinedButton.icon(
                onPressed: busy ? null : () => _simulateApproval(request),
                icon: const Icon(Icons.science_rounded, size: 18),
                label: Text(
                  'export_demo_simulate'.tr,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ] else if (request.isRequested) ...[
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ? null : () => _decide(request, true),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text('export_approve'.tr),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _decide(request, false),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: Text('export_reject'.tr),
                  ),
                ),
              ],
            ),
          ] else if (request.isReady) ...[
            const SizedBox(height: Space.md),
            FilledButton.icon(
              onPressed: busy ? null : () => _downloadData(request),
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text('export_download'.tr),
            ),
          ],
        ],
      ),
    );
  }

  Widget _jobCard(ReportExportJob job) {
    final busy = _busy.contains(job.id);
    final facility = _facilityName(job.facilityId);
    final range = [
      if (job.from != null) dateLabel(DateTime.tryParse(job.from!)),
      if (job.to != null) dateLabel(DateTime.tryParse(job.to!)),
    ].where((part) => part.isNotEmpty).join(' – ');
    final meta = [
      job.format.toUpperCase(),
      if (range.isNotEmpty) range,
      if (facility != null) facility,
    ].join(' · ');
    final detail = [
      'export_requested_by'.trParams({
        'name': _actorLabel(job.requestedByUserId, name: job.requestedByName),
      }),
      if (job.createdAt != null) dateTimeLabel(job.createdAt),
      if (job.isCompleted && job.rowCount != null)
        'export_rows_size'.trParams({
          'rows': '${job.rowCount}',
          'size': _sizeLabel(job.resultSizeBytes),
        })
      else if (job.isCompleted && job.resultSizeBytes != null)
        _sizeLabel(job.resultSizeBytes),
    ].join(' · ');
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _reportTypeLabel(job.reportType),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ClinicColors.slate,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              _statusChip(job.status),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(
            detail,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: ClinicColors.slate,
              height: 1.35,
            ),
          ),
          if (job.isFailed && job.error != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              job.error!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ClinicColors.red,
                height: 1.35,
              ),
            ),
          ],
          if (job.isProcessing) ...[
            const SizedBox(height: Space.md),
            _NoteRow(
              icon: Icons.hourglass_top_rounded,
              text: 'export_processing_note'.tr,
            ),
          ] else if (job.isPending || job.isFailed) ...[
            const SizedBox(height: Space.md),
            FilledButton.icon(
              onPressed: busy ? null : () => _process(job),
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(
                job.isFailed ? 'retry'.tr : 'export_process'.tr,
              ),
            ),
          ] else if (job.isCompleted) ...[
            const SizedBox(height: Space.md),
            FilledButton.icon(
              onPressed: busy ? null : () => _downloadJob(job),
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text('export_download'.tr),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final (label, icon, color, soft) = switch (status) {
      'requested' => (
          'requested'.tr,
          Icons.schedule_rounded,
          ClinicColors.amber,
          ClinicColors.amberSoft,
        ),
      'ready' => (
          'export_status_ready'.tr,
          Icons.task_alt_rounded,
          ClinicColors.green,
          ClinicColors.greenSoft,
        ),
      'rejected' => (
          'export_status_rejected'.tr,
          Icons.cancel_rounded,
          ClinicColors.red,
          ClinicColors.redSoft,
        ),
      'pending' => (
          'export_status_pending'.tr,
          Icons.schedule_rounded,
          ClinicColors.blue,
          ClinicColors.blueSoft,
        ),
      'processing' => (
          'export_status_processing'.tr,
          Icons.hourglass_top_rounded,
          ClinicColors.violet,
          ClinicColors.violetSoft,
        ),
      'completed' => (
          'completed'.tr,
          Icons.task_alt_rounded,
          ClinicColors.green,
          ClinicColors.greenSoft,
        ),
      'failed' => (
          'export_status_failed'.tr,
          Icons.error_outline_rounded,
          ClinicColors.red,
          ClinicColors.redSoft,
        ),
      _ => (
          status,
          Icons.info_outline_rounded,
          ClinicColors.slate,
          ClinicColors.surface,
        ),
    };
    return StatusChip(label: label, icon: icon, color: color, soft: soft);
  }

  String _reportTypeLabel(String reportType) {
    final key = 'export_type_$reportType';
    final label = key.tr;
    return label == key ? reportType : label;
  }

  String _sizeLabel(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: ClinicColors.amberSoft,
        borderRadius: BorderRadius.circular(Radii.inner),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: ClinicColors.amber),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ClinicColors.ink,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 24, color: ClinicColors.tealDark),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: ClinicColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 13,
                    color: ClinicColors.slate,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionError extends StatelessWidget {
  const _SectionError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 22,
            color: ClinicColors.red,
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              'export_section_failed'.tr,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: ClinicColors.ink,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text('retry'.tr)),
        ],
      ),
    );
  }
}

/* Sheets ------------------------------------------------------------ */

class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Space.page,
          Space.lg,
          Space.page,
          Space.lg + bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: Space.lg),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _DataRequestSheet extends StatefulWidget {
  const _DataRequestSheet({
    required this.searchPatients,
    required this.onSubmit,
  });

  final Future<List<Patient>> Function(String query) searchPatients;
  final Future<void> Function(String scope, Patient? patient, String? reason)
      onSubmit;

  @override
  State<_DataRequestSheet> createState() => _DataRequestSheetState();
}

class _DataRequestSheetState extends State<_DataRequestSheet> {
  String _scope = 'patient';
  Patient? _patient;
  List<Patient> _results = const [];
  bool _searching = false;
  bool _searched = false;
  bool _submitting = false;
  String? _error;
  int _searchSeq = 0;
  Timer? _debounce;
  final _searchController = TextEditingController();
  final _reasonController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final seq = ++_searchSeq;
    setState(() => _searching = true);
    try {
      final results = await widget.searchPatients(query);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = results;
        _searching = false;
        _searched = true;
      });
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = const [];
        _searching = false;
        _searched = true;
      });
    }
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _search(query),
    );
  }

  Future<void> _submit() async {
    if (_scope == 'patient' && _patient == null) {
      setState(() => _error = 'export_patient_required'.tr);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        _scope,
        _patient,
        _reasonController.text.trim().isEmpty
            ? null
            : _reasonController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'export_could_not_load'.tr;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'export_new_request'.tr,
      children: [
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: Text('export_scope_patient'.tr),
                selected: _scope == 'patient',
                showCheckmark: false,
                onSelected: (_) => setState(() => _scope = 'patient'),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: ChoiceChip(
                label: Text('export_scope_organization'.tr),
                selected: _scope == 'organization',
                showCheckmark: false,
                onSelected: (_) => setState(() => _scope = 'organization'),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        if (_scope == 'patient') ...[
          Text(
            'export_pick_patient'.tr,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ClinicColors.ink,
            ),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _searchController,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: 'search_patients'.tr,
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: Space.sm),
          if (_searching)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.md),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_searched && _results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Text(
                'export_no_patients'.tr,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: ClinicColors.slate,
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final patient in _results)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _patient?.id == patient.id
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: _patient?.id == patient.id
                            ? ClinicColors.tealDark
                            : ClinicColors.slate,
                      ),
                      title: Text(
                        patient.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: ClinicColors.ink,
                        ),
                      ),
                      subtitle: Text(
                        '${patient.patientNumber} · ${patient.phone}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => setState(() {
                        _patient = patient;
                        _error = null;
                      }),
                    ),
                ],
              ),
            ),
        ] else
          _NoteRow(
            icon: Icons.info_outline_rounded,
            text: 'export_scope_org_sub'.tr,
          ),
        const SizedBox(height: Space.lg),
        TextField(
          controller: _reasonController,
          maxLength: 500,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: 'reason_optional'.tr,
            hintText: 'export_reason_hint'.tr,
          ),
        ),
        const SizedBox(height: Space.sm),
        _NoteRow(
          icon: Icons.lock_outline_rounded,
          text: 'export_approval_rule'.tr,
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _error!,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: ClinicColors.red,
            ),
          ),
        ],
        const SizedBox(height: Space.lg),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text('export_request_button'.tr),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton(
          onPressed:
              _submitting ? null : () => Navigator.of(context).pop(false),
          child: Text('cancel'.tr),
        ),
      ],
    );
  }
}

class _ReportExportSheet extends StatefulWidget {
  const _ReportExportSheet({
    required this.facilities,
    required this.initialFacilityId,
    required this.canAuditFor,
    required this.onSubmit,
  });

  final List<Facility> facilities;
  final String? initialFacilityId;
  final bool Function(String? facilityId) canAuditFor;
  final Future<void> Function(
    String reportType,
    String format,
    String? facilityId,
    DateTime from,
    DateTime to,
  ) onSubmit;

  @override
  State<_ReportExportSheet> createState() => _ReportExportSheetState();
}

class _ReportExportSheetState extends State<_ReportExportSheet> {
  String _reportType = 'revenue';
  String _format = 'csv';
  String? _facilityId;
  late DateTime _from;
  late DateTime _to;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _facilityId = widget.initialFacilityId;
    final now = DateTime.now();
    _to = DateTime(now.year, now.month, now.day);
    _from = _to.subtract(const Duration(days: 6));
  }

  bool get _auditAllowed => widget.canAuditFor(_facilityId);

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(start: _from, end: _to),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _from = DateTime(picked.start.year, picked.start.month, picked.start.day);
      _to = DateTime(picked.end.year, picked.end.month, picked.end.day);
    });
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_reportType, _format, _facilityId, _from, _to);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'export_could_not_load'.tr;
      });
    }
  }

  String _typeLabel(String reportType) {
    final key = 'export_type_$reportType';
    final label = key.tr;
    return label == key ? reportType : label;
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'export_new_report'.tr,
      children: [
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final type in exportReportTypes)
              ChoiceChip(
                label: Text(_typeLabel(type)),
                selected: _reportType == type,
                showCheckmark: false,
                // The audit type needs audit.read on top of
                // exports.manage; without it the chip is disabled,
                // never a silent 403 after submit.
                onSelected: type == 'audit' && !_auditAllowed
                    ? null
                    : (_) => setState(() => _reportType = type),
              ),
          ],
        ),
        if (!_auditAllowed) ...[
          const SizedBox(height: Space.md),
          _NoteRow(
            icon: Icons.lock_outline_rounded,
            text: 'export_audit_needs_access'.tr,
          ),
        ],
        const SizedBox(height: Space.lg),
        Text(
          'export_format'.tr,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: ClinicColors.ink,
          ),
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: const Text('CSV'),
                selected: _format == 'csv',
                showCheckmark: false,
                onSelected: (_) => setState(() => _format = 'csv'),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: ChoiceChip(
                label: const Text('JSON'),
                selected: _format == 'json',
                showCheckmark: false,
                onSelected: (_) => setState(() => _format = 'json'),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        DropdownButtonFormField<String?>(
          initialValue: _facilityId,
          decoration: InputDecoration(labelText: 'facility'.tr),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text('all_facilities'.tr),
            ),
            for (final facility in widget.facilities)
              DropdownMenuItem<String?>(
                value: facility.id,
                child: Text(
                  facility.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) => setState(() {
            _facilityId = value;
            if (_reportType == 'audit' && !_auditAllowed) {
              _reportType = 'revenue';
            }
          }),
        ),
        const SizedBox(height: Space.lg),
        Text(
          'export_date_range'.tr,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: ClinicColors.ink,
          ),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          onPressed: _pickDates,
          icon: const Icon(Icons.calendar_month_rounded, size: 18),
          label: Text(
            '${dateLabel(_from)} – ${dateLabel(_to)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _error!,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: ClinicColors.red,
            ),
          ),
        ],
        const SizedBox(height: Space.lg),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text('export_create_button'.tr),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton(
          onPressed:
              _submitting ? null : () => Navigator.of(context).pop(false),
          child: Text('cancel'.tr),
        ),
      ],
    );
  }
}

/// Approve/reject confirmation. Returns the note (possibly empty)
/// when confirmed, null when cancelled.
class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({required this.approve, this.clinicalMessage});

  final bool approve;
  final String? clinicalMessage;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  final _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.approve ? 'export_approve_title'.tr : 'export_reject_title'.tr,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.clinicalMessage != null) ...[
              _NoteRow(
                icon: Icons.medical_information_outlined,
                text: widget.clinicalMessage!,
              ),
              const SizedBox(height: Space.lg),
            ],
            TextField(
              controller: _noteController,
              maxLength: 500,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'export_note_optional'.tr,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_noteController.text.trim()),
          child: Text(
            widget.approve ? 'export_approve'.tr : 'export_reject'.tr,
          ),
        ),
      ],
    );
  }
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({
    required this.download,
    required this.demo,
    required this.shareFn,
    required this.saveFn,
    required this.copyFn,
  });

  final ExportDownload download;
  final bool demo;
  final ExportShareFn shareFn;
  final ExportSaveFn saveFn;
  final CopyTextFn copyFn;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  bool _busy = false;

  String get _preview {
    final content = widget.download.content;
    return content.length <= 2000 ? content : content.substring(0, 2000);
  }

  bool get _truncated => widget.download.content.length > 2000;

  String get _sizeLabel {
    final bytes = widget.download.sizeBytes;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final saved = await widget.saveFn(widget.download);
      if (saved) showClinicSnack('export_saved'.tr);
    } catch (_) {
      showClinicSnack('export_save_failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.shareFn(widget.download);
    } catch (_) {
      // No share sheet (or it failed): point at the Copy fallback
      // instead of pretending anything was shared.
      showClinicSnack('share_unavailable'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.copyFn(widget.download.content);
      showClinicSnack('copied'.tr);
    } catch (_) {
      showClinicSnack('share_unavailable'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final download = widget.download;
    return _SheetShell(
      title: 'export_download'.tr,
      children: [
        if (widget.demo) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: StatusChip(
              label: 'demo_data'.tr,
              icon: Icons.science_rounded,
              color: ClinicColors.amber,
              soft: ClinicColors.amberSoft,
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        Text(
          download.filename,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: ClinicColors.ink,
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          [
            download.contentType,
            _sizeLabel,
            if (download.rowCount != null)
              'export_rows_size'.trParams({
                'rows': '${download.rowCount}',
                'size': _sizeLabel,
              }),
          ].join(' · '),
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: ClinicColors.slate,
          ),
        ),
        const SizedBox(height: Space.md),
        _NoteRow(
          icon: Icons.lock_outline_rounded,
          text: 'export_sensitive_note'.tr,
        ),
        const SizedBox(height: Space.md),
        Container(
          constraints: const BoxConstraints(maxHeight: 220),
          padding: const EdgeInsets.all(Space.md),
          decoration: BoxDecoration(
            color: ClinicColors.surface,
            borderRadius: BorderRadius.circular(Radii.inner),
            border: Border.all(color: ClinicColors.cardBorder),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              _preview,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                color: ClinicColors.ink,
                height: 1.4,
              ),
            ),
          ),
        ),
        if (_truncated) ...[
          const SizedBox(height: Space.sm),
          Text(
            'export_preview_note'.tr,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: ClinicColors.slate,
            ),
          ),
        ],
        const SizedBox(height: Space.lg),
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_alt_rounded, size: 18),
          label: Text('export_save_file'.tr),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _share,
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text(
                  'share'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _copy,
                icon: const Icon(Icons.content_copy_rounded, size: 18),
                label: Text(
                  'copy'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
