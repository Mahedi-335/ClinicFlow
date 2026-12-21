import 'dart:convert';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/reminder_settings.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:clinicflow/features/patients/patients_screens.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _patient = Patient(
  id: 'patient-1',
  patientNumber: 'P-000001',
  name: 'Ayesha Khatun',
  phone: '01712-345678',
  ageLabel: '31 years',
  sex: 'Female',
);

SessionController _session({
  required bool live,
  MemoryKeyValueStore? store,
  MockClient? client,
  Set<String> permissions = const {},
}) {
  final session = SessionController(
    config: live
        ? const ApiConfig(baseUrl: 'http://192.168.1.10:3000', demoMode: false)
        : const ApiConfig.demo(),
    store: store ?? MemoryKeyValueStore(),
    httpClient: client,
  );
  if (live) {
    session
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
  }
  Get.put(session, permanent: true);
  Get.put(ClinicData(session), permanent: true);
  Get.put(ShellController());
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
      theme: clinicFlowTheme(),
      translations: ClinicTranslations(),
      locale: locale,
      home: home,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

MockClient _profileClient({
  required List<http.Request> requests,
  int preferencesStatus = 200,
  bool putFails = false,
}) {
  return MockClient((request) async {
    requests.add(request);
    final path = request.url.path;
    if (path.endsWith('/notifications/preferences/patient-1')) {
      if (request.method == 'PUT') {
        if (putFails) {
          return http.Response(
            jsonEncode({'message': 'Could not save preference.'}),
            500,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }
      if (preferencesStatus != 200) {
        return http.Response(
          jsonEncode({'message': 'missing permission: patients.read'}),
          preferencesStatus,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'patientId': 'patient-1',
          'preferences': [
            {'channel': 'sms', 'optedOut': true},
            {'channel': 'email', 'optedOut': false},
          ],
        }),
        200,
      );
    }
    if (path.endsWith('/documents')) {
      return http.Response(jsonEncode(<dynamic>[]), 200);
    }
    if (path.endsWith('/clinical')) {
      return http.Response(
        jsonEncode({'allergies': [], 'conditions': []}),
        200,
      );
    }
    return http.Response(jsonEncode({'items': <dynamic>[]}), 200);
  });
}

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  group('reminder preset', () {
    test('offsets match the backend contract, default is 24h + 2h', () {
      expect(ReminderPreset.dayAndTwoHours.offsetsMinutes, [1440, 120]);
      expect(ReminderPreset.dayOnly.offsetsMinutes, [1440]);
      expect(ReminderPreset.twoHoursOnly.offsetsMinutes, [120]);
      expect(
        ReminderPreset.twoDaysDayAndTwoHours.offsetsMinutes,
        [2880, 1440, 120],
      );
      expect(ReminderPreset.none.offsetsMinutes, isEmpty);
      expect(ReminderPreset.fromStorageId(null), ReminderPreset.dayAndTwoHours);
      expect(
        ReminderPreset.fromStorageId('bogus'),
        ReminderPreset.dayAndTwoHours,
      );
    });

    test('store round-trips through the key/value store', () async {
      final store = MemoryKeyValueStore();
      final settings = ReminderSettingsStore(store);
      expect(await settings.load(), ReminderPreset.dayAndTwoHours);
      await settings.save(ReminderPreset.none);
      expect(store.values[StorageKeys.reminderPreset], 'none');
      expect(await settings.load(), ReminderPreset.none);
    });

    test('live choice persists; demo choice never touches storage', () async {
      final liveStore = MemoryKeyValueStore();
      _session(live: true, store: liveStore);
      final live = Get.find<ClinicData>();
      await live.selectReminderPreset(ReminderPreset.twoHoursOnly);
      expect(liveStore.values[StorageKeys.reminderPreset], '2h_only');

      Get.reset();
      final demoStore = MemoryKeyValueStore()
        ..values[StorageKeys.reminderPreset] = 'none';
      _session(live: false, store: demoStore);
      final demo = Get.find<ClinicData>();
      // Demo must not read the live stored value...
      await demo.ensureReminderPresetLoaded();
      expect(demo.reminderPreset.value, ReminderPreset.dayAndTwoHours);
      // ...nor overwrite it.
      await demo.selectReminderPreset(ReminderPreset.dayOnly);
      expect(demo.reminderPreset.value, ReminderPreset.dayOnly);
      expect(demoStore.values[StorageKeys.reminderPreset], 'none');
    });
  });

  group('repository wiring', () {
    ApiRepositories repos(List<http.Request> requests) => ApiRepositories(
          ClinicFlowApiClient(
            config: const ApiConfig(
              baseUrl: 'http://192.168.1.10:3000',
              demoMode: false,
            ),
            client: MockClient((request) async {
              requests.add(request);
              if (request.url.path
                  .endsWith('/notifications/preferences/patient-1')) {
                if (request.method == 'GET') {
                  return http.Response(
                    jsonEncode({
                      'patientId': 'patient-1',
                      'preferences': [
                        {'channel': 'push', 'optedOut': true},
                        {'channel': 'carrier_pigeon', 'optedOut': true},
                      ],
                    }),
                    200,
                  );
                }
                return http.Response(jsonEncode({'ok': true}), 200);
              }
              return http.Response(
                jsonEncode({
                  'id': 'a1',
                  'patientName': 'Ayesha Khatun',
                  'practitionerName': 'Dr. Rahman',
                  'status': 'confirmed',
                  'startsAt': '2026-12-22T04:00:00.000Z',
                }),
                201,
              );
            }),
            sleeper: (_) async {},
          ),
        );

    test('booking, confirm and reschedule send reminderOffsetsMinutes',
        () async {
      final requests = <http.Request>[];
      final api = repos(requests);
      await api.bookAppointment(
        patientId: 'patient-1',
        practitionerId: 'doc-1',
        facilityId: 'fac-1',
        startsAt: DateTime.utc(2026, 12, 22, 4),
        endsAt: DateTime.utc(2026, 12, 22, 4, 30),
        reminderOffsetsMinutes: const [2880, 1440, 120],
      );
      await api.confirmAppointment('a1', reminderOffsetsMinutes: const []);
      await api.reschedule(
        'a1',
        startsAt: DateTime.utc(2026, 12, 23, 4),
        endsAt: DateTime.utc(2026, 12, 23, 4, 30),
        reminderOffsetsMinutes: const [120],
      );

      final bodies = [
        for (final r in requests) jsonDecode(r.body) as Map<String, dynamic>,
      ];
      expect(requests[0].url.path, '/api/v1/appointments');
      expect(bodies[0]['reminderOffsetsMinutes'], [2880, 1440, 120]);
      expect(requests[1].url.path, '/api/v1/appointments/a1/confirm');
      expect(bodies[1]['reminderOffsetsMinutes'], <dynamic>[]);
      expect(requests[2].url.path, '/api/v1/appointments/a1/reschedule');
      expect(bodies[2]['reminderOffsetsMinutes'], [120]);
    });

    test('preferences parse opt-outs and PUT sends channel + optedOut',
        () async {
      final requests = <http.Request>[];
      final api = repos(requests);
      final preferences = await api.notificationPreferences('patient-1');
      expect(preferences.isEnabled('push'), isFalse);
      // No stored row = enabled (backend default); unknown channels drop.
      expect(preferences.isEnabled('sms'), isTrue);
      expect(preferences.optedOutByChannel.keys, ['push']);

      await api.setNotificationPreference(
        'patient-1',
        channel: 'sms',
        optedOut: true,
      );
      expect(requests.last.method, 'PUT');
      expect(
        requests.last.url.path,
        '/api/v1/notifications/preferences/patient-1',
      );
      expect(jsonDecode(requests.last.body), {
        'channel': 'sms',
        'optedOut': true,
      });
    });
  });

  testWidgets('settings demo: presets labelled demo, tap stays local',
      (tester) async {
    final store = MemoryKeyValueStore();
    _session(live: false, store: store);
    await _pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(
      find.text('Appointment reminders'),
      300,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo setting'), findsOneWidget);
    expect(find.text('1 day + 2 hours before'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('No reminders'), findsOneWidget);

    await tester.ensureVisible(find.text('No reminders'));
    await tester.tap(find.text('No reminders'));
    await tester.pumpAndSettle();
    expect(
      Get.find<ClinicData>().reminderPreset.value,
      ReminderPreset.none,
    );
    expect(store.values, isEmpty);
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('settings live: stored preset shown, tap persists',
      (tester) async {
    final store = MemoryKeyValueStore()
      ..values[StorageKeys.reminderPreset] = 'day_only';
    _session(live: true, store: store);
    await _pump(tester, const SettingsScreen());
    await tester.scrollUntilVisible(
      find.text('Appointment reminders'),
      300,
    );
    await tester.pumpAndSettle();
    expect(
      Get.find<ClinicData>().reminderPreset.value,
      ReminderPreset.dayOnly,
    );
    expect(find.textContaining('Saved on this device'), findsOneWidget);

    await tester.ensureVisible(find.text('2 hours before only'));
    await tester.tap(find.text('2 hours before only'));
    await tester.pumpAndSettle();
    expect(store.values[StorageKeys.reminderPreset], '2h_only');
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('settings Bangla: reminder labels in Bangla', (tester) async {
    _session(live: false);
    await _pump(
      tester,
      const SettingsScreen(),
      locale: const Locale('bn', 'BD'),
    );
    await tester.scrollUntilVisible(
      find.text('অ্যাপয়েন্টমেন্ট রিমাইন্ডার'),
      300,
    );
    await tester.pumpAndSettle();
    expect(find.text('১ দিন + ২ ঘণ্টা আগে'), findsOneWidget);
    expect(find.text('কোনো রিমাইন্ডার নয়'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile demo: channel toggles work locally, labelled',
      (tester) async {
    _session(live: false);
    const patient = Patient(
      id: 'demo-pref-patient',
      patientNumber: 'P-000777',
      name: 'Demo Pref Patient',
      phone: '01712-000000',
      ageLabel: '40 years',
      sex: 'Male',
    );
    await _pump(tester, const PatientProfileScreen(patient: patient));
    await tester.scrollUntilVisible(
      find.text('Notification preferences'),
      300,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo preferences'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    final saved = DemoClinicData.instance
        .demoNotificationPreferences('demo-pref-patient');
    expect(saved.isEnabled('sms'), isFalse);
    expect(find.text('Off — do not send'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('profile live: opt-out shown, toggle PUTs to backend',
      (tester) async {
    final requests = <http.Request>[];
    _session(
      live: true,
      client: _profileClient(requests: requests),
      permissions: {'patients.read', 'patients.update'},
    );
    await _pump(tester, const PatientProfileScreen(patient: _patient));
    await tester.scrollUntilVisible(
      find.text('Notification preferences'),
      300,
    );
    await tester.pumpAndSettle();
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches, hasLength(4));
    expect(switches[0].value, isFalse); // SMS opted out on the server
    expect(switches[1].value, isTrue); // Email on

    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    final put = requests.lastWhere((r) => r.method == 'PUT');
    expect(put.url.path, '/api/v1/notifications/preferences/patient-1');
    expect(jsonDecode(put.body), {'channel': 'email', 'optedOut': true});
    final after = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(after[1].value, isFalse);
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('profile live: failed save leaves the toggle unchanged',
      (tester) async {
    final requests = <http.Request>[];
    _session(
      live: true,
      client: _profileClient(requests: requests, putFails: true),
      permissions: {'patients.read', 'patients.update'},
    );
    await _pump(tester, const PatientProfileScreen(patient: _patient));
    await tester.scrollUntilVisible(
      find.text('Notification preferences'),
      300,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    final after = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(after[1].value, isTrue);
    expect(find.text('Could not save preference.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('profile live: read-only without patients.update',
      (tester) async {
    final requests = <http.Request>[];
    _session(
      live: true,
      client: _profileClient(requests: requests),
      permissions: {'patients.read'},
    );
    await _pump(tester, const PatientProfileScreen(patient: _patient));
    await tester.scrollUntilVisible(
      find.text('Notification preferences'),
      300,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('You can view these').evaluate().isNotEmpty,
      isTrue,
    );
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.every((s) => s.onChanged == null), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile live: 403 shows locked note, profile still loads',
      (tester) async {
    final requests = <http.Request>[];
    _session(
      live: true,
      client: _profileClient(requests: requests, preferencesStatus: 403),
      permissions: {'patients.read', 'patients.update'},
    );
    await _pump(tester, const PatientProfileScreen(patient: _patient));
    await tester.scrollUntilVisible(
      find.text('Notification preferences'),
      300,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Notification preferences are not available for your role.'),
      findsOneWidget,
    );
    expect(find.byType(Switch), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
