import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/practitioner_repository.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/practitioners_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _practitionerJson() => {
      'id': 'prac-1',
      'fullName': 'Dr. Farhana Rahman Chowdhury',
      'title': 'MBBS, FCPS',
      'specialty': 'Medicine',
      'registrationNumber': 'BMDC-48213',
      'phone': '01712-000111',
      'email': 'farhana@clinic.test',
      'consultationFeeMinor': 80000,
      'consultationFeeCurrency': 'BDT',
      'status': 'active',
      'version': 3,
    };

Map<String, dynamic> _detailJson() => {
      ..._practitionerJson(),
      'credentials': const [],
      'assignments': [
        {
          'id': 'asg-1',
          'facilityId': 'fac-1',
          'departmentId': 'dept-1',
          'roomId': 'room-1',
          'isPrimary': true,
        },
      ],
      'availability': [
        {
          'id': 'av-1',
          'facilityId': 'fac-1',
          'dayOfWeek': 6,
          'startsAt': '10:00',
          'endsAt': '13:00',
          'slotMinutes': 15,
          'maxPatients': 20,
          'effectiveFrom': null,
          'effectiveTo': null,
        },
      ],
      'exceptions': [
        {
          'id': 'ex-1',
          'facilityId': null,
          'kind': 'leave',
          'startsOn': '2026-12-27',
          'endsOn': '2026-12-29',
          'startsAt': null,
          'endsAt': null,
          'reason': 'Family leave',
        },
      ],
      'capacityRules': [
        {
          'id': 'cap-1',
          'facilityId': 'fac-1',
          'maxPerSession': 20,
          'maxPerDay': 40,
          'effectiveFrom': null,
          'effectiveTo': null,
        },
      ],
    };

