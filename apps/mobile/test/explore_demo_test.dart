import 'dart:convert';

import 'package:clinicflow/app/clinicflow_app.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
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

/// Counting live API fake: login/me succeed, lists are empty, and
/// facilities is empty so no queue socket is opened in tests.
class _CountingApi {
  final List<String> paths = [];

  MockClient get client => MockClient((request) async {
        paths.add(request.url.path);
        final path = request.url.path;
        if (path.endsWith('/auth/login')) {
          return http.Response(
            jsonEncode({
              'accessToken': 'live-access',
              'refreshToken': 'live-refresh',
            }),
            200,
          );
        }
        if (path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode({
              'userId': 'u1',
              'email': 'admin@clinic.test',
              'displayName': 'Admin',
              'organizationId': 'org-1',
              'membershipId': 'm1',
              'roles': [
                {
                  'role': 'administrator',
                  'facilityId': null,
                  'permissions': [
                    'patients.read',
                    'appointments.manage',
                    'queue.manage',
                    'reports.read',
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/dashboard') || path.endsWith('/queues/display')) {
          return http.Response(jsonEncode(<String, dynamic>{}), 200);
        }
        return http.Response(jsonEncode(const []), 200);
      });
}

Future<SessionController> _pumpLiveLogin(
  WidgetTester tester,
  _CountingApi api, {
  MemoryKeyValueStore? store,
}) async {
  Get.reset();
  final session = SessionController(
    config: _liveConfig,
    store: store ?? MemoryKeyValueStore(),
    httpClient: api.client,
  );
  Get.put(session, permanent: true);
  Get.put(ClinicData(session), permanent: true);
  Get.put(ShellController(), permanent: true);
  await tester.pumpWidget(
    const ClinicFlowApp(startAtSplash: false, config: _liveConfig),
  );
  await tester.pumpAndSettle();
  return session;
}

Future<void> _tapExploreDemo(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Explore demo'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Explore demo'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  testWidgets(
    'live-config login shows Explore demo, enters labelled demo with '
    'zero network, exit returns to login, live login still works',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _CountingApi();
      final session = await _pumpLiveLogin(tester, api);

      // Live build: sign-in form AND Explore demo, clean and simple.
      expect(find.text('Sign in'), findsWidgets);
      expect(find.text('Explore demo'), findsOneWidget);
      expect(session.isLive, isTrue);

      await _tapExploreDemo(tester);

      // Demo dashboard, clearly labelled, demo data only.
      expect(session.isDemo, isTrue);
      expect(session.isLive, isFalse);
      expect(session.user, isNull);
      expect(session.accessToken, isNull);
      expect(find.text('Demo data — not a real clinic'), findsOneWidget);
      expect(find.textContaining('Demo Care Clinic'), findsWidgets);
      expect(api.paths, isEmpty, reason: 'demo must make no live calls');

      // Role switcher + Exit demo live in More > Settings (one place).
      await tester.tap(find.text('More').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Demo role switcher'), findsOneWidget);
      await tester.ensureVisible(find.text('Exit demo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exit demo'));
      await tester.pumpAndSettle();

      // Back on login, demo cleared, still zero network so far.
      expect(session.isDemo, isFalse);
      expect(session.isLive, isTrue);
      expect(find.text('Explore demo'), findsOneWidget);
      expect(find.text('Demo data — not a real clinic'), findsNothing);
      expect(api.paths, isEmpty);

      // Live login still works after demo.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'admin@clinic.test',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'password-123',
      );
      await tester.ensureVisible(
        find.widgetWithText(InkWell, 'Sign in').last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(InkWell, 'Sign in').last);
      await tester.pumpAndSettle();
      expect(session.isSignedIn, isTrue);
      expect(session.isLive, isTrue);
      expect(find.text('Demo data — not a real clinic'), findsNothing);
      expect(
        api.paths.where((p) => p.endsWith('/auth/login')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('DEMO_MODE build: explore and exit behave the same', (
    tester,
  ) async {
    await tester.pumpWidget(const ClinicFlowApp(startAtSplash: false));
    await tester.pumpAndSettle();
    expect(find.text('Explore demo'), findsOneWidget);

    await _tapExploreDemo(tester);
    expect(find.text('Demo data — not a real clinic'), findsOneWidget);

    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Exit demo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exit demo'));
    await tester.pumpAndSettle();

    // Back to login; explore again still works in a demo build.
    expect(find.text('Explore demo'), findsOneWidget);
    await _tapExploreDemo(tester);
    expect(find.text('Demo data — not a real clinic'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('demo entry refuses a live session and never exposes tokens', () async {
    final api = _CountingApi();
    final store = MemoryKeyValueStore();
    final session = SessionController(
      config: _liveConfig,
      store: store,
      httpClient: api.client,
    );
    await session.saveTokens(
      accessToken: 'live-access',
      refreshToken: 'live-refresh',
    );
    session.user = const SessionUser(
      userId: 'u1',
      email: 'admin@clinic.test',
      displayName: 'Admin',
      organizationId: 'org-1',
      membershipId: 'm1',
      roles: [],
    );

    // Signed in: demo entry refused, live session untouched.
    expect(await session.enterDemo(), isFalse);
    expect(session.isLive, isTrue);
    expect(session.user, isNotNull);
    expect(session.accessToken, 'live-access');

    // Signed out with stale stored tokens: demo discards them
    // unread, exposes nothing, and blocks the network hard.
    session.user = null;
    expect(await session.enterDemo(), isTrue);
    expect(session.isDemo, isTrue);
    expect(session.accessToken, isNull);
    expect(session.refreshToken, isNull);
    expect(await store.read(StorageKeys.accessToken), isNull);
    expect(await store.read(StorageKeys.refreshToken), isNull);
    await expectLater(
      session.client.getJson('/patients'),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'demo_mode'),
      ),
    );
    expect(api.paths, isEmpty);

    // Exit: clean signed-out live state, nothing persisted to
    // restore, so a restart lands on login.
    session.exitDemo();
    expect(session.isLive, isTrue);
    expect(await session.restore(), isFalse);
    expect(api.paths, isEmpty);
  });

  testWidgets('large text login still shows Explore demo cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _CountingApi();
    Get.reset();
    final session = SessionController(
      config: _liveConfig,
      store: MemoryKeyValueStore(),
      httpClient: api.client,
    );
    Get.put(session, permanent: true);
    Get.put(ClinicData(session), permanent: true);
    Get.put(ShellController(), permanent: true);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
        child: const ClinicFlowApp(
          startAtSplash: false,
          config: _liveConfig,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore demo'));
    await tester.pumpAndSettle();
    expect(find.text('Explore demo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Bangla keys exist for demo banner and exit', () {
    final keys = ClinicTranslations().keys;
    expect(keys['en_US']?['exit_demo'], 'Exit demo');
    expect(keys['bn_BD']?['exit_demo'], 'ডেমো থেকে বের হোন');
    expect(keys['bn_BD']?['demo_banner'], contains('ডেমো ডেটা'));
  });
}
