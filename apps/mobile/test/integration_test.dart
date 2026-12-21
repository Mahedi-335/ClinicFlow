import 'dart:async';
import 'dart:convert';

import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/api/queue_socket.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeTokens implements TokenProvider {
  FakeTokens(this.accessToken, this.refreshToken);
  @override
  String? accessToken;
  @override
  String? refreshToken;
  int saves = 0;
  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    saves++;
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }

  @override
  Future<void> clearTokens() async {
    accessToken = null;
    refreshToken = null;
  }
}

void main() {
  const live = ApiConfig(baseUrl: 'http://10.0.2.2:3000', demoMode: false);

  test('config builds api and websocket urls, demo is explicit', () {
    expect(live.apiBase, 'http://10.0.2.2:3000/api/v1');
    expect(
      live.queueStreamUri('tok').toString(),
      'ws://10.0.2.2:3000/api/v1/queue/stream?token=tok',
    );
    expect(const ApiConfig.demo().demoMode, isTrue);
    expect(
      const ApiConfig(baseUrl: '', demoMode: false).apiBase,
      '/api/v1',
    );
  });

  test('refresh-on-401 is single-flight under concurrent requests', () async {
    var refreshCalls = 0;
    final tokens = FakeTokens('old-access', 'refresh-1');
    final client = ClinicFlowApiClient(
      config: live,
      tokens: tokens,
      sleeper: (_) async {},
      client: MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return http.Response(
            jsonEncode({
              'accessToken': 'new-access',
              'refreshToken': 'refresh-2',
            }),
            200,
          );
        }
        if (request.headers['authorization'] == 'Bearer new-access') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response(jsonEncode({'message': 'expired'}), 401);
      }),
    );
    final results = await Future.wait([
      client.getJson('/patients'),
      client.getJson('/queues'),
      client.getJson('/appointments'),
    ]);
    expect(results, everyElement({'ok': true}));
    expect(refreshCalls, 1);
    expect(tokens.accessToken, 'new-access');
    expect(tokens.refreshToken, 'refresh-2');
  });

  test('error mapping preserves duplicate and allergy codes', () {
    final duplicate = ApiException.fromResponse(
      409,
      jsonEncode({
        'code': 'duplicate_patient_warning',
        'message': 'Possible duplicate',
        'candidates': [
          {'fullName': 'Ayesha', 'patientNumber': 'P-000001'},
        ],
      }),
    );
    expect(duplicate.isDuplicatePatient, isTrue);
    expect(duplicate.candidates.single['patientNumber'], 'P-000001');

    final allergy = ApiException.fromResponse(
      409,
      jsonEncode({'code': 'allergy_warning', 'message': 'Allergy match'}),
    );
    expect(allergy.isAllergyWarning, isTrue);
    expect(ApiException.friendlyMessage(403, null), contains('permission'));
    expect(ApiException.friendlyMessage(404, null), contains('not found'));
  });

  test('retry only idempotent requests, never unsafe posts', () async {
    var getAttempts = 0;
    var postAttempts = 0;
    final client = ClinicFlowApiClient(
      config: live,
      sleeper: (_) async {},
      client: MockClient((request) async {
        if (request.method == 'GET') {
          getAttempts++;
          if (getAttempts < 3) return http.Response('boom', 500);
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        postAttempts++;
        return http.Response('boom', 500);
      }),
    );
    expect(await client.getJson('/patients'), {'ok': true});
    expect(getAttempts, 3);
    await expectLater(
      client.postJson('/patients', body: {'fullName': 'X'}),
      throwsA(isA<ApiException>()),
    );
    expect(postAttempts, 1, reason: 'non-idempotent POST must not retry');
    // Idempotency-keyed POST may retry.
    var keyedAttempts = 0;
    final keyed = ClinicFlowApiClient(
      config: live,
      sleeper: (_) async {},
      client: MockClient((request) async {
        keyedAttempts++;
        if (keyedAttempts < 2) return http.Response('boom', 500);
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );
    expect(
      await keyed.postJson(
        '/appointments',
        body: const {},
        idempotencyKey: 'appointment-test-key',
      ),
      {'ok': true},
    );
    expect(keyedAttempts, 2);
  });

  test('repository JSON mapping onto Phase 8 models', () {
    final patient = patientFromJson({
      'id': 'p1',
      'patientNumber': 'P-000001',
      'fullName': 'Ayesha Siddika',
      'phone': '01912-345678',
      'dateOfBirth': '1995-01-01',
      'sex': 'female',
      'version': 3,
      'clinical': {
        'bloodGroup': 'O+',
        'allergies': [
          {'substance': 'Penicillin'},
        ],
        'conditions': [
          {'name': 'Asthma'},
        ],
      },
    });
    expect(patient.name, 'Ayesha Siddika');
    expect(patient.sex, 'Female');
    expect(patient.allergies, ['Penicillin']);
    expect(patient.version, 3);

    final appointment = appointmentFromJson({
      'id': 'a1',
      'patientName': 'Ayesha Siddika',
      'patientNumber': 'P-000001',
      'practitionerName': 'Dr. Rahman',
      'startsAt': '2026-12-20T04:00:00.000Z',
      'status': 'checked_in',
      'tokenNumber': 7,
    });
    expect(appointment.status, AppointmentStatus.checkedIn);
    expect(appointment.token, 'T-7');

    final invoice = invoiceFromJson({
      'id': 'i1',
      'invoiceNumber': 'INV-000001',
      'patientName': 'Ayesha Siddika',
      'lines': [
        {'description': 'Consultation', 'unitPriceMinor': 80000, 'quantity': 1},
      ],
      'discountMinor': 0,
      'taxMinor': 0,
      'paidMinor': 30000,
      'status': 'partially_paid',
    });
    expect(invoice.balanceMinor, 50000);

    final orders = diagnosticOrdersFromJson({
      'id': 'o1',
      'patientName': 'Ayesha Siddika',
      'status': 'completed',
      'items': [
        {
          'id': 'item1',
          'catalogName': 'HbA1c',
          'status': 'completed',
          'results': [
            {'id': 'r1', 'value': '7.8', 'unit': '%', 'flag': 'high'},
          ],
        },
      ],
    });
    expect(orders.single.testName, 'HbA1c');
    expect(orders.single.resultId, 'r1');
    expect(orders.single.flag, 'high');
  });

  test('permission filtering from /auth/me payload with facility scope', () {
    final user = SessionUser.fromJson({
      'userId': 'u1',
      'email': 'reception@clinic.example',
      'displayName': 'Reception',
      'organizationId': 'org1',
      'membershipId': 'm1',
      'roles': [
        {
          'role': 'receptionist',
          'facilityId': 'facility-a',
          'permissions': ['patients.read', 'patients.create', 'queue.manage'],
        },
      ],
    });
    expect(
      user.hasPermission('queue.manage', facilityId: 'facility-a'),
      isTrue,
    );
    expect(
      user.hasPermission('queue.manage', facilityId: 'facility-b'),
      isFalse,
    );
    expect(
      user.hasPermission('encounters.read', facilityId: 'facility-a'),
      isFalse,
    );
    expect(clinicRoleForCodes(user.roleCodes), ClinicRole.receptionist);
    expect(clinicRoleForCodes({'billing_officer'}), ClinicRole.billing);
    expect(
      clinicRoleForCodes({'organization_owner'}),
      ClinicRole.administrator,
    );
  });

  test('offline drafts and cache survive store round-trip', () async {
    final store = MemoryKeyValueStore();
    final drafts = DraftStore(store);
    await drafts.save('clinical-note', {
      'content': {'chiefComplaint': 'Fever'},
    });
    final loaded = await drafts.load('clinical-note');
    expect((loaded!['content'] as Map)['chiefComplaint'], 'Fever');
    await drafts.clear('clinical-note');
    expect(await drafts.load('clinical-note'), isNull);

    final cache = CacheStore(store);
    await cache.saveJson('dashboard', {
      'appointments': {'total': 5},
    });
    final dashboard = await cache.loadJson('dashboard') as Map;
    expect((dashboard['appointments'] as Map)['total'], 5);
  });

  test('queue socket parses events and reconnects with backoff', () async {
    final transports = <_FakeTransport>[];
    final service = QueueSocketService(
      config: live,
      accessTokenProvider: () => 'token-1',
      sleeper: (_) async {},
      transportFactory: (uri) {
        final transport = _FakeTransport();
        transports.add(transport);
        return transport;
      },
    );
    expect(service.backoffForAttempt(0), const Duration(seconds: 1));
    expect(service.backoffForAttempt(3), const Duration(seconds: 8));
    expect(service.backoffForAttempt(10), const Duration(seconds: 30));

    final updates = <QueueUpdate>[];
    final subscription = service.updates.listen(updates.add);
    await service.connect(facilityId: 'facility-a');
    expect(service.status, QueueConnection.connected);
    expect(transports.single.sent.single, contains('"audience":"staff"'));
    transports.single.controller.add(
      jsonEncode({
        'type': 'queue.updated',
        'facilityId': 'facility-a',
        'queueId': 'q1',
        'audience': 'display',
        'nowServing': 7,
      }),
    );
    await Future<void>.delayed(Duration.zero);
    expect(updates.single.queueId, 'q1');
    expect(updates.single.audience, 'display');

    // Drop the socket: service reconnects and resubscribes.
    await transports.single.controller.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transports.length, 2);
    expect(transports.last.sent.single, contains('facility-a'));
    await subscription.cancel();
    await service.disconnect();
  });
}

class _FakeTransport implements QueueSocketTransport {
  final controller = StreamController<dynamic>();
  final sent = <String>[];
  @override
  Stream<dynamic> get messages => controller.stream;
  @override
  void send(String message) => sent.add(message);
  @override
  Future<void> close() => controller.close();
}