MockClient _liveClient({List<http.Request>? requests}) {
  return MockClient((request) async {
    requests?.add(request);
    final path = request.url.path;
    Object body;
    if (path == '/api/v1/practitioners' && request.method == 'GET') {
      body = {
        'items': [_practitionerJson()],
        'total': 1,
        'page': 1,
        'pageSize': 50,
      };
    } else if (path == '/api/v1/practitioners/prac-1' &&
        request.method == 'GET') {
      body = _detailJson();
    } else if (path == '/api/v1/departments') {
      body = [
        {'id': 'dept-1', 'facilityId': 'fac-1', 'name': 'Medicine'},
      ];
    } else if (path == '/api/v1/rooms') {
      body = [
        {
          'id': 'room-1',
          'facilityId': 'fac-1',
          'departmentId': 'dept-1',
          'name': 'Room 3',
        },
      ];
    } else if (path.endsWith('/assignments') && request.method == 'POST') {
      body = {
        'id': 'asg-2',
        'facilityId': 'fac-1',
        'departmentId': null,
        'roomId': null,
        'isPrimary': false,
      };
    } else if (path.contains('/availability') &&
        (request.method == 'POST' || request.method == 'PATCH')) {
      body = {
        'id': 'av-2',
        'facilityId': 'fac-1',
        'dayOfWeek': 0,
        'startsAt': '10:00',
        'endsAt': '13:00',
        'slotMinutes': 15,
        'maxPatients': null,
      };
    } else if (path.endsWith('/exceptions') && request.method == 'POST') {
      body = {
        'id': 'ex-2',
        'facilityId': null,
        'kind': 'leave',
        'startsOn': '2026-12-27',
        'endsOn': '2026-12-27',
        'startsAt': null,
        'endsAt': null,
        'reason': null,
      };
    } else if (path.endsWith('/capacity-rules') && request.method == 'PUT') {
      body = {
        'id': 'cap-2',
        'facilityId': null,
        'maxPerSession': 10,
        'maxPerDay': 25,
        'effectiveFrom': null,
        'effectiveTo': null,
      };
    } else if (request.method == 'DELETE') {
      body = {'ok': true};
    } else if (path == '/api/v1/practitioners' && request.method == 'POST') {
      body = _practitionerJson();
    } else if (path == '/api/v1/practitioners/prac-1' &&
        request.method == 'PATCH') {
      body = {..._practitionerJson(), 'version': 4};
    } else {
      return http.Response(jsonEncode({'message': 'not found'}), 404);
    }
    return http.Response(jsonEncode(body), 200);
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

void _liveSession(Set<String> permissions) {
  final session = SessionController(
    config: const ApiConfig(
      baseUrl: 'http://192.168.1.10:3000',
      demoMode: false,
    ),
    store: MemoryKeyValueStore(),
    httpClient: _liveClient(),
  )
    ..user = SessionUser(
      userId: 'u1',
      email: 'admin@clinic.test',
      displayName: 'Admin',
      organizationId: 'org-1',
      membershipId: 'm1',
      roles: [
        RoleAssignment(
          role: 'clinic_administrator',
          facilityId: null,
          permissions: permissions,
        ),
      ],
    )
    ..facilities = const [Facility(id: 'fac-1', name: 'Main Chamber')]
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

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  group('practitioner mapping', () {
    test('detail json maps profile and every sub-resource', () {
      final p = practitionerFromJson(_detailJson());
      expect(p.fullName, 'Dr. Farhana Rahman Chowdhury');
      expect(p.initials, 'FC');
      expect(p.version, 3);
      expect(p.assignments.single.isPrimary, isTrue);
      expect(p.availability.single.dayOfWeek, 6); // Saturday
      expect(p.exceptions.single.isWholeDay, isTrue);
      expect(p.capacityRules.single.maxPerDay, 40);
    });
  });

  group('practitioner repository', () {
    test('list/detail/create/update hit the backend shapes', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final list = await repos.practitionerList(
        query: 'farhana',
        facilityId: 'fac-1',
      );
      expect(list.single.specialty, 'Medicine');
      expect(requests.last.url.path, '/api/v1/practitioners');
      expect(requests.last.url.queryParameters['query'], 'farhana');
      expect(requests.last.url.queryParameters['facilityId'], 'fac-1');

      final detail = await repos.practitionerDetail('prac-1');
      expect(detail.availability.single.startsAt, '10:00');

      await repos.createPractitioner(
        fullName: 'Dr. New Doctor',
        specialty: 'Medicine',
        consultationFeeMinor: 70000,
      );
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.method, 'POST');
      expect(body['consultationFeeCurrency'], 'BDT');
      expect(body.containsKey('status'), isFalse);

      await repos.updatePractitioner(
        'prac-1',
        version: 3,
        fullName: 'Dr. Farhana Rahman Chowdhury',
        status: 'on_leave',
      );
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.method, 'PATCH');
      expect(body['version'], 3);
      expect(body['status'], 'on_leave');
    });

    test('assignment/availability/exception/capacity writes', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      await repos.addPractitionerAssignment(
        'prac-1',
        facilityId: 'fac-1',
        departmentId: 'dept-1',
        roomId: 'room-1',
        isPrimary: true,
      );
      expect(
        requests.last.url.path,
        '/api/v1/practitioners/prac-1/assignments',
      );

      await repos.addPractitionerAvailability(
        'prac-1',
        facilityId: 'fac-1',
        dayOfWeek: 6,
        startsAt: '10:00',
        endsAt: '13:00',
        maxPatients: 20,
      );
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['dayOfWeek'], 6);

      await repos.updatePractitionerAvailability(
        'prac-1',
        'av-1',
        startsAt: '11:00',
        endsAt: '14:00',
      );
      expect(requests.last.method, 'PATCH');
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body.containsKey('facilityId'), isFalse);
      expect(body.containsKey('dayOfWeek'), isFalse);

      await repos.addPractitionerException(
        'prac-1',
        kind: 'leave',
        startsOn: '2026-12-27',
        endsOn: '2026-12-29',
      );
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['facilityId'], isNull);
      expect(body['startsAt'], isNull);

      final rule = await repos.setPractitionerCapacityRule(
        'prac-1',
        maxPerSession: 10,
        maxPerDay: 25,
      );
      expect(requests.last.method, 'PUT');
      expect(
        requests.last.url.path,
        '/api/v1/practitioners/prac-1/capacity-rules',
      );
      expect(rule.maxPerDay, 25);

      await repos.deletePractitionerAssignment('prac-1', 'asg-1');
      await repos.deletePractitionerAvailability('prac-1', 'av-1');
      await repos.deletePractitionerException('prac-1', 'ex-1');
      expect(
        requests.where((r) => r.method == 'DELETE').length,
        3,
      );
    });
  });

  group('demo practitioners', () {
    test('local mutations stay on device and round-trip', () {
      final demo = DemoPractitioners.instance;
      final created = demo.create(
        fullName: 'Dr. Test Doctor',
        specialty: 'Medicine',
        consultationFeeMinor: 50000,
      );
      demo.addAssignment(
        created.id,
        facilityId: 'demo-fac-main',
        departmentId: 'demo-dept-medicine',
        roomId: 'demo-room-3',
        isPrimary: true,
      );
      demo.addAvailability(
        created.id,
        facilityId: 'demo-fac-main',
        dayOfWeek: 6,
        startsAt: '10:00',
        endsAt: '13:00',
      );
      demo.addException(
        created.id,
        kind: 'leave',
        startsOn: '2026-12-27',
        endsOn: '2026-12-27',
      );
      demo.setCapacityRule(created.id, maxPerSession: 10, maxPerDay: 20);
      demo.setCapacityRule(created.id, maxPerSession: 12, maxPerDay: 24);

      var detail = demo.detail(created.id)!;
      expect(detail.assignments.single.roomId, 'demo-room-3');
      expect(detail.availability.single.dayOfWeek, 6);
      expect(detail.exceptions.single.kind, 'leave');
      expect(detail.capacityRules.single.maxPerSession, 12);

      demo.deleteAssignment(created.id, detail.assignments.single.id);
      demo.deleteAvailability(created.id, detail.availability.single.id);
      demo.deleteException(created.id, detail.exceptions.single.id);
      detail = demo.detail(created.id)!;
      expect(detail.assignments, isEmpty);
      expect(detail.availability, isEmpty);
      expect(detail.exceptions, isEmpty);
      expect(demo.list('test doctor').single.id, created.id);
    });
  });

  testWidgets('demo admin: list, add action, detail sections, no overflow',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const PractitionersScreen(), textScale: 1.4);
    expect(tester.takeException(), isNull);
    expect(find.text('Demo data'), findsOneWidget);
    expect(find.text('Dr. Farhana Rahman Chowdhury'), findsOneWidget);
    expect(find.text('Add practitioner'), findsOneWidget);

    await tester.tap(find.text('Dr. Farhana Rahman Chowdhury'));
    await tester.pumpAndSettle();
    expect(find.text('Facility assignment'), findsOneWidget);
    expect(find.text('Main Chamber'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Weekly availability'),
      300,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Saturday'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Leave & exceptions'), 300);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Capacity rules'), 300);
    await tester.pumpAndSettle();
    expect(find.textContaining('Max per day: 40'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo doctor: read-only list, no management actions',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.doctor);
    await _pump(tester, const PractitionersScreen());
    expect(find.textContaining('Only an administrator'), findsOneWidget);
    expect(find.text('Add practitioner'), findsNothing);
    expect(find.text('Dr. Farhana Rahman Chowdhury'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bangla labels render', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const PractitionersScreen(),
      locale: const Locale('bn', 'BD'),
    );
    expect(find.text('ডাক্তারগণ'), findsOneWidget);
    expect(find.text('ডাক্তার যোগ করুন'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live without patients.read sees permission state',
      (tester) async {
    _liveSession({'facility.manage'});
    await _pump(tester, const PractitionersScreen());
    expect(find.textContaining('administrators'), findsOneWidget);
    expect(find.text('Dr. Farhana Rahman Chowdhury'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live patients.read only: API list, read-only', (tester) async {
    _liveSession({'patients.read'});
    await _pump(tester, const PractitionersScreen());
    expect(find.text('Dr. Farhana Rahman Chowdhury'), findsOneWidget);
    expect(find.text('Demo data'), findsNothing);
    expect(find.text('Add practitioner'), findsNothing);
    expect(find.textContaining('Only an administrator'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live admin detail shows management actions', (tester) async {
    _liveSession({'patients.read', 'facility.manage'});
    await _pump(
      tester,
      const PractitionerDetailScreen(practitionerId: 'prac-1'),
    );
    expect(find.text('Edit practitioner'), findsOneWidget);
    expect(find.text('Assign facility'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Weekly availability'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Add time'), findsOneWidget);
    expect(find.textContaining('Saturday'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Capacity rules'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Set capacity'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
