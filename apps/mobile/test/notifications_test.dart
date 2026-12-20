import 'dart:convert';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _item({
  required String id,
  required String status,
  String? readAt,
}) =>
    {
      'id': id,
      'title': 'Notification $id',
      'body': 'Body $id',
      'status': status,
      'channel': 'sms',
      'createdAt': '2026-12-20T10:00:00.000Z',
      'readAt': readAt,
      'failureReason': status == 'failed' ? 'provider down' : null,
    };

Future<void> _pumpCentre(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GetMaterialApp(
      theme: clinicFlowTheme(),
      translations: ClinicTranslations(),
      locale: const Locale('en', 'US'),
      home: const NotificationsScreen(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

SessionController _liveSession(MockClient client, Set<String> permissions) {
  final session = SessionController(
    config: const ApiConfig(
      baseUrl: 'http://192.168.1.10:3000',
      demoMode: false,
    ),
    store: MemoryKeyValueStore(),
    httpClient: client,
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
  return session;
}

void main() {
  setUp(() => Get.reset());

  test('AppNotification parses top-level title/body and read state', () {
    final unread = AppNotification.fromJson(_item(id: 'n1', status: 'failed'));
    expect(unread.title, 'Notification n1');
    expect(unread.body, 'Body n1');
    expect(unread.isUnread, isTrue);
    expect(unread.canRetry, isTrue);
    expect(unread.failureReason, 'provider down');

    final read = AppNotification.fromJson(
      _item(id: 'n2', status: 'delivered', readAt: '2026-12-20T11:00:00Z'),
    );
    expect(read.isUnread, isFalse);
    expect(read.canRetry, isFalse);
  });

  testWidgets('demo centre: labelled, mark-read and retry work locally',
      (tester) async {
    final session = SessionController(
      config: const ApiConfig.demo(),
      store: MemoryKeyValueStore(),
    );
    Get.put(session, permanent: true);
    Get.put(ClinicData(session), permanent: true);

    await _pumpCentre(tester);
    expect(find.text('Demo data'), findsOneWidget);
    expect(find.text('Your turn is coming'), findsOneWidget);
    // Two unread demo items, one failed with a Retry button.
    expect(find.text('Mark read'), findsNWidgets(2));
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('Failed'), findsOneWidget);

    await tester.tap(find.text('Mark read').first);
    await tester.pump();
    expect(find.text('Mark read'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('Pending'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('live centre: mark-read and retry hit the backend routes',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add('${request.method} ${request.url.path}');
      final path = request.url.path;
      if (request.method == 'GET' && path.endsWith('/notifications')) {
        return http.Response(
          jsonEncode({
            'items': [
              _item(id: 'n1', status: 'failed'),
              _item(
                id: 'n2',
                status: 'delivered',
                readAt: '2026-12-20T11:00:00Z',
              ),
            ],
            'total': 2,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/notifications/n1/mark-read')) {
        return http.Response(
          jsonEncode(
            _item(id: 'n1', status: 'failed', readAt: '2026-12-20T12:00:00Z'),
          ),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/notifications/n1/retry')) {
        return http.Response(
          jsonEncode(
            _item(id: 'n1', status: 'pending', readAt: '2026-12-20T12:00:00Z'),
          ),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });
    _liveSession(client, {'reports.read', 'exports.manage'});

    await _pumpCentre(tester);
    expect(find.text('Notification n1'), findsOneWidget);
    expect(find.text('Mark read'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Mark read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Mark read'), findsNothing);
    expect(paths, contains('POST /api/v1/notifications/n1/mark-read'));

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('Pending'), findsOneWidget);
    expect(paths, contains('POST /api/v1/notifications/n1/retry'));
    expect(tester.takeException(), isNull);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('live centre: retry hidden without exports permission',
      (tester) async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'items': [_item(id: 'n1', status: 'failed')],
          'total': 1,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    _liveSession(client, {'reports.read'});

    await _pumpCentre(tester);
    expect(find.text('Notification n1'), findsOneWidget);
    expect(find.text('Mark read'), findsOneWidget);
    // Backend retry needs exports.manage/organization.manage, so the
    // button is not offered to a reports.read-only role.
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live centre: error state with retry, then empty state',
      (tester) async {
    var fail = true;
    final client = MockClient((request) async {
      if (fail) {
        return http.Response(
          jsonEncode({'message': 'missing permission: reports.read'}),
          403,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({'items': <dynamic>[], 'total': 0}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    _liveSession(client, {'reports.read'});

    await _pumpCentre(tester);
    expect(find.text('Could not load notifications.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
