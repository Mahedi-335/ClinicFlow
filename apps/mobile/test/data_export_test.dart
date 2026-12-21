import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/export_models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/export_repository.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/core/share/share_copy_buttons.dart' show CopyTextFn;
import 'package:clinicflow/core/widgets/widgets.dart' show PremiumCard;
import 'package:clinicflow/features/more/data_export_screen.dart';
import 'package:clinicflow/features/more/more_screens.dart' show MoreScreen;
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Live export backend double: mirrors the data-export and
/// report-export routes (different-user decision, ready/completed
/// download, process) plus the staff/patient reads used for names.
MockClient _liveClient({
  List<http.Request>? requests,
  bool forbidden = false,
  bool requestsFail = false,
  bool empty = false,
}) {
  final dataExports = <Map<String, dynamic>>[
    {
      'id': 'dx-other',
      'organizationId': 'org-1',
      'patientId': 'patient-1',
      'scope': 'patient',
      'status': 'requested',
      'reason': 'Referral copy',
      'requestedByUserId': 'user-admin-1',
      'decidedByUserId': null,
      'decidedAt': null,
      'decisionNote': null,
      'hasBundle': false,
      'createdAt': '2026-12-20T08:00:00.000Z',
      'updatedAt': '2026-12-20T08:00:00.000Z',
    },
    {
      'id': 'dx-mine',
      'organizationId': 'org-1',
      'patientId': null,
      'scope': 'organization',
      'status': 'requested',
      'reason': 'Monthly summary',
      'requestedByUserId': 'u-self',
      'decidedByUserId': null,
      'decidedAt': null,
      'decisionNote': null,
      'hasBundle': false,
      'createdAt': '2026-12-20T07:00:00.000Z',
      'updatedAt': '2026-12-20T07:00:00.000Z',
    },
    {
      'id': 'dx-ready',
      'organizationId': 'org-1',
      'patientId': 'patient-1',
      'scope': 'patient',
      'status': 'ready',
      'reason': null,
      'requestedByUserId': 'u-self',
      'decidedByUserId': 'user-admin-1',
      'decidedAt': '2026-12-19T09:00:00.000Z',
      'decisionNote': 'Verified',
      'hasBundle': true,
      'createdAt': '2026-12-19T08:00:00.000Z',
      'updatedAt': '2026-12-19T09:00:00.000Z',
    },
  ];
  final jobs = <Map<String, dynamic>>[
    {
      'id': 'job-pending',
      'organizationId': 'org-1',
      'facilityId': 'fac-1',
      'requestedByUserId': 'u-self',
      'reportType': 'revenue',
      'format': 'csv',
      'params': {
        'from': '2026-12-14',
        'to': '2026-12-20',
        'facilityId': 'fac-1',
      },
      'status': 'pending',
      'hasResult': false,
      'resultSizeBytes': null,
      'rowCount': null,
      'error': null,
      'createdAt': '2026-12-20T08:30:00.000Z',
      'completedAt': null,
    },
    {
      'id': 'job-done',
      'organizationId': 'org-1',
      'facilityId': null,
      'requestedByUserId': 'user-admin-1',
      'reportType': 'workload',
      'format': 'json',
      'params': {
        'from': '2026-12-07',
        'to': '2026-12-13',
        'facilityId': null,
      },
      'status': 'completed',
      'hasResult': true,
      'resultSizeBytes': 42,
      'rowCount': 2,
      'error': null,
      'createdAt': '2026-12-19T08:30:00.000Z',
      'completedAt': '2026-12-19T08:31:00.000Z',
    },
  ];

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  return MockClient((request) async {
    requests?.add(request);
    final path = request.url.path;
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;

    if (path == '/api/v1/data-exports' && request.method == 'GET') {
      if (forbidden) {
        return json(
          {'message': 'missing permission: one of exports.manage'},
          403,
        );
      }
      if (requestsFail) return json({'message': 'server error'}, 500);
      final items = empty ? const [] : dataExports;
      return json({'items': items, 'total': items.length});
    }
    if (path == '/api/v1/data-exports' && request.method == 'POST') {
      final created = <String, dynamic>{
        'id': 'dx-new',
        'organizationId': 'org-1',
        'patientId': body['patientId'],
        'scope': body['scope'],
        'status': 'requested',
        'reason': body['reason'],
        'requestedByUserId': 'u-self',
        'decidedByUserId': null,
        'decidedAt': null,
        'decisionNote': null,
        'hasBundle': false,
        'createdAt': '2026-12-20T10:00:00.000Z',
        'updatedAt': '2026-12-20T10:00:00.000Z',
      };
      dataExports.insert(0, created);
      return json(created, 201);
    }
    final decide = RegExp(r'^/api/v1/data-exports/([^/]+)/(approve|reject)$')
        .firstMatch(path);
    if (decide != null && request.method == 'POST') {
      final item = dataExports.firstWhere((e) => e['id'] == decide.group(1));
      if (item['requestedByUserId'] == 'u-self') {
        return json(
          {
            'message': 'the requester cannot approve their own data export',
            'code': 'data_export_self_approval',
          },
          403,
        );
      }
      item['status'] = decide.group(2) == 'approve' ? 'ready' : 'rejected';
      item['decidedByUserId'] = 'u-self';
      item['decidedAt'] = '2026-12-20T11:00:00.000Z';
      item['decisionNote'] = body['note'];
      item['hasBundle'] = decide.group(2) == 'approve';
      return json(item);
    }
    final dataDownload =
        RegExp(r'^/api/v1/data-exports/([^/]+)/download$').firstMatch(path);
    if (dataDownload != null && request.method == 'GET') {
      return json({
        ...dataExports.firstWhere((e) => e['id'] == dataDownload.group(1)),
        'bundle': {
          'scope': 'patient',
          'clinicalContentIncluded': true,
          'patient': {'id': 'patient-1', 'fullName': 'Live Patient'},
        },
      });
    }
    if (path == '/api/v1/reports/exports' && request.method == 'GET') {
      if (forbidden) {
        return json(
          {'message': 'missing permission: one of exports.manage'},
          403,
        );
      }
      final items = empty ? const [] : jobs;
      return json({'items': items, 'total': items.length});
    }
    if (path == '/api/v1/reports/exports' && request.method == 'POST') {
      final created = <String, dynamic>{
        'id': 'job-new',
        'organizationId': 'org-1',
        'facilityId': body['facilityId'],
        'requestedByUserId': 'u-self',
        'reportType': body['reportType'],
        'format': body['format'],
        'params': {
          'from': body['from'],
          'to': body['to'],
          'facilityId': body['facilityId'],
        },
        'status': 'pending',
        'hasResult': false,
        'resultSizeBytes': null,
        'rowCount': null,
        'error': null,
        'createdAt': '2026-12-20T10:00:00.000Z',
        'completedAt': null,
      };
      jobs.insert(0, created);
      return json(created, 201);
    }
    final process =
        RegExp(r'^/api/v1/reports/exports/([^/]+)/process$').firstMatch(path);
    if (process != null && request.method == 'POST') {
      final item = jobs.firstWhere((e) => e['id'] == process.group(1));
      item['status'] = 'completed';
      item['hasResult'] = true;
      item['rowCount'] = 2;
      item['resultSizeBytes'] = 30;
      item['completedAt'] = '2026-12-20T11:00:00.000Z';
      return json(item);
    }
    if (path == '/api/v1/reports/exports/job-done/download' ||
        path == '/api/v1/reports/exports/job-pending/download') {
      final id = path.split('/')[4];
      return json({
        'id': id,
        'filename': 'clinicflow-revenue-2026-12-14-2026-12-20.csv',
        'contentType': 'text/csv',
        'sizeBytes': 30,
        'rowCount': 2,
        'content': 'date,netMinor\n2026-12-20,1185000\n',
      });
    }
    if (path == '/api/v1/users' && request.method == 'GET') {
      return json({
        'items': [
          {
            'membershipId': 'm-admin',
            'userId': 'user-admin-1',
            'displayName': 'Live Administrator',
            'email': 'admin@clinic.test',
            'status': 'active',
            'roles': [
              {'role': 'clinic_administrator', 'facilityId': null},
            ],
          },
        ],
      });
    }
    if (path == '/api/v1/patients' && request.method == 'GET') {
      return json({
        'items': [
          {
            'id': 'patient-1',
            'patientNumber': 'P-000001',
            'fullName': 'Live Patient',
            'phone': '01712-000000',
            'sex': 'female',
          },
        ],
        'total': 1,
      });
    }
    if (path == '/api/v1/patients/patient-1' && request.method == 'GET') {
      return json({
        'id': 'patient-1',
        'patientNumber': 'P-000001',
        'fullName': 'Live Patient',
        'phone': '01712-000000',
        'sex': 'female',
      });
    }
    return json({'message': 'not found'}, 404);
  });
}

