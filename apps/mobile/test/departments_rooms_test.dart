import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/facility_repository.dart';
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
  var departments = <Map<String, dynamic>>[
    {
      'id': 'dept-med',
      'facilityId': 'fac-1',
      'name': 'Medicine',
      'code': 'MED',
    },
    {
      'id': 'dept-card',
      'facilityId': 'fac-2',
      'name': 'Cardiology',
      'code': 'CARD',
    },
  ];
  var rooms = <Map<String, dynamic>>[
    {
      'id': 'room-3',
      'facilityId': 'fac-1',
      'departmentId': 'dept-med',
      'name': 'Room 3',
      'code': 'R3',
    },
    {
      'id': 'room-wait',
      'facilityId': 'fac-1',
      'departmentId': null,
      'name': 'Waiting area',
      'code': 'WAIT',
    },
    {
      'id': 'room-n1',
      'facilityId': 'fac-2',
      'departmentId': 'dept-card',
      'name': 'Room N1',
      'code': 'N1',
    },
  ];

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  return MockClient((request) async {
    requests?.add(request);
    final path = request.url.path;
    final facilityId = request.url.queryParameters['facilityId'];
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;

    if (path == '/api/v1/departments' && request.method == 'GET') {
      return json([
        for (final d in departments)
          if (facilityId == null || d['facilityId'] == facilityId) d,
      ]);
    }
    if (path == '/api/v1/rooms' && request.method == 'GET') {
      return json([
        for (final r in rooms)
          if (facilityId == null || r['facilityId'] == facilityId) r,
      ]);
    }
    if (path == '/api/v1/departments' && request.method == 'POST') {
      // Backend unique (facility, code) conflict, not in the list
      // the client loaded (e.g. added by someone else meanwhile).
      if (body['code'] == 'DUP') {
        return json({'message': 'duplicate key value violates unique'}, 409);
      }
      final department = {
        'id': 'dept-new',
        'facilityId': body['facilityId'],
        'name': body['name'],
        'code': body['code'],
      };
      departments = [...departments, department];
      return json(department);
    }
    if (path == '/api/v1/rooms' && request.method == 'POST') {
      final room = {
        'id': 'room-new',
        'facilityId': body['facilityId'],
        'departmentId': body['departmentId'],
        'name': body['name'],
        'code': body['code'],
      };
      rooms = [...rooms, room];
      return json(room);
    }
    if (path.startsWith('/api/v1/departments/') && request.method == 'PATCH') {
      final id = path.split('/').last;
      departments = [
        for (final d in departments)
          if (d['id'] == id) {...d, ...body} else d,
      ];
      return json(departments.singleWhere((d) => d['id'] == id));
    }
    if (path.startsWith('/api/v1/rooms/') && request.method == 'PATCH') {
      final id = path.split('/').last;
      rooms = [
        for (final r in rooms)
          if (r['id'] == id) {...r, ...body} else r,
      ];
      return json(rooms.singleWhere((r) => r['id'] == id));
    }
    if (path.startsWith('/api/v1/departments/') && request.method == 'DELETE') {
      final id = path.split('/').last;
      departments = [
        for (final d in departments)
          if (d['id'] != id) d,
      ];
      return json({'ok': true});
    }
    if (path.startsWith('/api/v1/rooms/') && request.method == 'DELETE') {
      final id = path.split('/').last;
      rooms = [
        for (final r in rooms)
          if (r['id'] != id) r,
      ];
      return json({'ok': true});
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
  bool noFacilities = false,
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
      email: 'admin@clinic.test',
      displayName: 'Admin User',
      organizationId: 'org-1',
      membershipId: 'm-self',
      roles: [
        RoleAssignment(
          role: 'clinic_administrator',
          facilityId: grantFacilityId,
          permissions: permissions,
        ),
      ],
    )
    ..facilities = noFacilities
        ? const []
        : const [
            Facility(id: 'fac-1', name: 'Main Chamber'),
            Facility(id: 'fac-2', name: 'North Branch'),
          ]
    ..facilityId = noFacilities ? null : 'fac-1';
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

Future<void> _openMenu(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip(name));
  await tester.pumpAndSettle();
}

Future<void> _drainSnack(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    Get.reset();
    DemoFacilityStructure.instance.reset();
  });
  tearDown(() => Get.reset());

  group('facility mapping', () {
    test('department and room json map, room department optional', () {
      final department = departmentFromJson(const {
        'id': 'd1',
        'facilityId': 'f1',
        'name': 'Medicine',
        'code': 'MED',
      });
      expect(department.code, 'MED');
      final room = roomFromJson(const {
        'id': 'r1',
        'facilityId': 'f1',
        'departmentId': null,
        'name': 'Waiting area',
        'code': 'WAIT',
      });
      expect(room.departmentId, isNull);
      expect(room.copyWith(departmentId: 'd1').departmentId, 'd1');
      expect(
        room.copyWith(departmentId: 'd1').copyWith(clearDepartment: true),
        room,
      );
    });
  });

  group('facility repository', () {
    test('CRUD hits the backend shapes with facility filter', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final departments = await repos.departmentList(facilityId: 'fac-1');
      expect(departments.single.name, 'Medicine');
      expect(requests.last.url.path, '/api/v1/departments');
      expect(requests.last.url.queryParameters['facilityId'], 'fac-1');

      final rooms = await repos.roomList(facilityId: 'fac-1');
      expect(rooms.length, 2);
      expect(rooms.last.departmentId, isNull);
      expect(requests.last.url.path, '/api/v1/rooms');

      final created = await repos.createDepartment(
        facilityId: 'fac-1',
        name: ' Surgery ',
        code: ' SURG ',
      );
      expect(created.name, 'Surgery');
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.method, 'POST');
      expect(body, {'facilityId': 'fac-1', 'name': 'Surgery', 'code': 'SURG'});

      await repos.updateDepartment('dept-med', name: 'General', code: 'GEN');
      expect(requests.last.method, 'PATCH');
      expect(requests.last.url.path, '/api/v1/departments/dept-med');
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body, {'name': 'General', 'code': 'GEN'});

      final room = await repos.createRoom(
        facilityId: 'fac-1',
        name: 'Room 9',
        code: 'R9',
        departmentId: 'dept-med',
      );
      expect(room.departmentId, 'dept-med');
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['departmentId'], 'dept-med');

      await repos.updateRoom(
        'room-3',
        name: 'Room 3A',
        code: 'R3A',
        departmentId: 'dept-med',
      );
      expect(requests.last.method, 'PATCH');
      expect(requests.last.url.path, '/api/v1/rooms/room-3');

      await repos.deleteRoom('room-3');
      expect(requests.last.method, 'DELETE');
      expect(requests.last.url.path, '/api/v1/rooms/room-3');

      await repos.deleteDepartment('dept-med');
      expect(requests.last.method, 'DELETE');
      expect(requests.last.url.path, '/api/v1/departments/dept-med');
    });
  });

  group('demo structure', () {
    test('local mutations mirror backend rules', () {
      final demo = DemoFacilityStructure.instance;
      expect(demo.departments('demo-fac-main').length, 4);
      expect(demo.rooms('demo-fac-main').length, 6);
      expect(demo.departments('demo-fac-north').single.name, 'Cardiology');

      // Code unique per facility, case-insensitive; same code in
      // another facility is fine.
      expect(
        () => demo.createDepartment(
          facilityId: 'demo-fac-main',
          name: 'Medical',
          code: 'med',
        ),
        throwsStateError,
      );
      final north = demo.createDepartment(
        facilityId: 'demo-fac-north',
        name: 'Medicine',
        code: 'MED',
      );
      expect(north.facilityId, 'demo-fac-north');

      final room = demo.createRoom(
        facilityId: 'demo-fac-main',
        name: 'Room 9',
        code: 'R9',
      );
      expect(room.departmentId, isNull);
      demo.updateRoom(
        room.id,
        name: 'Room 9',
        code: 'R9',
        departmentId: 'demo-dept-medicine',
      );
      expect(
        demo
            .rooms('demo-fac-main')
            .singleWhere((r) => r.id == room.id)
            .departmentId,
        'demo-dept-medicine',
      );

      // Deleting a department keeps its rooms (backend behaviour).
      demo.deleteDepartment('demo-dept-medicine');
      expect(
        demo.rooms('demo-fac-main').where(
              (r) => r.departmentId == 'demo-dept-medicine',
            ),
        isNotEmpty,
      );
      demo.deleteRoom(room.id);
      expect(
        demo.rooms('demo-fac-main').any((r) => r.id == room.id),
        isFalse,
      );
    });
  });

  testWidgets('demo admin: list, counts, facility switch, large text',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const DepartmentsRoomsScreen(), textScale: 1.4);
    expect(tester.takeException(), isNull);
    expect(find.text('Demo data'), findsOneWidget);
    expect(find.text('4 departments · 6 rooms'), findsOneWidget);
    expect(find.text('Medicine'), findsOneWidget);
    expect(find.text('Room 3'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Waiting area'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Other rooms'), findsOneWidget);
    expect(find.text('Waiting area'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Main Chamber'), -300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main Chamber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('North Branch').last);
    await tester.pumpAndSettle();
    expect(find.text('1 department · 1 room'), findsOneWidget);
    expect(find.text('Cardiology'), findsOneWidget);
    expect(find.text('Room N1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo admin: add department, duplicate code blocked',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const DepartmentsRoomsScreen());
    await tester.scrollUntilVisible(find.text('Add department'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add department'));
    await tester.pumpAndSettle();
    expect(find.text('Facility: Main Chamber'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Department name'),
      'Surgery',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Code'),
      'MED',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('That code is already used'),
      findsOneWidget,
    );
    expect(
      DemoFacilityStructure.instance
          .departments('demo-fac-main')
          .any((d) => d.name == 'Surgery'),
      isFalse,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Code'),
      'SURG',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      DemoFacilityStructure.instance
          .departments('demo-fac-main')
          .any((d) => d.name == 'Surgery' && d.code == 'SURG'),
      isTrue,
    );
    await tester.scrollUntilVisible(find.text('Surgery'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Surgery'), findsOneWidget);
    expect(find.text('No rooms in this department yet.'), findsWidgets);
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo admin: add room under department, edit room',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const DepartmentsRoomsScreen());
    await _openMenu(tester, 'Medicine');
    // Menu item plus the Other rooms header action.
    expect(find.text('Add room'), findsNWidgets(2));
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Add room').last);
    await tester.pumpAndSettle();
    // Department is preset from the department menu.
    expect(find.text('Medicine'), findsWidgets);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Room name'),
      'Room 9',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Code'), 'R9');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final room = DemoFacilityStructure.instance
        .rooms('demo-fac-main')
        .singleWhere((r) => r.name == 'Room 9');
    expect(room.departmentId, 'demo-dept-medicine');
    await _drainSnack(tester);

    await tester.scrollUntilVisible(find.text('Room 9'), 200);
    await tester.pumpAndSettle();
    await _openMenu(tester, 'Room 9');
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit room'), findsOneWidget);
    // A room with a department cannot drop it here (backend limit).
    expect(find.text('No department'), findsNothing);
    expect(find.textContaining('cannot leave its department'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Room name'),
      'Room 9A',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      DemoFacilityStructure.instance
          .rooms('demo-fac-main')
          .any((r) => r.name == 'Room 9A'),
      isTrue,
    );
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo admin: delete department keeps rooms, delete room',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const DepartmentsRoomsScreen());
    await _openMenu(tester, 'Medicine');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Medicine?'), findsOneWidget);
    expect(find.textContaining('move to Other rooms'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Medicine'), findsNothing);
    expect(
      DemoFacilityStructure.instance.rooms('demo-fac-main').length,
      6,
    );
    await tester.scrollUntilVisible(find.text('Room 3'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Other rooms'), findsOneWidget);
    expect(find.text('Room 3'), findsOneWidget);
    await _drainSnack(tester);

    await _openMenu(tester, 'Room 3');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Room 3?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Room 3'), findsNothing);
    expect(
      DemoFacilityStructure.instance
          .rooms('demo-fac-main')
          .any((r) => r.name == 'Room 3'),
      isFalse,
    );
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo doctor: read-only list, no add or menus', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.doctor);
    await _pump(tester, const DepartmentsRoomsScreen());
    expect(find.text('Medicine'), findsOneWidget);
    expect(find.textContaining('Read-only for your role'), findsOneWidget);
    expect(find.text('Add department'), findsNothing);
    expect(find.byTooltip('Medicine'), findsNothing);
    expect(find.byTooltip('Room 3'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bangla labels render', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const DepartmentsRoomsScreen(),
      locale: const Locale('bn', 'BD'),
    );
    expect(find.text('বিভাগ ও কক্ষ'), findsOneWidget);
    expect(find.text('বিভাগসমূহ'), findsOneWidget);
    expect(find.text('ডেমো ডেটা'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('বিভাগ যোগ করুন'), 300);
    await tester.pumpAndSettle();
    expect(find.text('বিভাগ যোগ করুন'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live org-wide: edit department and delete room via API',
      (tester) async {
    final requests = <http.Request>[];
    _liveSession(permissions: {'facility.manage'}, requests: requests);
    await _pump(tester, const DepartmentsRoomsScreen());
    expect(find.text('Demo data'), findsNothing);
    expect(find.text('1 department · 2 rooms'), findsOneWidget);
    expect(find.text('Other rooms'), findsOneWidget);

    await _openMenu(tester, 'Medicine');
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Department name'),
      'General Medicine',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (r) =>
            r.method == 'PATCH' && r.url.path == '/api/v1/departments/dept-med',
      ),
      isTrue,
    );
    expect(find.text('General Medicine'), findsOneWidget);
    await _drainSnack(tester);

    await _openMenu(tester, 'Waiting area');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (r) => r.method == 'DELETE' && r.url.path == '/api/v1/rooms/room-wait',
      ),
      isTrue,
    );
    expect(find.text('Waiting area'), findsNothing);
    await _drainSnack(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live conflict: duplicate code shows clean inline error',
      (tester) async {
    _liveSession(permissions: {'facility.manage'});
    await _pump(tester, const DepartmentsRoomsScreen());
    await tester.tap(find.text('Add department'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Department name'),
      'Surgery',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Code'), 'DUP');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    // Sheet stays open with a plain message, no raw database text.
    expect(find.textContaining('That code is already used'), findsOneWidget);
    expect(find.textContaining('duplicate key'), findsNothing);
    expect(find.text('Add department'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live facility-scoped: add only in own facility', (tester) async {
    final requests = <http.Request>[];
    _liveSession(
      permissions: {'facility.manage'},
      grantFacilityId: 'fac-1',
      requests: requests,
    );
    await _pump(tester, const DepartmentsRoomsScreen());
    expect(
      find.textContaining('Editing and deleting need organization-wide'),
      findsOneWidget,
    );
    expect(find.text('Add department'), findsOneWidget);
    await _openMenu(tester, 'Medicine');
    expect(find.text('Add room'), findsNWidgets(2));
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    // Room rows have no menu at all for a scoped grant.
    expect(find.byTooltip('Room 3'), findsNothing);

    // Create works in the scoped facility.
    await tester.tap(find.text('Add department'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Department name'),
      'Surgery',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Code'),
      'SURG',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (r) => r.method == 'POST' && r.url.path == '/api/v1/departments',
      ),
      isTrue,
    );
    await _drainSnack(tester);

    // Another facility: read-only with the switch note.
    await tester.tap(find.text('Main Chamber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('North Branch').last);
    await tester.pumpAndSettle();
    expect(find.text('Cardiology'), findsOneWidget);
    expect(
      find.textContaining('only in your own facility'),
      findsOneWidget,
    );
    expect(find.text('Add department'), findsNothing);
    expect(find.byTooltip('Cardiology'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live without facility.manage: read-only state', (tester) async {
    _liveSession(permissions: {'patients.read'});
    await _pump(tester, const DepartmentsRoomsScreen());
    expect(find.text('Medicine'), findsOneWidget);
    expect(find.textContaining('Read-only for your role'), findsOneWidget);
    expect(find.text('Add department'), findsNothing);
    expect(find.byTooltip('Medicine'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live with no facility: clean setup state', (tester) async {
    _liveSession(permissions: {'facility.manage'}, noFacilities: true);
    await _pump(tester, const DepartmentsRoomsScreen());
    expect(find.text('No facility yet'), findsOneWidget);
    expect(find.textContaining('Finish facility setup'), findsOneWidget);
    expect(find.text('Add department'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry visible read-only in live mode', (tester) async {
    _liveSession(permissions: {'patients.read'});
    Get.find<ShellController>().selectRole(ClinicRole.doctor);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    await tester.scrollUntilVisible(find.text('Departments & rooms'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Departments & rooms'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('conflict error mapping is clean', (tester) async {
    await _pump(tester, const Scaffold(body: SizedBox.shrink()));
    expect(
      facilityErrorMessage(
        const ApiException(statusCode: 409, message: 'conflict'),
      ),
      contains('already used'),
    );
    expect(
      facilityErrorMessage(
        const ApiException(
          statusCode: 500,
          message: 'duplicate key value violates unique constraint',
        ),
      ),
      contains('already used'),
    );
    expect(
      facilityErrorMessage(
        const ApiException(statusCode: 403, message: 'forbidden'),
      ),
      contains('Read-only'),
    );
    expect(
      facilityErrorMessage(
        const ApiException(statusCode: 404, message: 'department not found'),
      ),
      contains('not found'),
    );
  });
}
