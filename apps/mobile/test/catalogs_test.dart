import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/catalog_models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/catalog_repository.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

MockClient _liveClient({List<http.Request>? requests}) {
  var services = <Map<String, dynamic>>[
    {
      'id': 'svc-cons',
      'facilityId': null,
      'code': 'CONS',
      'name': 'General consultation',
      'category': 'consultation',
      'priceMinor': 80000,
      'currency': 'BDT',
      'taxRateBps': 0,
      'diagnosticCatalogItemId': null,
      'status': 'active',
      'version': 3,
    },
    {
      'id': 'svc-dress',
      'facilityId': 'fac-1',
      'code': 'DRESS',
      'name': 'Dressing',
      'category': 'procedure',
      'priceMinor': 30000,
      'currency': 'BDT',
      'taxRateBps': 500,
      'diagnosticCatalogItemId': null,
      'status': 'active',
      'version': 1,
    },
    {
      'id': 'svc-other',
      'facilityId': 'fac-2',
      'code': 'OTHER',
      'name': 'North only service',
      'category': 'other',
      'priceMinor': 10000,
      'currency': 'BDT',
      'taxRateBps': 0,
      'diagnosticCatalogItemId': null,
      'status': 'active',
      'version': 1,
    },
  ];
  var tests = <Map<String, dynamic>>[
    {
      'id': 'test-cbc',
      'code': 'CBC',
      'name': 'Complete blood count',
      'category': 'Haematology',
      'specimenType': 'Blood',
      'priceMinor': 60000,
      'currency': 'BDT',
      'referenceRange': 'Hb 12–16 g/dL',
      'turnaroundHours': 6,
      'status': 'active',
    },
    {
      'id': 'test-ecg',
      'code': 'ECG',
      'name': 'Electrocardiogram',
      'category': 'Cardiology',
      'specimenType': null,
      'priceMinor': 40000,
      'currency': 'BDT',
      'referenceRange': null,
      'turnaroundHours': 1,
      'status': 'active',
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
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;

    if (path == '/api/v1/billing/services' && request.method == 'GET') {
      final facilityId = request.url.queryParameters['facilityId'];
      return json({
        'items': [
          for (final s in services)
            if (facilityId == null ||
                s['facilityId'] == null ||
                s['facilityId'] == facilityId)
              s,
        ],
        'total': services.length,
      });
    }
    if (path == '/api/v1/billing/services' && request.method == 'POST') {
      if (body['code'] == 'DUPX' ||
          services.any((s) => s['code'] == body['code'])) {
        return json(
          {
            'message': 'service code already exists',
            'code': 'service_code_exists',
          },
          409,
        );
      }
      final item = {...body, 'id': 'svc-new', 'version': 1};
      services = [...services, item];
      return json(item);
    }
    if (path.startsWith('/api/v1/billing/services/') &&
        request.method == 'PATCH') {
      final id = path.split('/').last;
      final existing = services.singleWhere((s) => s['id'] == id);
      if (body['version'] != existing['version']) {
        return json(
          {
            'message': 'service catalog item was changed; reload and retry',
            'code': 'version_conflict',
          },
          409,
        );
      }
      final updated = {
        ...existing,
        ...body,
        'version': (existing['version'] as int) + 1,
      };
      services = [
        for (final s in services)
          if (s['id'] == id) updated else s,
      ];
      return json(updated);
    }
    if (path == '/api/v1/diagnostics/catalog' && request.method == 'GET') {
      return json({'items': tests});
    }
    if (path == '/api/v1/diagnostics/catalog' && request.method == 'POST') {
      if (tests.any((t) => t['code'] == body['code'])) {
        return json(
          {
            'message': 'diagnostic catalog code already exists',
            'code': 'catalog_code_exists',
          },
          409,
        );
      }
      final item = {...body, 'id': 'test-new', 'status': 'active'};
      tests = [...tests, item];
      return json({'catalogItem': item});
    }
    if (path.startsWith('/api/v1/diagnostics/catalog/') &&
        request.method == 'PATCH') {
      final id = path.split('/').last;
      final existing = tests.singleWhere((t) => t['id'] == id);
      final updated = {...existing, ...body};
      tests = [
        for (final t in tests)
          if (t['id'] == id) updated else t,
      ];
      return json({'catalogItem': updated});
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
  Set<String> permissions = const {},
  String? grantFacilityId,
  List<http.Request>? requests,
}) {
  final session = SessionController(
    config: const ApiConfig(
      baseUrl: 'http://192.168.1.10:3000',
      demoMode: false,
    ),
    store: MemoryKeyValueStore(),
    httpClient: _liveClient(requests: requests),
  )
    ..user = SessionUser(
      userId: 'u-self',
      email: 'staff@clinic.test',
      displayName: 'Staff User',
      organizationId: 'org-1',
      membershipId: 'm-self',
      roles: [
        RoleAssignment(
          role: 'billing_officer',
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

Future<void> _drainSnack(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

/// Page scroll: the search field adds its own Scrollable, so name
/// the page ListView explicitly.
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

Future<void> _tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Save'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save'));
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
    DemoCatalogs.instance.reset();
  });
  tearDown(() => Get.reset());

  group('money parsing', () {
    test('taka text to minor units without floating point', () {
      expect(parsePriceMinor('800'), 80000);
      expect(parsePriceMinor('800.5'), 80050);
      expect(parsePriceMinor('1,250.50'), 125050);
      expect(parsePriceMinor('৳800'), 80000);
      expect(parsePriceMinor('0'), 0);
      expect(parsePriceMinor(''), isNull);
      expect(parsePriceMinor('-5'), isNull);
      expect(parsePriceMinor('8.999'), isNull);
      expect(parsePriceMinor('abc'), isNull);
      expect(priceInputText(80000), '800');
      expect(priceInputText(80050), '800.50');
      expect(priceInputText(5), '0.05');
    });

    test('tax percent to basis points', () {
      expect(parseTaxRateBps(''), 0);
      expect(parseTaxRateBps('5'), 500);
      expect(parseTaxRateBps('2.5'), 250);
      expect(parseTaxRateBps('100'), 10000);
      expect(parseTaxRateBps('100.01'), isNull);
      expect(parseTaxRateBps('-1'), isNull);
      expect(taxInputText(0), '');
      expect(taxInputText(500), '5');
      expect(taxInputText(250), '2.5');
    });
  });

  group('catalog mapping', () {
    test('service and diagnostic json map with safe defaults', () {
      final service = serviceCatalogItemFromJson(const {
        'id': 's1',
        'facilityId': null,
        'code': 'CONS',
        'name': 'Consultation',
        'category': 'consultation',
        'priceMinor': 80000,
        'currency': 'BDT',
        'taxRateBps': 500,
        'diagnosticCatalogItemId': 't1',
        'status': 'inactive',
        'version': 4,
      });
      expect(service.facilityId, isNull);
      expect(service.isActive, isFalse);
      expect(service.version, 4);
      expect(
        serviceCatalogItemFromJson(const {'id': 's2', 'category': 'weird'})
            .category,
        'other',
      );
      final test = diagnosticCatalogItemFromJson(const {
        'id': 't1',
        'code': 'CBC',
        'name': 'Complete blood count',
        'category': 'Haematology',
        'specimenType': 'Blood',
        'priceMinor': 60000,
        'currency': 'BDT',
        'referenceRange': 'Hb 12–16 g/dL',
        'turnaroundHours': 6,
        'status': 'active',
      });
      expect(test.specimenType, 'Blood');
      expect(test.turnaroundHours, 6);
      expect(
        diagnosticCatalogItemFromJson(const {'id': 't2'}).turnaroundHours,
        isNull,
      );
    });
  });

  group('permission mirrors', () {
    test('service read/write follow facility scope', () {
      final scoped = [
        _grant({'billing.create'}, 'fac-1'),
      ];
      expect(canReadServiceCatalog(scoped, facilityId: 'fac-1'), isTrue);
      expect(canReadServiceCatalog(scoped, facilityId: 'fac-2'), isFalse);
      expect(canReadServiceCatalog(scoped), isFalse);
      expect(canWriteServiceCatalog(scoped, facilityId: 'fac-1'), isTrue);
      // Org-wide items need an org-wide grant.
      expect(canWriteServiceCatalog(scoped, facilityId: null), isFalse);

      final reports = [
        _grant({'reports.read'}),
      ];
      expect(canReadServiceCatalog(reports, facilityId: 'fac-2'), isTrue);
      expect(canWriteServiceCatalog(reports, facilityId: 'fac-2'), isFalse);

      final orgWide = [
        _grant({'billing.create'}),
      ];
      expect(canWriteServiceCatalog(orgWide, facilityId: null), isTrue);
      expect(canWriteServiceCatalog(orgWide, facilityId: 'fac-9'), isTrue);
    });

    test('diagnostic implied scope: one facility counts, two do not', () {
      final oneFacility = [
        _grant({'diagnostics.order'}, 'fac-1'),
      ];
      expect(canReadDiagnosticCatalog(oneFacility), isTrue);
      expect(canWriteDiagnosticCatalog(oneFacility), isTrue);

      final twoFacilities = [
        _grant({'diagnostics.order'}, 'fac-1'),
        _grant({'diagnostics.order'}, 'fac-2'),
      ];
      expect(canReadDiagnosticCatalog(twoFacilities), isFalse);
      expect(canWriteDiagnosticCatalog(twoFacilities), isFalse);

      final nurse = [
        _grant({'encounters.read'}, 'fac-1'),
      ];
      expect(canReadDiagnosticCatalog(nurse), isTrue);
      expect(canWriteDiagnosticCatalog(nurse), isFalse);

      final admin = [
        _grant({'facility.manage', 'reports.read'}),
      ];
      expect(canReadServiceCatalog(admin, facilityId: 'fac-1'), isTrue);
      expect(canWriteServiceCatalog(admin, facilityId: 'fac-1'), isFalse);
      expect(canWriteDiagnosticCatalog(admin), isTrue);

      expect(
        canOpenCatalogs([
          _grant({'patients.read'}),
        ]),
        isFalse,
      );
      expect(canOpenCatalogs(admin), isTrue);
    });
  });

  group('catalog repository', () {
    test('service list/create/update hit backend shapes', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final services = await repos.serviceCatalogList(facilityId: 'fac-1');
      // Org-wide + fac-1, never fac-2.
      expect(services.map((s) => s.code), ['CONS', 'DRESS']);
      expect(requests.last.url.path, '/api/v1/billing/services');
      expect(requests.last.url.queryParameters['facilityId'], 'fac-1');

      final created = await repos.createServiceCatalogItem(
        code: ' surg ',
        name: ' Surgery ',
        category: 'procedure',
        priceMinor: 125050,
        taxRateBps: 250,
      );
      expect(created.code, 'SURG');
      expect(created.version, 1);
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.method, 'POST');
      expect(body, {
        'facilityId': null,
        'code': 'SURG',
        'name': 'Surgery',
        'category': 'procedure',
        'priceMinor': 125050,
        'currency': 'BDT',
        'taxRateBps': 250,
        'diagnosticCatalogItemId': null,
        'status': 'active',
      });

      final updated = await repos.updateServiceCatalogItem(
        services.first,
        name: 'General consultation',
        category: 'consultation',
        priceMinor: 90000,
        status: 'inactive',
      );
      expect(updated.version, 4);
      expect(updated.isActive, isFalse);
      expect(requests.last.method, 'PATCH');
      expect(requests.last.url.path, '/api/v1/billing/services/svc-cons');
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['version'], 3);
      expect(body['priceMinor'], 90000);
      expect(body['status'], 'inactive');
      expect(body.containsKey('code'), isFalse);
      expect(body.containsKey('facilityId'), isFalse);
    });

    test('diagnostic list/create/update unwrap catalogItem', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final tests = await repos.diagnosticCatalogList();
      expect(tests.map((t) => t.code), ['CBC', 'ECG']);
      expect(requests.last.url.path, '/api/v1/diagnostics/catalog');

      final created = await repos.createDiagnosticCatalogItem(
        code: 'hba1c',
        name: 'HbA1c',
        category: 'Biochemistry',
        specimenType: 'Blood',
        priceMinor: 90000,
        referenceRange: '< 5.7%',
        turnaroundHours: 48,
      );
      expect(created.code, 'HBA1C');
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['priceMinor'], 90000);
      expect(body['turnaroundHours'], 48);

      // Explicit nulls clear optional fields on update.
      final updated = await repos.updateDiagnosticCatalogItem(
        tests.first,
        name: 'Complete blood count',
        priceMinor: 65000,
        status: 'active',
      );
      expect(updated.category, isNull);
      expect(updated.specimenType, isNull);
      expect(updated.referenceRange, isNull);
      expect(updated.turnaroundHours, isNull);
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body.containsKey('category'), isTrue);
      expect(body['category'], isNull);
      expect(body.containsKey('code'), isFalse);
    });
  });

  group('demo catalogs', () {
    test('local mutations mirror backend rules', () {
      final demo = DemoCatalogs.instance;
      expect(demo.services(facilityId: 'demo-fac-main').length, 5);
      // Facility-scoped dressing is not listed for the other branch.
      expect(
        demo
            .services(facilityId: 'demo-fac-north')
            .any((s) => s.code == 'DRESS'),
        isFalse,
      );
      expect(demo.tests().length, 5);

      expect(
        () => demo.createService(
          code: 'cons-gen',
          name: 'Duplicate',
          category: 'consultation',
          priceMinor: 100,
        ),
        throwsStateError,
      );
      final created = demo.createService(
        code: 'surg',
        name: 'Surgery',
        category: 'procedure',
        priceMinor: 125050,
      );
      expect(created.code, 'SURG');
      final edited = demo.updateService(
        created,
        name: 'Surgery',
        category: 'procedure',
        priceMinor: 130000,
        status: 'inactive',
      );
      expect(edited.version, 2);
      expect(edited.isActive, isFalse);
      // Stale version is refused, like the backend 409.
      expect(
        () => demo.updateService(
          created,
          name: 'Surgery',
          category: 'procedure',
          priceMinor: 1,
          status: 'active',
        ),
        throwsStateError,
      );

      final cbc = demo.tests().firstWhere((t) => t.code == 'CBC');
      final cleared = demo.updateTest(
        cbc,
        name: cbc.name,
        priceMinor: cbc.priceMinor,
        status: 'active',
      );
      expect(cleared.category, isNull);
      expect(cleared.turnaroundHours, isNull);
    });
  });

  testWidgets('demo billing: list, search, filter, toggle, large text',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.billing);
    await _pump(tester, const CatalogsScreen(), textScale: 1.4);
    expect(tester.takeException(), isNull);
    expect(find.text('Demo data'), findsOneWidget);
    expect(find.text('General consultation'), findsOneWidget);
    expect(find.text('৳800.00'), findsOneWidget);
    expect(find.byType(Switch), findsWidgets);

    await tester.enterText(find.byType(TextField).first, 'dress');
    await tester.pumpAndSettle();
    expect(find.text('Dressing'), findsOneWidget);
    expect(find.text('General consultation'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Inactive'));
    await tester.pumpAndSettle();
    expect(find.text('Nebulizer'), findsOneWidget);
    expect(find.text('General consultation'), findsNothing);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    // Deactivate from the row toggle only.
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(
      DemoCatalogs.instance
          .services()
          .firstWhere((s) => s.code == 'CONS-GEN')
          .isActive,
      isFalse,
    );
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo billing: add service, duplicate code blocked',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.billing);
    await _pump(tester, const CatalogsScreen());
    await _scrollTo(tester, find.text('Add service'));
    await tester.tap(find.text('Add service'));
    await tester.pumpAndSettle();
    expect(find.text('All facilities'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Service name'),
      'Surgery',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Code'),
      'CONS-GEN',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Price (৳)'),
      '1250.50',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('That code is already used'), findsOneWidget);
    expect(
      DemoCatalogs.instance.services().any((s) => s.name == 'Surgery'),
      isFalse,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Code'),
      'SURG',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final created =
        DemoCatalogs.instance.services().singleWhere((s) => s.code == 'SURG');
    expect(created.priceMinor, 125050);
    expect(created.facilityId, isNull);
    await _scrollTo(tester, find.text('Surgery'));
    expect(find.text('৳1,250.50'), findsOneWidget);
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo billing: tests tab is read-only', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.billing);
    await _pump(tester, const CatalogsScreen());
    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    expect(find.text('Complete blood count'), findsOneWidget);
    expect(find.textContaining('Read-only for your role'), findsOneWidget);
    expect(find.text('Add test'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Active'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo doctor: services no access, tests editable',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.doctor);
    await _pump(tester, const CatalogsScreen());
    expect(
      find.textContaining('Services are not available for your role'),
      findsOneWidget,
    );
    expect(find.text('Add service'), findsNothing);

    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    expect(find.text('Complete blood count'), findsOneWidget);
    await _scrollTo(tester, find.text('Add test'));
    await tester.tap(find.text('Add test'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Test name'),
      'HbA1c',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Code'), 'HBA1C');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Price (৳)'),
      '900',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Specimen'),
      'Blood',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Turnaround hours (optional)'),
      '48',
    );
    await _tapSave(tester);
    final created =
        DemoCatalogs.instance.tests().singleWhere((t) => t.code == 'HBA1C');
    expect(created.priceMinor, 90000);
    expect(created.specimenType, 'Blood');
    expect(created.turnaroundHours, 48);
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo administrator: services read-only, tests editable',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const CatalogsScreen());
    expect(find.text('General consultation'), findsOneWidget);
    expect(
      find.textContaining('Billing can change service prices'),
      findsOneWidget,
    );
    expect(find.text('Add service'), findsNothing);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Add test'));
    expect(find.text('Add test'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo receptionist: clean no-access state', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.receptionist);
    await _pump(tester, const CatalogsScreen());
    expect(find.text('Not available for your role'), findsOneWidget);
    expect(find.text('General consultation'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bangla labels render', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.billing);
    await _pump(
      tester,
      const CatalogsScreen(),
      locale: const Locale('bn', 'BD'),
    );
    expect(find.text('সেবা ও পরীক্ষা'), findsOneWidget);
    expect(find.text('সেবা'), findsWidgets);
    expect(find.text('পরীক্ষা'), findsWidgets);
    expect(find.text('ডেমো ডেটা'), findsOneWidget);
    await _scrollTo(tester, find.text('সেবা যোগ করুন'));
    expect(find.text('সেবা যোগ করুন'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live billing: edit price and deactivate via API',
      (tester) async {
    final requests = <http.Request>[];
    _liveSession(
      permissions: {'billing.create', 'payments.record', 'reports.read'},
      requests: requests,
    );
    await _pump(tester, const CatalogsScreen());
    expect(find.text('Demo data'), findsNothing);
    expect(find.text('General consultation'), findsOneWidget);
    expect(find.text('Dressing'), findsOneWidget);
    expect(find.text('North only service'), findsNothing);
    expect(
      requests.any(
        (r) =>
            r.method == 'GET' &&
            r.url.path == '/api/v1/billing/services' &&
            r.url.queryParameters['facilityId'] == 'fac-1',
      ),
      isTrue,
    );

    await tester.tap(find.text('General consultation'));
    await tester.pumpAndSettle();
    expect(find.text('Edit service'), findsOneWidget);
    final codeField = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Code'),
    );
    expect(codeField.enabled, isFalse);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Price (৳)'),
      '900.50',
    );
    await _tapSave(tester);
    final patch = requests.lastWhere((r) => r.method == 'PATCH');
    expect(patch.url.path, '/api/v1/billing/services/svc-cons');
    final patchBody = jsonDecode(patch.body) as Map<String, dynamic>;
    expect(patchBody['version'], 3);
    expect(patchBody['priceMinor'], 90050);
    expect(find.text('৳900.50'), findsOneWidget);
    await _drainSnack(tester);

    // Deactivate Dressing from its row toggle.
    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    final toggle = requests.lastWhere((r) => r.method == 'PATCH');
    expect(toggle.url.path, '/api/v1/billing/services/svc-dress');
    expect(
      (jsonDecode(toggle.body) as Map<String, dynamic>)['status'],
      'inactive',
    );
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live doctor: add test via API, services no access',
      (tester) async {
    final requests = <http.Request>[];
    _liveSession(
      permissions: {'diagnostics.order', 'encounters.read'},
      requests: requests,
    );
    await _pump(tester, const CatalogsScreen());
    expect(
      find.textContaining('Services are not available for your role'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tests'));
    await tester.pumpAndSettle();
    expect(find.text('Complete blood count'), findsOneWidget);
    await tester.tap(find.text('Add test'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Test name'),
      'HbA1c',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Code'), 'HBA1C');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Price (৳)'),
      '900',
    );
    await _tapSave(tester);
    final post = requests.lastWhere((r) => r.method == 'POST');
    expect(post.url.path, '/api/v1/diagnostics/catalog');
    final body = jsonDecode(post.body) as Map<String, dynamic>;
    expect(body['code'], 'HBA1C');
    expect(body['priceMinor'], 90000);
    expect(body['currency'], 'BDT');
    expect(find.text('HbA1c'), findsOneWidget);
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live facility-scoped billing: own facility only',
      (tester) async {
    final requests = <http.Request>[];
    _liveSession(
      permissions: {'billing.create'},
      grantFacilityId: 'fac-1',
      requests: requests,
    );
    await _pump(tester, const CatalogsScreen());
    expect(find.text('General consultation'), findsOneWidget);
    expect(find.text('Dressing'), findsOneWidget);
    // Only the facility-scoped item carries a toggle; the org-wide
    // item is read-only for a scoped grant.
    expect(find.byType(Switch), findsOneWidget);

    await tester.tap(find.text('Add service'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Service name'),
      'Injection',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Code'), 'INJ');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Price (৳)'),
      '200',
    );
    await _tapSave(tester);
    final post = requests.lastWhere((r) => r.method == 'POST');
    final body = jsonDecode(post.body) as Map<String, dynamic>;
    expect(body['facilityId'], 'fac-1');
    expect(body['priceMinor'], 20000);
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live duplicate code from server shows clean inline error',
      (tester) async {
    _liveSession(permissions: {'billing.create'});
    await _pump(tester, const CatalogsScreen());
    await tester.tap(find.text('Add service'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Service name'),
      'Surgery',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Code'), 'DUPX');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Price (৳)'),
      '1000',
    );
    await _tapSave(tester);
    expect(find.textContaining('That code is already used'), findsOneWidget);
    expect(find.text('Add service'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry gated by catalog read permission in live mode',
      (tester) async {
    _liveSession(permissions: {'patients.read', 'queue.manage'});
    Get.find<ShellController>().selectRole(ClinicRole.receptionist);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    await tester.scrollUntilVisible(find.text('Departments & rooms'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Services & tests'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry visible for live billing', (tester) async {
    _liveSession(permissions: {'billing.create'});
    Get.find<ShellController>().selectRole(ClinicRole.billing);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    await tester.scrollUntilVisible(find.text('Services & tests'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Services & tests'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('conflict error mapping is clean', (tester) async {
    await _pump(tester, const Scaffold(body: SizedBox.shrink()));
    expect(
      catalogErrorMessage(
        const ApiException(
          statusCode: 409,
          message: 'service code already exists',
          code: 'service_code_exists',
        ),
      ),
      contains('already used'),
    );
    expect(
      catalogErrorMessage(
        const ApiException(
          statusCode: 409,
          message: 'changed',
          code: 'version_conflict',
        ),
      ),
      contains('changed by someone else'),
    );
    expect(
      catalogErrorMessage(
        const ApiException(statusCode: 403, message: 'forbidden'),
      ),
      contains('Not available'),
    );
    expect(
      catalogErrorMessage(
        const ApiException(statusCode: 404, message: 'not found'),
      ),
      contains('not found'),
    );
  });
}
