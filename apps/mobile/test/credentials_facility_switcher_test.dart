import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/practitioner_models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/practitioner_repository.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:clinicflow/features/more/practitioners_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _liveConfig = ApiConfig(
  baseUrl: 'http://192.168.1.10:3000',
  demoMode: false,
);

SessionUser _user(List<RoleAssignment> roles) => SessionUser(
      userId: 'u1',
      email: 'staff@clinic.test',
      displayName: 'Staff Member',
      organizationId: 'org-1',
      membershipId: 'm1',
      roles: roles,
    );

const _facilities = [
  Facility(id: 'fac-1', name: 'Main Chamber'),
  Facility(id: 'fac-2', name: 'North Branch'),
  Facility(id: 'fac-3', name: 'South Branch'),
];

/// Scoped grants for fac-1 + fac-2 only; fac-3 exists in the org
/// list but must never be switchable for this user.
List<RoleAssignment> _scopedRoles() => [
      const RoleAssignment(
        role: 'receptionist',
        facilityId: 'fac-1',
        permissions: {
          'patients.read',
          'appointments.manage',
          'queue.manage',
          'reports.read',
        },
      ),
      const RoleAssignment(
        role: 'receptionist',
        facilityId: 'fac-2',
        permissions: {
          'patients.read',
          'appointments.manage',
          'queue.manage',
          'reports.read',
        },
      ),
    ];

MockClient _clinicClient({List<http.Request>? requests}) {
  return MockClient((request) async {
    requests?.add(request);
    final path = request.url.path;
    Object body = const <String, dynamic>{};
    if (path == '/api/v1/auth/me') {
      body = {
        'userId': 'u1',
        'email': 'staff@clinic.test',
        'displayName': 'Staff Member',
        'organizationId': 'org-1',
        'membershipId': 'm1',
        'roles': [
          {
            'role': 'receptionist',
            'facilityId': 'fac-1',
            'permissions': ['patients.read', 'queue.manage', 'reports.read'],
          },
          {
            'role': 'receptionist',
            'facilityId': 'fac-2',
            'permissions': ['patients.read', 'queue.manage', 'reports.read'],
          },
        ],
      };
    } else if (path == '/api/v1/facilities') {
      body = [
        for (final f in _facilities) {'id': f.id, 'name': f.name},
      ];
    } else if (path.endsWith('/credentials') && request.method == 'POST') {
      body = {
        'id': 'cred-9',
        'credentialType': 'license',
        'credentialNumber': 'LIC-9',
        'issuingAuthority': 'DGHS',
        'issuedOn': '2024-01-01',
        'expiresOn': '2029-01-01',
        'verified': true,
      };
    } else if (path.contains('/credentials/') && request.method == 'PATCH') {
      body = {
        'id': 'cred-9',
        'credentialType': 'license',
        'credentialNumber': 'LIC-9',
        'issuingAuthority': null,
        'issuedOn': '2024-01-01',
        'expiresOn': null,
        'verified': false,
      };
    } else if (request.method == 'DELETE') {
      body = {'ok': true};
    } else if (path == '/api/v1/queues') {
      body = const [];
    } else if (path == '/api/v1/notifications') {
      body = const [];
    } else if (path == '/api/v1/practitioners') {
      body = {'items': const [], 'total': 0, 'page': 1, 'pageSize': 50};
    }
    return http.Response(jsonEncode(body), 200);
  });
}