ApiRepositories _repos(MockClient client) => ApiRepositories(
      ClinicFlowApiClient(
        config: const ApiConfig(
          baseUrl: 'http://192.168.1.10:3000',
          demoMode: false,
        ),
        client: client,
        sleeper: (_) async {},
      ),
    );

void _liveSession({
  required Set<String> permissions,
  String? grantFacilityId,
  List<http.Request>? requests,
  bool forbidden = false,
  bool requestsFail = false,
  bool empty = false,
}) {
  final session = SessionController(
    config: const ApiConfig(
      baseUrl: 'http://192.168.1.10:3000',
      demoMode: false,
    ),
    store: MemoryKeyValueStore(),
    httpClient: _liveClient(
      requests: requests,
      forbidden: forbidden,
      requestsFail: requestsFail,
      empty: empty,
    ),
  )
    ..user = SessionUser(
      userId: 'u-self',
      email: 'owner@clinic.test',
      displayName: 'Live Owner',
      organizationId: 'org-1',
      membershipId: 'm-self',
      roles: [
        RoleAssignment(
          role: 'organization_owner',
          facilityId: grantFacilityId,
          permissions: permissions,
        ),
      ],
    )
    ..facilities = const [
      Facility(id: 'fac-1', name: 'Main Chamber'),
      Facility(id: 'fac-2', name: 'North Branch'),
    ]
    ..facilityId = 'fac-1';
  Get.put(session, permanent: true);
  Get.put(ClinicData(session), permanent: true);
  Get.put(ShellController());
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Locale locale = const Locale('en', 'US'),
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GetMaterialApp(
      translations: ClinicTranslations(),
      locale: locale,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

/// Snackbars cover bottom buttons; drain them before tapping.
Future<void> _drainSnack(WidgetTester tester) async {
  for (var round = 0; round < 2; round++) {
    await tester.pump(const Duration(seconds: 4));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

RoleAssignment _grant(Set<String> permissions, [String? facilityId]) =>
    RoleAssignment(
      role: 'test',
      facilityId: facilityId,
      permissions: permissions,
    );

void main() {
  setUp(() {
    Get.reset();
    DemoExports.instance.reset();
  });
  tearDown(() => Get.reset());

  group('export mapping', () {
    test('data export and report job shapes parse', () {
      final request = dataExportFromJson(const {
        'id': 'dx-1',
        'scope': 'patient',
        'status': 'ready',
        'patientId': 'patient-1',
        'reason': 'Referral',
        'requestedByUserId': 'user-1',
        'decidedByUserId': 'user-2',
        'decidedAt': '2026-12-20T10:00:00.000Z',
        'decisionNote': 'Verified',
        'hasBundle': true,
        'createdAt': '2026-12-20T08:00:00.000Z',
      });
      expect(request.isPatientScope, isTrue);
      expect(request.isReady, isTrue);
      expect(request.hasBundle, isTrue);
      expect(request.decidedAt, DateTime.utc(2026, 12, 20, 10));

      final job = reportExportFromJson(const {
        'id': 'job-1',
        'reportType': 'revenue',
        'format': 'csv',
        'status': 'completed',
        'requestedByUserId': 'user-1',
        'facilityId': 'fac-1',
        'params': {'from': '2026-12-14', 'to': '2026-12-20'},
        'resultSizeBytes': 1234,
        'rowCount': 7,
        'hasResult': true,
      });
      expect(job.isCompleted, isTrue);
      expect(job.from, '2026-12-14');
      expect(job.rowCount, 7);
      expect(exportReportTypes, contains('audit'));
    });
  });

  group('permission mirror', () {
    test('only organization-wide exports.manage manages exports', () {
      final orgWide = [
        _grant({'exports.manage', 'encounters.read', 'audit.read'}),
      ];
      expect(canOpenDataExport(orgWide), isTrue);
      expect(canManageExports(orgWide), isTrue);
      expect(approverIncludesClinical(orgWide), isTrue);
      expect(canExportAuditReport(orgWide), isTrue);
      expect(canExportAuditReport(orgWide, facilityId: 'fac-1'), isTrue);

      // Facility-scoped grants never satisfy the facility-less
      // routes, including the clinical check at approval.
      final scoped = [
        _grant({'exports.manage', 'encounters.read', 'audit.read'}, 'fac-1'),
      ];
      expect(canOpenDataExport(scoped), isTrue);
      expect(canManageExports(scoped), isFalse);
      expect(approverIncludesClinical(scoped), isFalse);
      expect(canExportAuditReport(scoped), isFalse);
      expect(canExportAuditReport(scoped, facilityId: 'fac-1'), isTrue);
      expect(canExportAuditReport(scoped, facilityId: 'fac-2'), isFalse);

      // Clinic administrator shape: exports without clinical/audit.
      final admin = [
        _grant({'exports.manage', 'reports.read', 'users.manage'}),
      ];
      expect(canManageExports(admin), isTrue);
      expect(approverIncludesClinical(admin), isFalse);
      expect(canExportAuditReport(admin, facilityId: 'fac-1'), isFalse);

      final none = [
        _grant({'reports.read'}),
      ];
      expect(canOpenDataExport(none), isFalse);
      expect(canManageExports(none), isFalse);
    });
  });

  group('export repository', () {
    test('data export create, decide and download hit backend routes',
        () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final created = await repos.createDataExportRequest(
        scope: 'patient',
        patientId: 'patient-1',
        reason: '  Referral copy  ',
      );
      expect(created.status, 'requested');
      expect(requests.last.url.path, '/api/v1/data-exports');
      expect(jsonDecode(requests.last.body), {
        'scope': 'patient',
        'patientId': 'patient-1',
        'reason': 'Referral copy',
      });

      final decided = await repos.decideDataExportRequest(
        'dx-other',
        approve: true,
        note: 'Verified',
      );
      expect(decided.isReady, isTrue);
      expect(
        requests.last.url.path,
        '/api/v1/data-exports/dx-other/approve',
      );
      expect(jsonDecode(requests.last.body), {'note': 'Verified'});

      final download = await repos.downloadDataExport('dx-ready');
      expect(download.filename, 'clinicflow-patient-export-dx-ready.json');
      expect(download.contentType, 'application/json');
      expect(download.content, contains('"clinicalContentIncluded": true'));
      expect(
        requests.last.url.path,
        '/api/v1/data-exports/dx-ready/download',
      );

      final list = await repos.dataExportRequests();
      expect(list.length, 4);
    });

    test('report export create, process and download hit backend routes',
        () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final created = await repos.createReportExportJob(
        reportType: 'audit',
        format: 'json',
        facilityId: 'fac-1',
        from: '2026-12-14',
        to: '2026-12-20',
      );
      expect(created.isPending, isTrue);
      expect(requests.last.url.path, '/api/v1/reports/exports');
      expect(jsonDecode(requests.last.body), {
        'reportType': 'audit',
        'format': 'json',
        'facilityId': 'fac-1',
        'from': '2026-12-14',
        'to': '2026-12-20',
      });

      final processed = await repos.processReportExportJob('job-pending');
      expect(processed.isCompleted, isTrue);
      expect(
        requests.last.url.path,
        '/api/v1/reports/exports/job-pending/process',
      );

      final download = await repos.downloadReportExport('job-done');
      expect(download.filename, endsWith('.csv'));
      expect(download.content, contains('date,netMinor'));
      expect(download.rowCount, 2);
    });
  });

  group('demo exports', () {
    test('self-approval is blocked with the backend code', () {
      final demo = DemoExports.instance;
      final mine = demo.requests.firstWhere(
        (r) => r.requestedByUserId == demoExportSelfId && r.isRequested,
      );
      expect(
        () => demo.decideDataExport(mine.id, approve: true),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'data_export_self_approval')
              .having((e) => e.statusCode, 'status', 403),
        ),
      );
      // Still requested afterwards.
      expect(
        demo.requests.firstWhere((r) => r.id == mine.id).isRequested,
        isTrue,
      );
    });

    test('clinical content follows the approver, not the requester', () {
      final demo = DemoExports.instance;
      final other = demo.requests.firstWhere(
        (r) => r.requestedByUserId == demoExportOwnerId && r.isRequested,
      );
      // Demo administrator approves: no clinical access.
      final approved = demo.decideDataExport(other.id, approve: true);
      expect(approved.isReady, isTrue);
      final bundle = demo.downloadDataExport(other.id);
      expect(bundle.content, contains('"clinicalContentIncluded": false'));
      expect(bundle.content, isNot(contains('Demo clinical note')));
      expect(bundle.content, contains('"demo": true'));

      // Simulated Demo Owner approval: clinical access included.
      final mine = demo.createDataExport(
        scope: 'patient',
        patientId: 'p3',
        patientName: 'Tanvir Hasan',
      );
      demo.decideDataExport(
        mine.id,
        approve: true,
        approverId: demoExportOwnerId,
        approverName: demoExportOwnerName,
        approverHasClinical: true,
      );
      final clinicalBundle = demo.downloadDataExport(mine.id);
      expect(
        clinicalBundle.content,
        contains('"clinicalContentIncluded": true'),
      );
      expect(clinicalBundle.content, contains('Demo clinical note'));
    });

    test('decided and not-ready guards mirror the backend', () {
      final demo = DemoExports.instance;
      final rejected = demo.requests.firstWhere((r) => r.isRejected);
      expect(
        () => demo.decideDataExport(
          rejected.id,
          approve: true,
          approverId: demoExportOwnerId,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'data_export_decided'),
        ),
      );
      final pending = demo.requests.firstWhere((r) => r.isRequested);
      expect(
        () => demo.downloadDataExport(pending.id),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'data_export_not_ready'),
        ),
      );
      expect(
        () => demo.createDataExport(scope: 'patient'),
        throwsA(isA<ApiException>()),
      );
    });

    test('report jobs process, retry after failure and download', () {
      final demo = DemoExports.instance;
      final pending = demo.jobs.firstWhere((j) => j.isPending);
      expect(
        () => demo.downloadReportExport(pending.id),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'export_not_ready'),
        ),
      );
      final done = demo.processReportExport(pending.id);
      expect(done.isCompleted, isTrue);
      expect(done.rowCount, 2);
      final download = demo.downloadReportExport(pending.id);
      expect(download.filename, endsWith('.csv'));
      expect(download.content, contains('date,report,value'));

      final failed = demo.jobs.firstWhere((j) => j.isFailed);
      final retried = demo.processReportExport(failed.id);
      expect(retried.isCompleted, isTrue);
      expect(retried.error, isNull);

      expect(
        () => demo.createReportExport(
          reportType: 'audit',
          format: 'csv',
          from: '2026-12-14',
          to: '2026-12-20',
        ),
        throwsA(isA<ApiException>()),
      );
    });
  });
  group('demo data export screen', () {
    Future<void> pumpDemo(
      WidgetTester tester, {
      ClinicRole role = ClinicRole.administrator,
      Locale locale = const Locale('en', 'US'),
      double textScale = 1,
      ExportShareFn? shareFn,
      ExportSaveFn? saveFn,
      CopyTextFn? copyFn,
    }) async {
      final shell = Get.put(ShellController());
      shell.selectRole(role);
      await _pump(
        tester,
        DataExportScreen(
          shareFn: shareFn ?? (_) async {},
          saveFn: saveFn ?? (_) async => true,
          copyFn: copyFn ?? (_) async {},
        ),
        locale: locale,
        textScale: textScale,
      );
    }

    testWidgets('administrator sees requests, self-block and simulate',
        (tester) async {
      await pumpDemo(tester);
      expect(find.text('Data export'), findsOneWidget);
      expect(find.text('Demo data'), findsOneWidget);
      expect(find.text('Data export requests'), findsOneWidget);
      // Owner's patient request: approve/reject for you.
      expect(find.text('আয়েশা সিদ্দিকা খাতুন'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      // Your own request further down: blocked, simulated approval.
      await _scrollTo(
        tester,
        find.text('Demo: simulate approval by Demo Owner'),
      );
      expect(
        find.textContaining('you cannot approve it'),
        findsOneWidget,
      );
      // The only Approve button belongs to the owner's request;
      // your own card has none.
      expect(find.text('Approve'), findsOneWidget);
      final ownCard = find.ancestor(
        of: find.textContaining('you cannot approve it'),
        matching: find.byType(PremiumCard),
      );
      expect(
        find.descendant(of: ownCard, matching: find.text('Approve')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('approving another user warns clinical is excluded',
        (tester) async {
      ExportDownload? shared;
      String? copied;
      await pumpDemo(
        tester,
        shareFn: (download) async => shared = download,
        copyFn: (text) async => copied = text,
      );
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.text('Approve this export?'), findsOneWidget);
      expect(
        find.textContaining('will NOT be included'),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Approve'),
        ),
      );
      await tester.pumpAndSettle();
      // Now ready with a download action on that card.
      await _drainSnack(tester);
      expect(find.text('Download'), findsWidgets);
      await tester.ensureVisible(find.text('Download').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('clinicflow-patient-export-'), findsOneWidget);
      expect(find.textContaining('clinicalContentIncluded'), findsWidgets);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(shared?.filename, contains('clinicflow-patient-export-'));
      expect(shared?.content, contains('"demo": true'));
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, contains('"clinicalContentIncluded": false'));
      await _drainSnack(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('simulated approval moves your own request to ready',
        (tester) async {
      var saved = false;
      await pumpDemo(
        tester,
        saveFn: (download) async {
          saved = true;
          expect(download.content, contains('"demo": true'));
          return true;
        },
      );
      await _scrollTo(
        tester,
        find.text('Demo: simulate approval by Demo Owner'),
      );
      await tester.tap(find.text('Demo: simulate approval by Demo Owner'));
      await tester.pumpAndSettle();
      expect(
        find.text('Demo: simulate approval by Demo Owner'),
        findsNothing,
      );
      await _drainSnack(tester);
      final orgCard = find.ancestor(
        of: find.text('Whole organization').first,
        matching: find.byType(PremiumCard),
      );
      final orgDownload =
          find.descendant(of: orgCard, matching: find.text('Download'));
      await tester.ensureVisible(orgDownload);
      await tester.pumpAndSettle();
      await tester.tap(orgDownload);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save file'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      await _drainSnack(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('new patient request flow creates a blocked request',
        (tester) async {
      await pumpDemo(tester);
      await tester.tap(find.text('New request'));
      await tester.pumpAndSettle();
      expect(find.text('Choose patient'), findsOneWidget);
      // Sending without a patient is refused in the sheet.
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a patient first.'), findsOneWidget);
      await tester.tap(find.text('Tanvir Hasan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      // New request is on top, requested by you, self-blocked.
      expect(find.text('Tanvir Hasan'), findsOneWidget);
      await _scrollTo(
        tester,
        find.text('Demo: simulate approval by Demo Owner').first,
      );
      expect(find.textContaining('you cannot approve it'), findsWidgets);
      await _drainSnack(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('report export process, retry and audit chip disabled',
        (tester) async {
      await pumpDemo(tester);
      await _scrollTo(tester, find.text('Report exports'));
      expect(find.text('Revenue'), findsOneWidget);
      await tester.tap(find.text('Process'));
      await tester.pumpAndSettle();
      expect(find.text('Process'), findsNothing);
      await _drainSnack(tester);
      await _scrollTo(tester, find.text('Retry'));
      expect(find.textContaining('export exceeds'), findsOneWidget);
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      await _drainSnack(tester);

      await _scrollTo(tester, find.text('New export'));
      await tester.tap(find.text('New export'));
      await tester.pumpAndSettle();
      expect(find.text('CSV'), findsOneWidget);
      expect(find.text('JSON'), findsOneWidget);
      // Demo administrator has no audit.read: chip disabled + note.
      final auditChip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Audit log'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(auditChip.onSelected, isNull);
      expect(
        find.textContaining('also needs audit access'),
        findsOneWidget,
      );
      await tester.tap(find.text('Create export'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Process'));
      expect(find.text('Process'), findsOneWidget);
      await _drainSnack(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('other demo roles see the permission state', (tester) async {
      await pumpDemo(tester, role: ClinicRole.doctor);
      expect(find.text('Not available for your role'), findsOneWidget);
      expect(find.textContaining('owner and administrator'), findsOneWidget);
      expect(find.text('New request'), findsNothing);
    });

    testWidgets('Bangla labels render without overflow', (tester) async {
      await pumpDemo(
        tester,
        locale: const Locale('bn', 'BD'),
        textScale: 1.3,
      );
      expect(find.text('ডেটা এক্সপোর্ট'), findsOneWidget);
      expect(find.text('ডেটা এক্সপোর্টের অনুরোধ'), findsOneWidget);
      expect(find.text('অনুমোদন'), findsOneWidget);
      await _scrollTo(tester, find.text('রিপোর্ট এক্সপোর্ট'));
      expect(find.text('রিপোর্ট এক্সপোর্ট'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('More entry opens data export in demo', (tester) async {
      final shell = Get.put(ShellController());
      shell.selectRole(ClinicRole.administrator);
      await _pump(
        tester,
        const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
      );
      await tester.ensureVisible(find.text('Data export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Data export'));
      await tester.pumpAndSettle();
      expect(find.byType(DataExportScreen), findsOneWidget);
      expect(find.text('Data export requests'), findsOneWidget);
    });
  });

  group('live data export screen', () {
    testWidgets('owner approves with clinical included, downloads bundle',
        (tester) async {
      final requests = <http.Request>[];
      _liveSession(
        permissions: {
          'exports.manage',
          'encounters.read',
          'audit.read',
          'users.manage',
          'patients.read',
        },
        requests: requests,
      );
      String? copied;
      await _pump(
        tester,
        DataExportScreen(
          shareFn: (_) async {},
          saveFn: (_) async => true,
          copyFn: (text) async => copied = text,
        ),
      );
      expect(find.text('Data export requests'), findsOneWidget);
      expect(find.text('Live Patient'), findsWidgets);
      expect(find.textContaining('Live Administrator'), findsWidgets);
      // Your own organization request is self-blocked, no simulate.
      await _scrollTo(tester, find.textContaining('you cannot approve it'));
      expect(
        find.text('Demo: simulate approval by Demo Owner'),
        findsNothing,
      );
      await _drainSnack(tester);
      await _scrollTo(tester, find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('will be included, because you have'),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Approve'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        requests.any(
          (r) => r.url.path == '/api/v1/data-exports/dx-other/approve',
        ),
        isTrue,
      );
      // Ready bundle downloads and copies in full.
      await _drainSnack(tester);
      await _scrollTo(tester, find.text('Download').first);
      await tester.ensureVisible(find.text('Download').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('clinicflow-patient-export-'),
        findsOneWidget,
      );
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, contains('"clinicalContentIncluded": true'));
      await _drainSnack(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('administrator approval excludes clinical content',
        (tester) async {
      _liveSession(
        permissions: {'exports.manage', 'users.manage', 'patients.read'},
      );
      await _pump(tester, const DataExportScreen());
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.textContaining('will NOT be included'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // Report sheet: audit chip disabled without audit.read.
      await _scrollTo(tester, find.text('New export'));
      await tester.tap(find.text('New export'));
      await tester.pumpAndSettle();
      final auditChip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Audit log'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(auditChip.onSelected, isNull);
    });

    testWidgets('report job processes and downloads live', (tester) async {
      final requests = <http.Request>[];
      _liveSession(
        permissions: {'exports.manage', 'users.manage', 'patients.read'},
        requests: requests,
      );
      await _pump(
        tester,
        DataExportScreen(
          shareFn: (_) async {},
          saveFn: (_) async => true,
          copyFn: (_) async {},
        ),
      );
      await _scrollTo(tester, find.text('Process'));
      await tester.tap(find.text('Process'));
      await tester.pumpAndSettle();
      expect(
        requests.any(
          (r) => r.url.path == '/api/v1/reports/exports/job-pending/process',
        ),
        isTrue,
      );
      expect(find.text('Process'), findsNothing);
      await _drainSnack(tester);
      await _scrollTo(tester, find.text('Download').last);
      await tester.ensureVisible(find.text('Download').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download').last);
      await tester.pumpAndSettle();
      expect(
        find.text('clinicflow-revenue-2026-12-14-2026-12-20.csv'),
        findsOneWidget,
      );
      expect(find.textContaining('date,netMinor'), findsOneWidget);
    });

    testWidgets('facility-scoped grant gets its own state, no fetch',
        (tester) async {
      final requests = <http.Request>[];
      _liveSession(
        permissions: {'exports.manage'},
        grantFacilityId: 'fac-1',
        requests: requests,
      );
      await _pump(tester, const DataExportScreen());
      expect(find.text('Not available for your role'), findsOneWidget);
      expect(
        find.textContaining('covers one facility only'),
        findsOneWidget,
      );
      expect(
        requests.where((r) => r.url.path.contains('exports')),
        isEmpty,
      );
    });

    testWidgets('no exports permission state', (tester) async {
      _liveSession(permissions: {'reports.read'});
      await _pump(tester, const DataExportScreen());
      expect(
        find.textContaining('owner and administrator'),
        findsOneWidget,
      );
    });

    testWidgets('backend 403 shows the permission state', (tester) async {
      _liveSession(permissions: {'exports.manage'}, forbidden: true);
      await _pump(tester, const DataExportScreen());
      expect(find.text('Not available for your role'), findsOneWidget);
      expect(find.text('New request'), findsNothing);
    });

    testWidgets('empty lists show empty states', (tester) async {
      _liveSession(permissions: {'exports.manage'}, empty: true);
      await _pump(tester, const DataExportScreen());
      expect(find.text('No export requests yet'), findsOneWidget);
      await _scrollTo(tester, find.text('No report exports yet'));
      expect(find.text('No report exports yet'), findsOneWidget);
    });

    testWidgets('one failed section, the other still shows', (tester) async {
      _liveSession(permissions: {'exports.manage'}, requestsFail: true);
      await _pump(tester, const DataExportScreen());
      expect(find.text('This list could not be loaded.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // The report section still shows its jobs.
      await _scrollTo(tester, find.text('Revenue'));
      expect(find.text('Revenue'), findsOneWidget);
    });
  });
}
