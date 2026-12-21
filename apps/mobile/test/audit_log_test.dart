import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/audit_models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/audit_repository.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Live audit backend double: mirrors `GET /audit` filters
/// (actor exact, action substring, facility exact, from inclusive,
/// to exclusive, newest first, page/pageSize) and the staff list
/// used for actor names. One entry carries secret metadata keys so
/// tests can prove they never reach the screen.
MockClient _liveClient({
  List<http.Request>? requests,
  bool auditFails = false,
  bool auditForbidden = false,
  bool empty = false,
}) {
  final entries = <Map<String, dynamic>>[
    {
      'id': 'audit-3',
      'facilityId': 'fac-1',
      'actorUserId': 'user-doctor-0001',
      'action': 'prescription.signed',
      'entityType': 'prescription',
      'entityId': 'rx-318',
      'after': {
        'items': 3,
        'accessToken': 'must-never-show',
        'nested': {'passwordHash': 'must-never-show', 'otpCode': '123456'},
      },
      'createdAt': '2026-12-20T10:30:00.000Z',
    },
    {
      'id': 'audit-2',
      'facilityId': 'fac-2',
      'actorUserId': 'user-billing-001',
      'action': 'billing.invoice.issued',
      'entityType': 'invoice',
      'entityId': 'inv-9021',
      'after': {'totalMinor': 80000, 'currency': 'BDT'},
      'createdAt': '2026-12-20T09:00:00.000Z',
    },
    {
      'id': 'audit-1',
      'facilityId': 'fac-1',
      'actorUserId': 'u-self',
      'action': 'patient.created',
      'entityType': 'patient',
      'entityId': 'patient-1042',
      'after': {'patientNumber': 'P-001042'},
      'createdAt': '2026-12-19T08:00:00.000Z',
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
    if (path == '/api/v1/audit' && request.method == 'GET') {
      if (auditForbidden) {
        return json(
          {'message': 'missing permission: one of audit.read'},
          403,
        );
      }
      if (auditFails) return json({'message': 'server error'}, 500);
      final q = request.url.queryParameters;
      final page = int.parse(q['page'] ?? '1');
      final pageSize = int.parse(q['pageSize'] ?? '20');
      final filtered = empty
          ? <Map<String, dynamic>>[]
          : entries.where((entry) {
              final created = DateTime.parse('${entry['createdAt']}');
              return (q['actorUserId'] == null ||
                      entry['actorUserId'] == q['actorUserId']) &&
                  (q['action'] == null ||
                      '${entry['action']}'
                          .toLowerCase()
                          .contains(q['action']!.toLowerCase())) &&
                  (q['facilityId'] == null ||
                      entry['facilityId'] == q['facilityId']) &&
                  (q['from'] == null ||
                      !created.isBefore(DateTime.parse(q['from']!))) &&
                  (q['to'] == null ||
                      created.isBefore(DateTime.parse(q['to']!)));
            }).toList();
      final start = (page - 1) * pageSize;
      return json({
        'items': start >= filtered.length
            ? const []
            : filtered.sublist(
                start,
                start + pageSize > filtered.length
                    ? filtered.length
                    : start + pageSize,
              ),
        'total': filtered.length,
        'page': page,
        'pageSize': pageSize,
      });
    }
    if (path == '/api/v1/users' && request.method == 'GET') {
      return json({
        'items': [
          {
            'membershipId': 'm-doctor',
            'userId': 'user-doctor-0001',
            'displayName': 'Dr. Live Rahman',
            'email': 'doctor@clinic.test',
            'status': 'active',
            'roles': [
              {'role': 'doctor', 'facilityId': 'fac-1'},
            ],
          },
          {
            'membershipId': 'm-billing',
            'userId': 'user-billing-001',
            'displayName': 'Live Billing Officer',
            'email': 'billing@clinic.test',
            'status': 'active',
            'roles': [
              {'role': 'billing_officer', 'facilityId': 'fac-2'},
            ],
          },
        ],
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
  bool auditFails = false,
  bool auditForbidden = false,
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
      auditFails: auditFails,
      auditForbidden: auditForbidden,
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
    DemoAuditLog.instance.reset();
  });
  tearDown(() => Get.reset());

  group('audit mapping', () {
    test('secret keys are stripped at every depth', () {
      final entry = auditEntryFromJson(const {
        'id': 'a1',
        'facilityId': 'fac-1',
        'actorUserId': 'user-1',
        'action': 'auth.login',
        'entityType': 'user',
        'entityId': 'user-1',
        'after': {
          'method': 'email',
          'accessToken': 'x',
          'refresh_token': 'y',
          'password': 'z',
          'pin': '1234',
          'nested': {'secretKey': 's', 'kept': 1},
          'list': [
            {'otp': '9', 'kept': 2},
          ],
        },
        'createdAt': '2026-12-20T10:30:00.000Z',
      });
      expect(entry.after, {
        'method': 'email',
        'nested': {'kept': 1},
        'list': [
          {'kept': 2},
        ],
      });
      expect(entry.createdAt, DateTime.utc(2026, 12, 20, 10, 30));
      expect(
        auditEntryFromJson(const {
          'id': 'a2',
          'after': {'token': 'x'},
        }).after,
        isNull,
      );
    });

    test('action and entity titles humanise backend codes', () {
      expect(auditActionTitle('patient.created'), 'Patient created');
      expect(auditActionTitle('auth.login_failed'), 'Sign-in failed');
      expect(
        auditActionTitle('billing.service_catalog.updated'),
        'Billing service catalog updated',
      );
      expect(auditEntityTitle('diagnostic_order'), 'Diagnostic order');
    });
  });

  group('permission mirror', () {
    test('org-wide grant sees all, scoped grant is facility-bound', () {
      final orgWide = [
        _grant({'audit.read'}),
      ];
      expect(canOpenAuditLog(orgWide), isTrue);
      expect(
        auditAccess(orgWide, sessionFacilityId: 'fac-1'),
        (allowed: true, facilityId: null),
      );

      final scoped = [
        _grant({'audit.read'}, 'fac-2'),
      ];
      expect(canOpenAuditLog(scoped), isTrue);
      // Session facility is not in scope: the scoped facility wins.
      expect(
        auditAccess(scoped, sessionFacilityId: 'fac-1'),
        (allowed: true, facilityId: 'fac-2'),
      );

      final twoScoped = [
        _grant({'audit.read'}, 'fac-2'),
        _grant({'audit.read'}, 'fac-1'),
      ];
      expect(
        auditAccess(twoScoped, sessionFacilityId: 'fac-1'),
        (allowed: true, facilityId: 'fac-1'),
      );

      final none = [
        _grant({'reports.read', 'exports.manage'}),
      ];
      expect(canOpenAuditLog(none), isFalse);
      expect(auditAccess(none).allowed, isFalse);
    });
  });

  group('audit repository', () {
    test('search sends backend filters and pagination', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));
      final page = await repos.auditSearch(
        AuditQuery(
          actorUserId: 'user-doctor-0001',
          action: 'prescription',
          facilityId: 'fac-1',
          fromUtc: DateTime.utc(2026, 12, 20),
          toUtc: DateTime.utc(2026, 12, 21),
          page: 1,
          pageSize: 20,
        ),
      );
      expect(page.total, 1);
      expect(page.items.single.action, 'prescription.signed');
      expect(
        page.items.single.after,
        {'items': 3, 'nested': <String, dynamic>{}},
      );
      expect(requests.last.url.path, '/api/v1/audit');
      expect(requests.last.url.queryParameters, {
        'actorUserId': 'user-doctor-0001',
        'action': 'prescription',
        'facilityId': 'fac-1',
        'from': '2026-12-20T00:00:00.000Z',
        'to': '2026-12-21T00:00:00.000Z',
        'page': '1',
        'pageSize': '20',
      });
    });
  });

  group('demo audit log', () {
    test('search mirrors backend filters and pagination', () {
      final demo = DemoAuditLog.instance;
      final first = demo.search(const AuditQuery(pageSize: 20));
      expect(first.total, 26);
      expect(first.items, hasLength(20));
      expect(first.hasMore, isTrue);
      final second = demo.search(const AuditQuery(page: 2, pageSize: 20));
      expect(second.items, hasLength(6));
      expect(second.hasMore, isFalse);
      // Newest first.
      expect(first.items.first.action, 'patient.created');

      final billing = demo.search(const AuditQuery(action: 'BILLING.'));
      expect(
        billing.items.every((e) => e.action.startsWith('billing.')),
        isTrue,
      );
      expect(billing.total, greaterThan(0));

      final doctor = demo.actors.firstWhere((a) => a.name.contains('Rahman'));
      final byActor = demo.search(AuditQuery(actorUserId: doctor.id));
      expect(
        byActor.items.every((e) => e.actorUserId == doctor.id),
        isTrue,
      );

      final north = demo.search(const AuditQuery(facilityId: 'demo-fac-north'));
      expect(
        north.items.every((e) => e.facilityId == 'demo-fac-north'),
        isTrue,
      );

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final lastWeek = demo.search(
        AuditQuery(
          fromUtc: today.subtract(const Duration(days: 6)),
          toUtc: today.add(const Duration(days: 1)),
        ),
      );
      expect(lastWeek.total, 19);
    });
  });

  testWidgets('demo administrator: list, load more, detail sheet',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const AuditLogScreen(), textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('Demo data'), findsOneWidget);
    expect(find.text('Patient created'), findsOneWidget);
    expect(find.text('Showing 20 of 26'), findsOneWidget);

    // Detail sheet: metadata rows, no secrets.
    await tester.tap(find.text('Prescription signed'));
    await tester.pumpAndSettle();
    expect(find.text('prescription.signed'), findsOneWidget);
    expect(find.text('Dr. Demo Rahman'), findsWidgets);
    expect(find.text('Change details'), findsOneWidget);
    expect(find.text('items'), findsOneWidget);
    await tester.tapAt(const Offset(180, 60));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Organization registered'));
    expect(find.text('Organization registered'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo administrator: search, chips, actor and date filters',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const AuditLogScreen());

    // Action chip.
    await tester.tap(find.text('Billing'));
    await tester.pumpAndSettle();
    expect(find.text('Billing invoice issued'), findsOneWidget);
    expect(find.text('Patient created'), findsNothing);

    // Free-text action search (debounced).
    await tester.enterText(find.byType(TextField).first, 'prescription');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Prescription signed'), findsOneWidget);
    expect(find.text('Billing invoice issued'), findsNothing);

    // No matches, then clear from the empty state.
    await tester.enterText(find.byType(TextField).first, 'zzzz');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Patient created'), findsOneWidget);

    // Actor filter.
    await tester.tap(find.text('Everyone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dr. Demo Rahman'));
    await tester.pumpAndSettle();
    expect(find.text('Prescription signed'), findsOneWidget);
    expect(find.text('Patient created'), findsNothing);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();

    // Date filter: last 7 days keeps the fresh samples only.
    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Patient created'), findsOneWidget);
    expect(find.text('Showing 19 of 19'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo doctor: clean permission state', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.doctor);
    await _pump(tester, const AuditLogScreen());
    expect(find.text('Not available for your role'), findsOneWidget);
    expect(find.text('Patient created'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bangla labels render', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const AuditLogScreen(),
      locale: const Locale('bn', 'BD'),
    );
    expect(find.text('অডিট লগ'), findsOneWidget);
    expect(find.text('ডেমো ডেটা'), findsOneWidget);
    expect(find.text('সবাই'), findsOneWidget);
    expect(find.text('সব সময়'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live owner: names resolve, secrets never show', (tester) async {
    final requests = <http.Request>[];
    _liveSession(
      permissions: {'audit.read', 'users.manage'},
      requests: requests,
    );
    await _pump(tester, const AuditLogScreen());
    expect(find.text('Demo data'), findsNothing);
    expect(find.text('Prescription signed'), findsOneWidget);
    expect(find.textContaining('Dr. Live Rahman'), findsOneWidget);
    expect(find.textContaining('Live Owner'), findsOneWidget);
    expect(
      requests.any(
        (r) =>
            r.url.path == '/api/v1/audit' &&
            !r.url.queryParameters.containsKey('facilityId'),
      ),
      isTrue,
    );

    await tester.tap(find.text('Prescription signed'));
    await tester.pumpAndSettle();
    expect(find.text('must-never-show'), findsNothing);
    expect(find.textContaining('Token'), findsNothing);
    expect(find.text('items'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live facility-scoped auditor: own facility only',
      (tester) async {
    final requests = <http.Request>[];
    _liveSession(
      permissions: {'audit.read'},
      grantFacilityId: 'fac-2',
      requests: requests,
    );
    await _pump(tester, const AuditLogScreen());
    expect(find.text('Showing North Branch only.'), findsOneWidget);
    expect(find.text('Billing invoice issued'), findsOneWidget);
    expect(find.text('Prescription signed'), findsNothing);
    // No users.manage: actor falls back to a short id.
    expect(find.textContaining('user-bil'), findsOneWidget);
    expect(
      requests.any(
        (r) =>
            r.url.path == '/api/v1/audit' &&
            r.url.queryParameters['facilityId'] == 'fac-2',
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('live error state with retry', (tester) async {
    _liveSession(permissions: {'audit.read'}, auditFails: true);
    await _pump(tester, const AuditLogScreen());
    expect(find.text('Could not load the audit log.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live empty state', (tester) async {
    _liveSession(permissions: {'audit.read'}, empty: true);
    await _pump(tester, const AuditLogScreen());
    expect(find.text('No audit entries yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live 403 shows permission state', (tester) async {
    _liveSession(permissions: {'audit.read'}, auditForbidden: true);
    await _pump(tester, const AuditLogScreen());
    expect(find.text('Not available for your role'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry gated by audit.read in live mode', (tester) async {
    _liveSession(permissions: {'reports.read', 'exports.manage'});
    Get.find<ShellController>().selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    await tester.scrollUntilVisible(find.text('Departments & rooms'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Audit log'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry visible for live auditor', (tester) async {
    _liveSession(permissions: {'audit.read'}, grantFacilityId: 'fac-1');
    Get.find<ShellController>().selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    await tester.scrollUntilVisible(find.text('Audit log'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Audit log'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
