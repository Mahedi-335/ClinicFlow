import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/report_models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/reports_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

Map<String, dynamic> _dashboardJson() => {
      'facilityId': 'fac-1',
      'date': '2026-12-20',
      'timezone': 'Asia/Dhaka',
      'appointments': {
        'total': 24,
        'byStatus': {
          'requested': 1,
          'confirmed': 3,
          'checked_in': 2,
          'in_progress': 1,
          'completed': 15,
          'cancelled': 0,
          'no_show': 2,
        },
        'noShows': 2,
      },
      'queue': {
        'total': 24,
        'byStatus': {
          'waiting': 6,
          'called': 1,
          'serving': 3,
          'skipped': 0,
          'completed': 14,
          'cancelled': 0,
        },
        'averageWaitMinutes': 13.5,
      },
      'consultationsCompleted': 15,
      'revenue': {
        'currency': 'BDT',
        'grossCollectedMinor': 1235000,
        'refundsApprovedMinor': 50000,
        'netCollectedMinor': 1185000,
        'paymentCount': 18,
      },
      'outstandingBalanceMinor': 326000,
    };

Map<String, dynamic> _revenueJson() => {
      'reportType': 'revenue',
      'from': '2026-12-14',
      'to': '2026-12-20',
      'facilityId': 'fac-1',
      'rows': [
        {
          'date': '2026-12-19',
          'method': 'cash',
          'currency': 'BDT',
          'grossMinor': 500000,
          'refundsMinor': 0,
          'netMinor': 500000,
          'paymentCount': 6,
        },
        {
          'date': '2026-12-19',
          'method': 'mobile_banking',
          'currency': 'BDT',
          'grossMinor': 300000,
          'refundsMinor': 50000,
          'netMinor': 250000,
          'paymentCount': 4,
        },
        {
          'date': '2026-12-20',
          'method': 'cash',
          'currency': 'BDT',
          'grossMinor': 1185000,
          'refundsMinor': 0,
          'netMinor': 1185000,
          'paymentCount': 18,
        },
      ],
      'summary': {
        'grossCollectedMinor': 1985000,
        'refundsApprovedMinor': 50000,
        'netCollectedMinor': 1935000,
        'invoicedTotalMinor': 2200000,
        'outstandingMinor': 326000,
        'byCategory': [
          {'category': 'consultation', 'amountMinor': 1500000},
          {'category': 'diagnostic', 'amountMinor': 700000},
        ],
      },
    };