SessionController _liveSession({
  MemoryKeyValueStore? store,
  List<http.Request>? requests,
  List<RoleAssignment>? roles,
  String? facilityId = 'fac-1',
}) {
  final session = SessionController(
    config: _liveConfig,
    store: store ?? MemoryKeyValueStore(),
    httpClient: _clinicClient(requests: requests),
  )
    ..user = _user(roles ?? _scopedRoles())
    ..facilities = _facilities
    ..facilityId = facilityId;
  return session;
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Locale locale = const Locale('en', 'US'),
}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GetMaterialApp(
      translations: ClinicTranslations(),
      locale: locale,
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  group('credential expiry status', () {
    final today = DateTime(2026, 12, 21);
    test('expired / soon / valid / none', () {
      expect(
        credentialExpiryStatus('2026-12-20', today: today),
        CredentialExpiry.expired,
      );
      // Expiry day itself is still valid, and counts as soon.
      expect(
        credentialExpiryStatus('2026-12-21', today: today),
        CredentialExpiry.expiringSoon,
      );
      expect(
        credentialExpiryStatus('2027-03-21', today: today),
        CredentialExpiry.expiringSoon,
      );
      expect(
        credentialExpiryStatus('2027-03-22', today: today),
        CredentialExpiry.valid,
      );
      expect(credentialExpiryStatus(null, today: today), CredentialExpiry.none);
      expect(credentialExpiryStatus('', today: today), CredentialExpiry.none);
      expect(
        credentialExpiryStatus('not-a-date', today: today),
        CredentialExpiry.none,
      );
    });
  });

  group('credential repository', () {
    test('add/edit/delete hit the backend shapes', () async {
      final requests = <http.Request>[];
      final repos = ApiRepositories(
        ClinicFlowApiClient(
          config: _liveConfig,
          client: _clinicClient(requests: requests),
          sleeper: (_) async {},
        ),
      );

      final added = await repos.addPractitionerCredential(
        'prac-1',
        credentialType: 'license',
        credentialNumber: ' LIC-9 ',
        issuingAuthority: 'DGHS',
        issuedOn: '2024-01-01',
        expiresOn: '2029-01-01',
        verified: true,
      );
      expect(added.id, 'cred-9');
      expect(requests.last.method, 'POST');
      expect(
        requests.last.url.path,
        '/api/v1/practitioners/prac-1/credentials',
      );
      var body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['credentialNumber'], 'LIC-9');
      expect(body['verified'], isTrue);

      await repos.updatePractitionerCredential(
        'prac-1',
        'cred-9',
        credentialType: 'license',
        credentialNumber: 'LIC-9',
        issuedOn: '2024-01-01',
      );
      expect(requests.last.method, 'PATCH');
      expect(
        requests.last.url.path,
        '/api/v1/practitioners/prac-1/credentials/cred-9',
      );
      body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      // Full replace: cleared optional fields are sent as null.
      expect(body['issuingAuthority'], isNull);
      expect(body['expiresOn'], isNull);
      expect(body['verified'], isFalse);

      await repos.deletePractitionerCredential('prac-1', 'cred-9');
      expect(requests.last.method, 'DELETE');
    });

    test('detail json maps credentials', () {
      final p = practitionerFromJson({
        'id': 'prac-1',
        'fullName': 'Dr. Test',
        'credentials': [
          {
            'id': 'cred-1',
            'credentialType': 'medical_registration',
            'credentialNumber': 'BMDC-1',
            'issuingAuthority': 'BMDC',
            'issuedOn': '2018-03-12',
            'expiresOn': '2028-03-11',
            'verified': true,
          },
        ],
      });
      expect(p.credentials.single.credentialNumber, 'BMDC-1');
      expect(p.credentials.single.verified, isTrue);
      expect(p.credentials.single.expiresOn, '2028-03-11');
    });
  });

  group('demo credentials', () {
    test('local add/edit/delete round-trip', () {
      final demo = DemoPractitioners.instance;
      final created = demo.create(fullName: 'Dr. Credential Test');
      demo.addCredential(
        created.id,
        credentialType: 'degree',
        credentialNumber: 'MBBS-77',
        issuingAuthority: 'Dhaka University',
        issuedOn: '2015-06-01',
        verified: true,
      );
      var detail = demo.detail(created.id)!;
      expect(detail.credentials.single.credentialNumber, 'MBBS-77');
      final credId = detail.credentials.single.id;

      demo.updateCredential(
        created.id,
        credId,
        credentialType: 'degree',
        credentialNumber: 'MBBS-78',
        expiresOn: '2030-01-01',
      );
      detail = demo.detail(created.id)!;
      expect(detail.credentials.single.credentialNumber, 'MBBS-78');
      expect(detail.credentials.single.issuingAuthority, isNull);
      expect(detail.credentials.single.verified, isFalse);

      demo.deleteCredential(created.id, credId);
      expect(demo.detail(created.id)!.credentials, isEmpty);
    });
  });

  group('facility switcher session rules', () {
    test('scoped grants only allow their facilities; org-wide allows all',
        () async {
      final store = MemoryKeyValueStore();
      final session = _liveSession(store: store);
      expect(
        session.allowedFacilities.map((f) => f.id),
        ['fac-1', 'fac-2'],
      );

      // Disallowed: refused, nothing changes, nothing persisted.
      expect(await session.selectFacility('fac-3'), isFalse);
      expect(session.facilityId, 'fac-1');
      expect(store.values[StorageKeys.facilityId], isNull);

      // Allowed: switches and persists in (secure) storage.
      expect(await session.selectFacility('fac-2'), isTrue);
      expect(session.facilityId, 'fac-2');
      expect(store.values[StorageKeys.facilityId], 'fac-2');

      final orgWide = _liveSession(
        roles: const [
          RoleAssignment(
            role: 'clinic_administrator',
            facilityId: null,
            permissions: {'facility.manage'},
          ),
        ],
      );
      expect(orgWide.allowedFacilities.length, 3);
      expect(await orgWide.selectFacility('fac-3'), isTrue);
    });

    test('restore keeps a persisted allowed facility', () async {
      final store = MemoryKeyValueStore()
        ..values[StorageKeys.accessToken] = 'access'
        ..values[StorageKeys.refreshToken] = 'refresh'
        ..values[StorageKeys.facilityId] = 'fac-2';
      final session = SessionController(
        config: _liveConfig,
        store: store,
        httpClient: _clinicClient(),
      );
      expect(await session.restore(), isTrue);
      expect(session.facilityId, 'fac-2');
      expect(session.allowedFacilities.map((f) => f.id), ['fac-1', 'fac-2']);
    });

    test('restore drops a persisted facility the grants no longer allow',
        () async {
      final store = MemoryKeyValueStore()
        ..values[StorageKeys.accessToken] = 'access'
        ..values[StorageKeys.refreshToken] = 'refresh'
        ..values[StorageKeys.facilityId] = 'fac-3';
      final session = SessionController(
        config: _liveConfig,
        store: store,
        httpClient: _clinicClient(),
      );
      expect(await session.restore(), isTrue);
      expect(session.facilityId, 'fac-1');
    });
  });

  group('facility switch refresh', () {
    test('switch persists, bumps revision and reloads scoped data', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final session = _liveSession(store: store, requests: requests);
      final data = ClinicData(session);
      data.dashboard.assignAll({'facilityId': 'fac-1'});

      expect(await data.switchFacility('fac-2'), isTrue);
      expect(session.facilityId, 'fac-2');
      expect(data.activeFacilityId.value, 'fac-2');
      expect(data.facilityRevision.value, 1);
      expect(store.values[StorageKeys.facilityId], 'fac-2');

      // Dashboard + queue (+ display, patients, appointments) were
      // re-requested for the new facility.
      final scoped = requests.where(
        (r) => r.url.queryParameters['facilityId'] == 'fac-2',
      );
      final paths = scoped.map((r) => r.url.path).toSet();
      expect(paths, contains('/api/v1/dashboard'));
      expect(paths, contains('/api/v1/queues'));
      expect(paths, contains('/api/v1/queues/display'));
      expect(paths, contains('/api/v1/patients'));
      expect(paths, contains('/api/v1/appointments'));
      // Stale fac-1 dashboard was cleared before reload.
      expect(data.dashboard['facilityId'], isNot('fac-1'));

      // Disallowed switch: no change, no refresh, no persist.
      final before = requests.length;
      expect(await data.switchFacility('fac-3'), isFalse);
      expect(session.facilityId, 'fac-2');
      expect(data.facilityRevision.value, 1);
      expect(store.values[StorageKeys.facilityId], 'fac-2');
      expect(requests.length, before);

      // Already active: no-op.
      expect(await data.switchFacility('fac-2'), isFalse);
      expect(requests.length, before);
    });

    test('demo switch is memory only', () async {
      final store = MemoryKeyValueStore();
      final session = SessionController(
        config: const ApiConfig.demo(),
        store: store,
      );
      final data = ClinicData(session);
      await data.start();
      expect(session.facilityId, 'demo-fac-main');
      expect(await data.switchFacility('demo-fac-north'), isTrue);
      expect(session.facilityId, 'demo-fac-north');
      expect(data.activeFacilityId.value, 'demo-fac-north');
      expect(store.values, isEmpty);
    });
  });

  testWidgets('demo detail: credentials with expiry chips, add works',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await _pump(
      tester,
      const PractitionerDetailScreen(practitionerId: 'demo-prac-1'),
    );
    expect(find.text('Credentials'), findsOneWidget);
    expect(find.text('Medical registration'), findsOneWidget);
    expect(find.textContaining('BMDC-48213'), findsWidgets);
    expect(find.text('Valid'), findsOneWidget);
    expect(find.text('No expiry'), findsOneWidget);
    expect(find.text('Verified'), findsWidgets);
    expect(find.text('Add credential'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Add credential'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'Number'),
      'LIC-DEMO-1',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('LIC-DEMO-1'), findsOneWidget);
    expect(find.text('Not verified'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Let the saved snackbar timer finish.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('demo settings: labelled switcher switches branch',
      (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    final data = Get.find<ClinicData>();
    await data.start();
    await _pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(find.text('Active facility'), 300);
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo facility switcher'), findsOneWidget);
    expect(find.text('Main Chamber'), findsOneWidget);
    expect(find.text('North Branch'), findsOneWidget);

    await tester.tap(find.text('North Branch'));
    await tester.pumpAndSettle();
    expect(data.session.facilityId, 'demo-fac-north');
    expect(data.activeFacilityId.value, 'demo-fac-north');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('live settings: only granted facilities are listed',
      (tester) async {
    final session = _liveSession();
    Get.put(session, permanent: true);
    final data = Get.put(ClinicData(session), permanent: true);
    data.activeFacilityId.value = 'fac-1';
    Get.put(ShellController());
    await _pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(find.text('Active facility'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Main Chamber'), findsOneWidget);
    expect(find.text('North Branch'), findsOneWidget);
    expect(find.text('South Branch'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bangla credential + switcher labels render', (tester) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await Get.find<ClinicData>().start();
    await _pump(
      tester,
      const PractitionerDetailScreen(practitionerId: 'demo-prac-1'),
      locale: const Locale('bn', 'BD'),
    );
    expect(find.text('যোগ্যতা ও রেজিস্ট্রেশন'), findsOneWidget);
    expect(find.text('যোগ্যতা যোগ করুন'), findsOneWidget);
    expect(find.text('মেডিকেল রেজিস্ট্রেশন'), findsWidgets);
    expect(tester.takeException(), isNull);

    await _pump(
      tester,
      const SettingsScreen(),
      locale: const Locale('bn', 'BD'),
    );
    await tester.scrollUntilVisible(find.text('সক্রিয় শাখা'), 300);
    await tester.pumpAndSettle();
    expect(find.textContaining('ডেমো শাখা বদলানো'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
