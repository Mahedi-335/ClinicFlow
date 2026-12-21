import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/staff_models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/staff_repository.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _memberJson({
  String membershipId = 'm-other',
  String displayName = 'Arif Hossain',
  String status = 'active',
}) =>
    {
      'membershipId': membershipId,
      'userId': 'u-$membershipId',
      'email': 'arif@clinic.test',
      'displayName': displayName,
      'status': status,
      'roles': [
        {'role': 'receptionist', 'facilityId': 'fac-1'},
        {'role': 'auditor', 'facilityId': null},
      ],
    };

MockClient _liveClient({List<http.Request>? requests}) {
  var otherStatus = 'active';
  return MockClient((request) async {
    requests?.add(request);
    final path = request.url.path;
    Object body;
    if (path == '/api/v1/users' && request.method == 'GET') {
      body = [
        {
          'membershipId': 'm-self',
          'userId': 'u-self',
          'email': 'admin@clinic.test',
          'displayName': 'Admin User',
          'status': 'active',
          'roles': [
            {'role': 'clinic_administrator', 'facilityId': null},
          ],
        },
        _memberJson(status: otherStatus),
      ];
    } else if (path == '/api/v1/users/invite' && request.method == 'POST') {
      body = {'membershipId': 'm-new', 'status': 'invited'};
    } else if (path == '/api/v1/users/m-other/roles' &&
        request.method == 'PUT') {
      body = (jsonDecode(request.body) as Map<String, dynamic>)['assignments'];
    } else if (path.startsWith('/api/v1/users/m-other/') &&
        request.method == 'POST') {
      otherStatus = switch (path.split('/').last) {
        'suspend' => 'suspended',
        'revoke' => 'revoked',
        _ => 'active',
      };
      body = {'id': 'm-other', 'status': otherStatus};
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

void _liveSession(
  Set<String> permissions, {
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

Future<void> _openMenu(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip(name));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    Get.reset();
    DemoStaff.instance.reset();
  });
  tearDown(() => Get.reset());

  group('staff mapping', () {
    test('member json maps status and facility-scoped roles', () {
      final member = staffMemberFromJson(_memberJson(status: 'suspended'));
      expect(member.membershipId, 'm-other');
      expect(member.isSuspended, isTrue);
      expect(member.initials, 'AH');
      expect(member.roles.first.facilityId, 'fac-1');
      expect(member.roles.last.facilityId, isNull);
      expect(
        member.roles.first.toJson(),
        {'role': 'receptionist', 'facilityId': 'fac-1'},
      );
    });

    test('owner and patient are never assignable from the UI', () {
      expect(staffAssignableRoles, isNot(contains('organization_owner')));
      expect(staffAssignableRoles, isNot(contains('patient')));
      expect(
        const StaffRoleAssignment(role: 'organization_owner').isAssignable,
        isFalse,
      );
    });
  });

  group('staff repository', () {
    test('list/invite/roles/status hit the backend shapes', () async {
      final requests = <http.Request>[];
      final repos = _repos(_liveClient(requests: requests));

      final list = await repos.staffList();
      expect(list.length, 2);
      expect(requests.last.method, 'GET');
      expect(requests.last.url.path, '/api/v1/users');

      await repos.inviteStaff(
        email: 'new@clinic.test',
        displayName: 'New Nurse',
        role: 'nurse',
        facilityId: 'fac-2',
      );
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.url.path, '/api/v1/users/invite');
      expect(body['facilityId'], 'fac-2');

      await repos.inviteStaff(
        email: 'all@clinic.test',
        displayName: 'All Facilities',
        role: 'doctor',
      );
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body.containsKey('facilityId'), isTrue);
      expect(body['facilityId'], isNull);

      final roles = await repos.assignStaffRoles('m-other', const [
        StaffRoleAssignment(role: 'doctor', facilityId: 'fac-1'),
        StaffRoleAssignment(role: 'auditor'),
      ]);
      expect(requests.last.method, 'PUT');
      expect(requests.last.url.path, '/api/v1/users/m-other/roles');
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['assignments'], [
        {'role': 'doctor', 'facilityId': 'fac-1'},
        {'role': 'auditor', 'facilityId': null},
      ]);
      expect(roles.length, 2);

      expect(await repos.suspendStaff('m-other'), 'suspended');
      expect(requests.last.url.path, '/api/v1/users/m-other/suspend');
      expect(await repos.reactivateStaff('m-other'), 'active');
      expect(requests.last.url.path, '/api/v1/users/m-other/reactivate');
      expect(await repos.revokeStaff('m-other'), 'revoked');
      expect(requests.last.url.path, '/api/v1/users/m-other/revoke');
    });
  });

  group('demo staff', () {
    test('local mutations mirror backend rules', () {
      final demo = DemoStaff.instance;
      expect(demo.list().length, 6);

      final invited = demo.invite(
        email: 'new@demo.clinic',
        displayName: 'New Nurse',
        role: 'nurse',
        facilityId: 'demo-fac-north',
      );
      expect(invited.isInvited, isTrue);
      expect(invited.roles.single.facilityId, 'demo-fac-north');

      // Re-inviting a suspended member replaces the role, like live.
      final reinvited = demo.invite(
        email: 'sharmin@demo.clinic',
        displayName: 'Sharmin Akter',
        role: 'nurse',
      );
      expect(reinvited.isInvited, isTrue);
      expect(reinvited.roles.single.facilityId, isNull);

      // An active member cannot be invited again.
      expect(
        () => demo.invite(
          email: 'arif@demo.clinic',
          displayName: 'Arif Hossain',
          role: 'receptionist',
        ),
        throwsStateError,
      );

      demo.assignRoles('demo-staff-reception', const [
        StaffRoleAssignment(
          role: 'receptionist',
          facilityId: 'demo-fac-main',
        ),
        StaffRoleAssignment(role: 'auditor'),
      ]);
      final arif = demo
          .list()
          .singleWhere((m) => m.membershipId == 'demo-staff-reception');
      expect(arif.roles.length, 2);

      demo.setStatus('demo-staff-reception', 'suspended');
      demo.setStatus('demo-staff-reception', 'active');
      demo.setStatus('demo-staff-reception', 'revoked');
      expect(
        demo
            .list()
            .singleWhere((m) => m.membershipId == 'demo-staff-reception')
            .isRevoked,
        isTrue,
      );

      // Self suspend/revoke refused, exactly like the backend 409.
      expect(
        () => demo.setStatus(DemoStaff.selfMembershipId, 'suspended'),
        throwsStateError,
      );
      expect(
        () => demo.setStatus(DemoStaff.selfMembershipId, 'revoked'),
        throwsStateError,
      );
    });
  });

  testWidgets('demo admin: list, self block, suspend with confirm',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const StaffScreen(), textScale: 1.4);
    expect(tester.takeException(), isNull);
    expect(find.text('Demo data'), findsOneWidget);
    expect(find.text('Demo Administrator'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(
      find.text('You cannot suspend or revoke yourself.'),
      findsOneWidget,
    );
    expect(find.textContaining('Receptionist · Main Chamber'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Invite staff member'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Suspended'), findsOneWidget);
    expect(find.text('Invited'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Own row: edit roles only, never suspend/revoke.
    await tester.scrollUntilVisible(find.text('Demo Administrator'), -300);
    await tester.pumpAndSettle();
    await _openMenu(tester, 'Demo Administrator');
    expect(find.text('Edit roles & access'), findsOneWidget);
    expect(find.text('Suspend'), findsNothing);
    expect(find.text('Revoke access'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // Suspend Arif through the confirm dialog.
    await _openMenu(tester, 'Arif Hossain');
    expect(find.text('Edit roles & access'), findsOneWidget);
    expect(find.text('Revoke access'), findsOneWidget);
    await tester.tap(find.text('Suspend'));
    await tester.pumpAndSettle();
    expect(find.text('Suspend Arif Hossain?'), findsOneWidget);
    expect(find.textContaining('signed out everywhere'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Suspend'));
    await tester.pumpAndSettle();
    expect(find.text('Suspended'), findsNWidgets(2));
    expect(
      DemoStaff.instance
          .list()
          .singleWhere((m) => m.displayName == 'Arif Hossain')
          .isSuspended,
      isTrue,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo admin: edit roles adds a second assignment',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const StaffScreen());
    await _openMenu(tester, 'Arif Hossain');
    await tester.tap(find.text('Edit roles & access'));
    await tester.pumpAndSettle();
    expect(find.text('Role 1'), findsOneWidget);
    expect(find.text('Facility access'), findsOneWidget);
    expect(find.text('Main Chamber'), findsWidgets);

    await tester.tap(find.text('Add role'));
    await tester.pumpAndSettle();
    expect(find.text('Role 2'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final arif = DemoStaff.instance
        .list()
        .singleWhere((m) => m.displayName == 'Arif Hossain');
    expect(arif.roles.length, 2);
    expect(find.textContaining('Receptionist · All facilities'), findsWidgets);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo admin: invite adds an invited member', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(tester, const StaffScreen());
    await tester.scrollUntilVisible(find.text('Invite staff member'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Invite staff member'));
    await tester.pumpAndSettle();
    expect(find.text('Facility access'), findsOneWidget);
    expect(find.text('All facilities'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'New Nurse',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'new@demo.clinic',
    );
    await tester.tap(find.text('All facilities'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('North Branch').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();

    final invited = DemoStaff.instance
        .list()
        .singleWhere((m) => m.email == 'new@demo.clinic');
    expect(invited.isInvited, isTrue);
    expect(invited.roles.single.facilityId, 'demo-fac-north');
    await tester.scrollUntilVisible(find.text('New Nurse'), 300);
    await tester.pumpAndSettle();
    expect(find.text('New Nurse'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo doctor: clean permission state, no list or invite',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.doctor);
    await _pump(tester, const StaffScreen());
    expect(find.textContaining('administrators'), findsOneWidget);
    expect(find.text('Arif Hossain'), findsNothing);
    expect(find.text('Invite staff member'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bangla labels render', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const StaffScreen(),
      locale: const Locale('bn', 'BD'),
    );
    expect(find.text('কর্মী ও ভূমিকা'), findsOneWidget);
    expect(find.text('আপনি'), findsOneWidget);
    expect(find.textContaining('রিসেপশনিস্ট'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('কর্মী আমন্ত্রণ জানান'), 300);
    await tester.pumpAndSettle();
    expect(find.text('কর্মী আমন্ত্রণ জানান'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live without users.manage sees permission state',
      (tester) async {
    _liveSession({'patients.read'});
    await _pump(tester, const StaffScreen());
    expect(find.textContaining('administrators'), findsOneWidget);
    expect(find.text('Arif Hossain'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live facility-scoped users.manage is not enough',
      (tester) async {
    _liveSession({'users.manage', 'roles.manage'}, grantFacilityId: 'fac-1');
    await _pump(tester, const StaffScreen());
    expect(find.textContaining('administrators'), findsOneWidget);
    expect(find.text('Arif Hossain'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live users.manage without roles.manage: status only',
      (tester) async {
    _liveSession({'users.manage'});
    await _pump(tester, const StaffScreen());
    expect(find.text('Arif Hossain'), findsOneWidget);
    expect(find.text('Demo data'), findsNothing);
    expect(find.textContaining('only an administrator'), findsOneWidget);
    await _openMenu(tester, 'Arif Hossain');
    expect(find.text('Edit roles & access'), findsNothing);
    expect(find.text('Suspend'), findsOneWidget);
    expect(find.text('Revoke access'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live admin suspends through the API with confirm',
      (tester) async {
    final requests = <http.Request>[];
    _liveSession({'users.manage', 'roles.manage'}, requests: requests);
    await _pump(tester, const StaffScreen());
    expect(find.text('You'), findsOneWidget);
    await _openMenu(tester, 'Arif Hossain');
    expect(find.text('Edit roles & access'), findsOneWidget);
    await tester.tap(find.text('Suspend'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Suspend'));
    await tester.pumpAndSettle();
    expect(
      requests.any(
        (r) =>
            r.method == 'POST' && r.url.path == '/api/v1/users/m-other/suspend',
      ),
      isTrue,
    );
    expect(find.text('Suspended'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry follows users.manage in live mode', (tester) async {
    _liveSession({'users.manage', 'roles.manage'});
    Get.find<ShellController>().selectRole(ClinicRole.doctor);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    await tester.scrollUntilVisible(find.text('Staff & roles'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Staff & roles'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more entry hidden without users.manage in live mode',
      (tester) async {
    _liveSession({'patients.read'});
    Get.find<ShellController>().selectRole(ClinicRole.doctor);
    await _pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: MoreScreen())),
    );
    expect(find.text('Staff & roles'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