MockClient _liveClient({
  List<http.Request>? requests,
  int workloadStatus = 200,
  int dashboardStatus = 200,
}) {
  return MockClient((request) async {
    requests?.add(request);
    final path = request.url.path;
    Map<String, dynamic> body;
    var status = 200;
    if (path == '/api/v1/dashboard') {
      body = _dashboardJson();
      status = dashboardStatus;
    } else if (path == '/api/v1/reports/revenue') {
      body = _revenueJson();
    } else if (path == '/api/v1/reports/no-show') {
      body = {
        'reportType': 'no_show',
        'rows': [
          {
            'date': '2026-12-19',
            'practitionerId': 'p1',
            'practitionerName': 'Dr. Farhana Rahman Chowdhury',
            'noShowCount': 3,
          },
          {
            'date': '2026-12-20',
            'practitionerId': 'p1',
            'practitionerName': 'Dr. Farhana Rahman Chowdhury',
            'noShowCount': 1,
          },
          {
            'date': '2026-12-20',
            'practitionerId': 'p2',
            'practitionerName': null,
            'noShowCount': 2,
          },
        ],
        'summary': {'totalNoShows': 6},
      };
    } else if (path == '/api/v1/reports/workload') {
      status = workloadStatus;
      body = {
        'reportType': 'workload',
        'rows': [
          {
            'practitionerId': 'p2',
            'practitionerName': 'Dr. Tanvir Hasan',
            'consultationsCompleted': 64,
            'appointmentsCompleted': 71,
          },
          {
            'practitionerId': 'p1',
            'practitionerName': 'Dr. Farhana Rahman Chowdhury',
            'consultationsCompleted': 86,
            'appointmentsCompleted': 92,
          },
        ],
        'summary': {'totalConsultations': 150},
      };
    } else if (path == '/api/v1/reports/queue-wait') {
      body = {
        'reportType': 'queue_wait',
        'rows': [
          {
            'date': '2026-12-19',
            'totalEntries': 20,
            'completed': 18,
            'noShowOrCancelled': 1,
            'averageWaitMinutes': 10.0,
            'maxWaitMinutes': 25.0,
            'averageServiceMinutes': 12.0,
          },
          {
            'date': '2026-12-20',
            'totalEntries': 24,
            'completed': 14,
            'noShowOrCancelled': 0,
            'averageWaitMinutes': 13.5,
            'maxWaitMinutes': 38.0,
            'averageServiceMinutes': null,
          },
        ],
        'summary': {'totalEntries': 44},
      };
    } else {
      return http.Response(jsonEncode({'message': 'not found'}), 404);
    }
    if (status != 200) {
      return http.Response(jsonEncode({'message': 'error'}), status);
    }
    return http.Response(jsonEncode(body), 200);
  });
}

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  group('report mapping', () {
    test('dashboard json maps only real backend fields', () {
      final kpis = DashboardKpis.fromJson(_dashboardJson());
      expect(kpis.appointmentsTotal, 24);
      expect(kpis.appointmentsCompleted, 15);
      expect(kpis.noShows, 2);
      expect(kpis.queueWaiting, 6);
      expect(kpis.revenueNetMinor, 1185000);
      expect(kpis.outstandingMinor, 326000);
      expect(kpis.currency, 'BDT');
    });

    test('revenue rows aggregate by day and zero-fill the range', () {
      final revenue = RevenueReport.fromJson(_revenueJson());
      expect(revenue.days, hasLength(2));
      expect(revenue.days.first.date, '2026-12-19');
      expect(revenue.days.first.netMinor, 750000);
      expect(revenue.days.first.paymentCount, 10);
      expect(revenue.netCollectedMinor, 1935000);
      expect(revenue.byCategory.first.category, 'consultation');

      final filled = revenue.filledDays(
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 20),
      );
      expect(filled, hasLength(7));
      expect(filled.first.netMinor, 0);
      expect(filled.last.netMinor, 1185000);
    });

    test('no-show aggregates per practitioner, workload sorts busiest', () {
      final noShows = noShowsByPractitioner({
        'rows': [
          {
            'date': '2026-12-19',
            'practitionerId': 'p1',
            'practitionerName': 'Dr. A',
            'noShowCount': 3,
          },
          {
            'date': '2026-12-20',
            'practitionerId': 'p1',
            'practitionerName': 'Dr. A',
            'noShowCount': 1,
          },
        ],
      });
      expect(noShows.single.primary, 4);

      final workload = workloadByPractitioner({
        'rows': [
          {
            'practitionerId': 'p2',
            'practitionerName': 'Dr. B',
            'consultationsCompleted': 5,
            'appointmentsCompleted': 9,
          },
          {
            'practitionerId': 'p1',
            'practitionerName': 'Dr. A',
            'consultationsCompleted': 8,
            'appointmentsCompleted': 8,
          },
        ],
      });
      expect(workload.first.practitionerId, 'p1');
    });

    test('queue wait averages are weighted, nulls stay null', () {
      final data = ReportsData(
        from: DateTime(2026, 12, 14),
        to: DateTime(2026, 12, 20),
        queueWait: queueWaitDays({
          'rows': [
            {
              'date': '2026-12-19',
              'totalEntries': 20,
              'completed': 18,
              'noShowOrCancelled': 1,
              'averageWaitMinutes': 10.0,
              'maxWaitMinutes': 25.0,
              'averageServiceMinutes': 12.0,
            },
            {
              'date': '2026-12-20',
              'totalEntries': 24,
              'completed': 14,
              'noShowOrCancelled': 0,
              'averageWaitMinutes': 13.5,
              'maxWaitMinutes': 38.0,
              'averageServiceMinutes': null,
            },
          ],
        }),
      );
      expect(data.averageWaitMinutes, closeTo(11.9, 0.05));
      expect(data.averageServiceMinutes, 12.0);
      expect(data.maxWaitMinutes, 38.0);
    });
  });

  group('reports repository', () {
    test('hits dashboard + four reports with facility and date range',
        () async {
      final requests = <http.Request>[];
      final data = await _repos(_liveClient(requests: requests)).reportsData(
        facilityId: 'fac-1',
        from: DateTime(2026, 12, 14),
        to: DateTime(2026, 12, 20),
      );
      expect(data.kpis?.appointmentsTotal, 24);
      expect(data.revenue?.days.last.netMinor, 1185000);
      expect(data.noShows.first.primary, 4);
      expect(data.totalNoShows, 6);
      expect(data.workload.first.primary, 86);
      expect(data.totalConsultations, 150);
      expect(data.totalQueueEntries, 44);
      expect(data.isPartial, isFalse);

      final paths = requests.map((r) => r.url.path).toSet();
      expect(paths, {
        '/api/v1/dashboard',
        '/api/v1/reports/revenue',
        '/api/v1/reports/no-show',
        '/api/v1/reports/workload',
        '/api/v1/reports/queue-wait',
      });
      for (final request in requests) {
        expect(request.url.queryParameters['facilityId'], 'fac-1');
        if (request.url.path.contains('/reports/')) {
          expect(request.url.queryParameters['from'], '2026-12-14');
          expect(request.url.queryParameters['to'], '2026-12-20');
        }
      }
    });

    test('403 anywhere throws for the permission state', () async {
      expect(
        () => _repos(_liveClient(dashboardStatus: 403)).reportsData(
          facilityId: 'fac-1',
          from: DateTime(2026, 12, 14),
          to: DateTime(2026, 12, 20),
        ),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'status', 403),
        ),
      );
    });

    test('one failed section degrades to partial, rest still loads', () async {
      final data = await _repos(_liveClient(workloadStatus: 500)).reportsData(
        facilityId: 'fac-1',
        from: DateTime(2026, 12, 14),
        to: DateTime(2026, 12, 20),
      );
      expect(data.isPartial, isTrue);
      expect(data.failedSources, ['workload']);
      expect(data.kpis, isNotNull);
      expect(data.revenue, isNotNull);
    });
  });

  testWidgets('demo reports: labelled, all sections, no overflow at 1.4x',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(18),
            child: ReportsScreen(embedded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('DEMO DATA'), findsOneWidget);
    expect(find.text('Appointments today'), findsOneWidget);
    expect(find.text('Revenue today'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Revenue by day'), 300);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('No-shows by doctor'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Dr. Farhana Rahman Chowdhury'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Workload'), 300);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Queue wait'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Avg. wait'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo doctor sees permission state, not reports', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.doctor);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(18),
            child: ReportsScreen(embedded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not available for your role'), findsOneWidget);
    expect(find.text('Revenue today'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live reports use API data, never demo numbers', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = SessionController(
      config: const ApiConfig(
        baseUrl: 'http://192.168.1.10:3000',
        demoMode: false,
      ),
      store: MemoryKeyValueStore(),
      httpClient: _liveClient(),
    )
      ..user = const SessionUser(
        userId: 'u1',
        email: 'admin@clinic.test',
        displayName: 'Admin',
        organizationId: 'org-1',
        membershipId: 'm1',
        roles: [
          RoleAssignment(
            role: 'administrator',
            facilityId: null,
            permissions: {'reports.read'},
          ),
        ],
      )
      ..facilities = const [Facility(id: 'fac-1', name: 'Main Chamber')]
      ..facilityId = 'fac-1';
    Get.put(session, permanent: true);
    Get.put(ClinicData(session), permanent: true);
    Get.put(ShellController());

    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(18),
            child: ReportsScreen(embedded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('DEMO DATA'), findsNothing);
    expect(find.textContaining('Main Chamber'), findsOneWidget);
    expect(find.text('24'), findsWidgets);
    await tester.scrollUntilVisible(find.text('No-shows by doctor'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Unknown practitioner'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
