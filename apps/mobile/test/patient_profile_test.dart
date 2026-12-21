import 'dart:convert';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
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

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  group('document helpers', () {
    test('mime type only for backend-allowed extensions', () {
      expect(mimeTypeForFileName('report.PDF'), 'application/pdf');
      expect(mimeTypeForFileName('scan.png'), 'image/png');
      expect(mimeTypeForFileName('photo.jpg'), 'image/jpeg');
      expect(mimeTypeForFileName('photo.jpeg'), 'image/jpeg');
      expect(mimeTypeForFileName('photo.webp'), 'image/webp');
      expect(mimeTypeForFileName('notes.docx'), isNull);
      expect(mimeTypeForFileName('no-extension'), isNull);
    });

    test('document json maps backend publicDocument shape', () {
      final doc = patientDocumentFromJson({
        'id': 'doc-1',
        'patientId': 'patient-1',
        'documentType': 'lab_report',
        'title': 'CBC report',
        'mimeType': 'application/pdf',
        'sizeBytes': 1536,
        'createdAt': '2026-12-20T04:30:00.000Z',
      });
      expect(doc.title, 'CBC report');
      expect(doc.typeLabel, 'Lab report');
      expect(doc.sizeLabel, '1.5 KB');
      expect(doc.isPdf, isTrue);
      expect(formatBytes(2 * 1024 * 1024), '2.0 MB');
    });
  });

  group('document repository routes', () {
    test('list, upload body and relative download url resolution', () async {
      final requests = <http.Request>[];
      final repos = _repos(
        MockClient((request) async {
          requests.add(request);
          final path = request.url.path;
          if (request.method == 'GET' &&
              path == '/api/v1/patients/patient-1/documents') {
            return http.Response(
              jsonEncode([
                {
                  'id': 'doc-1',
                  'patientId': 'patient-1',
                  'documentType': 'lab_report',
                  'title': 'CBC report',
                  'mimeType': 'application/pdf',
                  'sizeBytes': 2048,
                  'createdAt': '2026-12-20T04:30:00.000Z',
                },
              ]),
              200,
            );
          }
          if (request.method == 'POST' &&
              path == '/api/v1/patients/patient-1/documents') {
            return http.Response(
              jsonEncode({
                'id': 'doc-2',
                'patientId': 'patient-1',
                'documentType': 'prescription',
                'title': 'rx.jpg',
                'mimeType': 'image/jpeg',
                'sizeBytes': 3,
                'createdAt': '2026-12-20T05:00:00.000Z',
              }),
              201,
            );
          }
          if (path ==
              '/api/v1/patients/patient-1/documents/doc-1/download-url') {
            return http.Response(
              jsonEncode({
                'url': '/api/v1/patient-documents/download/signed-token',
                'expiresInSeconds': 300,
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'message': 'not found'}), 404);
        }),
      );

      final docs = await repos.patientDocuments('patient-1');
      expect(docs.single.title, 'CBC report');

      final uploaded = await repos.uploadPatientDocument(
        'patient-1',
        fileName: 'rx.jpg',
        mimeType: 'image/jpeg',
        base64: base64Encode([1, 2, 3]),
        documentType: 'prescription',
        facilityId: 'facility-1',
      );
      expect(uploaded.id, 'doc-2');
      final uploadBody = jsonDecode(requests[1].body) as Map<String, dynamic>;
      expect(uploadBody['documentType'], 'prescription');
      expect(uploadBody['title'], 'rx.jpg');
      expect(uploadBody['fileName'], 'rx.jpg');
      expect(uploadBody['mimeType'], 'image/jpeg');
      expect(uploadBody['contentBase64'], base64Encode([1, 2, 3]));
      expect(uploadBody['facilityId'], 'facility-1');

      final link = await repos.patientDocumentDownloadUrl('patient-1', 'doc-1');
      expect(
        link.url,
        'http://192.168.1.10:3000/api/v1/patient-documents/download/signed-token',
      );
      expect(link.expiresInSeconds, 300);
    });
  });

  group('live timeline builder', () {
    test('merges real sources, filters patient, newest first', () {
      final patient = Patient(
        id: _patient.id,
        patientNumber: _patient.patientNumber,
        name: _patient.name,
        phone: _patient.phone,
        ageLabel: _patient.ageLabel,
        sex: _patient.sex,
        createdAt: DateTime.utc(2026, 12, 1),
      );
      final events = buildPatientTimeline(
        patient: patient,
        appointments: [
          Appointment(
            id: 'a1',
            patientName: patient.name,
            patientNumber: patient.patientNumber,
            practitionerName: 'Dr. Rahman',
            room: 'Room 3',
            timeLabel: '10:00 AM',
            status: AppointmentStatus.completed,
            patientId: patient.id,
            startsAt: DateTime.utc(2026, 12, 19, 4),
          ),
          Appointment(
            id: 'a2',
            patientName: 'Someone else',
            patientNumber: 'P-000002',
            practitionerName: 'Dr. Rahman',
            room: '',
            timeLabel: '',
            status: AppointmentStatus.confirmed,
            patientId: 'other-patient',
            startsAt: DateTime.utc(2026, 12, 20),
          ),
        ],
        clinical: {
          'allergies': [
            {
              'substance': 'Penicillin',
              'reaction': 'Rash',
              'severity': 'moderate',
              'createdAt': '2026-12-18T00:00:00.000Z',
            },
          ],
          'conditions': [
            {
              'name': 'Asthma',
              'status': 'active',
              'diagnosedOn': '2026-12-10',
            },
          ],
          'medicalHistory': [
            {
              'category': 'surgery',
              'title': 'Appendix surgery',
              'occurredOn': '2020-05-01',
            },
          ],
        },
        invoices: [
          Invoice(
            id: 'i1',
            number: 'INV-000001',
            patientName: patient.name,
            lines: const [InvoiceLine('Consultation', 80000)],
            discountMinor: 0,
            taxMinor: 0,
            paidMinor: 80000,
            patientId: patient.id,
            createdAt: DateTime.utc(2026, 12, 19, 5),
          ),
        ],
      );
      expect(events.first.title, contains('INV-000001'));
      expect(
        events.map((e) => e.title),
        containsAll([
          'Appointment completed',
          'Allergy recorded: Penicillin',
          'Condition: Asthma',
          'Appendix surgery',
          'Patient registered',
        ]),
      );
      expect(events.length, 6);
      final times = events.map((e) => e.at!).toList();
      expect(times, orderedEquals([...times]..sort((a, b) => b.compareTo(a))));
    });

    test('403 clinical/documents degrade, other failures are partial',
        () async {
      final repos = _repos(
        MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/clinical') || path.endsWith('/documents')) {
            return http.Response(jsonEncode({'message': 'forbidden'}), 403);
          }
          if (path.endsWith('/appointments')) {
            expect(request.url.queryParameters['patientId'], 'patient-1');
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'a1',
                    'patientId': 'patient-1',
                    'patientName': 'Ayesha Khatun',
                    'practitionerName': 'Dr. Rahman',
                    'status': 'completed',
                    'startsAt': '2026-12-19T04:00:00.000Z',
                    'reasonCategory': 'consultation',
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/diagnostics/orders')) {
            return http.Response(jsonEncode({'items': []}), 200);
          }
          if (path.endsWith('/billing/invoices')) {
            return http.Response(jsonEncode({'message': 'boom'}), 500);
          }
          return http.Response(jsonEncode({'message': 'not found'}), 404);
        }),
      );

      final result = await repos.patientTimeline(_patient);
      expect(result.events.single.title, 'Appointment completed');
      expect(result.failedSources, ['invoices']);
      expect(result.isPartial, isTrue);
    });
  });

  testWidgets('demo profile shows documents and timeline, no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Get.put(ShellController());
    final patient = DemoClinicData.instance.search('').first;
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: PatientProfileScreen(patient: patient),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Documents'), 300);
    await tester.pumpAndSettle();
    expect(find.text('blood-report.pdf'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);
    expect(find.textContaining('Demo data'), findsWidgets);

    await tester.scrollUntilVisible(find.text('Timeline').first, 300);
    await tester.pumpAndSettle();
    expect(find.text('Consultation completed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live profile uses API timeline/documents, never demo',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var downloadRequested = false;
    final session = SessionController(
      config: const ApiConfig(
        baseUrl: 'http://192.168.1.10:3000',
        demoMode: false,
      ),
      store: MemoryKeyValueStore(),
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/download-url')) {
          downloadRequested = true;
          return http.Response(
            jsonEncode({
              'url': '/api/v1/patient-documents/download/token',
              'expiresInSeconds': 300,
            }),
            200,
          );
        }
        if (path.endsWith('/documents')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'doc-1',
                'patientId': 'patient-1',
                'documentType': 'lab_report',
                'title': 'Live CBC report',
                'mimeType': 'application/pdf',
                'sizeBytes': 4096,
                'createdAt': '2026-12-20T04:30:00.000Z',
              },
            ]),
            200,
          );
        }
        if (path.endsWith('/clinical')) {
          return http.Response(jsonEncode({'message': 'forbidden'}), 403);
        }
        if (path.endsWith('/appointments')) {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'a1',
                  'patientId': 'patient-1',
                  'patientName': 'Ayesha Khatun',
                  'practitionerName': 'Dr. Rahman',
                  'status': 'completed',
                  'startsAt': '2026-12-19T04:00:00.000Z',
                  'reasonCategory': 'consultation',
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/diagnostics/orders') ||
            path.endsWith('/billing/invoices')) {
          return http.Response(jsonEncode({'items': []}), 200);
        }
        return http.Response(jsonEncode({'message': 'not found'}), 404);
      }),
    );
    Get.put(session, permanent: true);
    Get.put(ClinicData(session), permanent: true);
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.receptionist);

    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const PatientProfileScreen(patient: _patient),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Live CBC report').first, 300);
    await tester.pumpAndSettle();
    expect(find.text('blood-report.pdf'), findsNothing);
    await tester.tap(find.text('Live CBC report').first);
    await tester.pumpAndSettle();
    expect(downloadRequested, isTrue);

    await tester.scrollUntilVisible(find.text('Timeline').first, 300);
    await tester.pumpAndSettle();
    expect(find.text('Appointment completed'), findsOneWidget);
    expect(find.text('Consultation completed'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
