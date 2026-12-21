import 'dart:convert';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/core/repositories/repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/core/share/share_copy_buttons.dart';
import 'package:clinicflow/core/share/share_text.dart';
import 'package:clinicflow/features/billing/billing_screen.dart';
import 'package:clinicflow/features/consultation/doctor_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _date = DateTime(2026, 12, 21);

Invoice _invoice() => const Invoice(
      id: 'i1',
      number: 'INV-000912',
      patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
      lines: [
        InvoiceLine('Consultation', 80000),
        InvoiceLine('HbA1c', 120000),
      ],
      discountMinor: 20000,
      taxMinor: 0,
      paidMinor: 100000,
    );

void _demoSession() {
  final session = SessionController(
    config: const ApiConfig.demo(),
    store: MemoryKeyValueStore(),
  );
  Get.put(session, permanent: true);
  Get.put(ClinicData(session), permanent: true);
}

void _liveSession(MockClient client) {
  final session = SessionController(
    config: const ApiConfig(
      baseUrl: 'http://192.168.1.10:3000',
      demoMode: false,
    ),
    store: MemoryKeyValueStore(),
    httpClient: client,
  )
    ..user = const SessionUser(
      userId: 'u1',
      email: 'doctor@clinic.test',
      displayName: 'Dr. Live',
      organizationId: 'org-1',
      membershipId: 'm1',
      roles: [
        RoleAssignment(role: 'doctor', facilityId: null, permissions: {}),
      ],
    )
    ..facilities = const [Facility(id: 'fac-1', name: 'Main Chamber')]
    ..facilityId = 'fac-1';
  Get.put(session, permanent: true);
  Get.put(ClinicData(session), permanent: true);
}

/// Captures Clipboard.setData platform calls; returns the holder.
List<String> _captureClipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return copied;
}

/// Lets a GetX snackbar finish entering, then drains it so no
/// ticker is left running at test end.
Future<void> _settleSnack(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _drainSnack(WidgetTester tester) async {
  // Snackbars queue (e.g. signed, then copied): drain two rounds.
  for (var round = 0; round < 2; round++) {
    await tester.pump(const Duration(seconds: 4));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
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

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  group('receipt share text', () {
    test('demo invoice: clinic, number, date, patient, items, totals', () {
      final text = receiptShareTextFromInvoice(
        _invoice(),
        clinicName: 'Demo Care Clinic',
        date: _date,
      );
      expect(text, contains('Demo Care Clinic'));
      expect(text, contains('Receipt INV-000912'));
      expect(text, contains('Date: 21 Dec 2026'));
      expect(
        text,
        contains('Patient: Mohammad Abdul Karim Chowdhury Rahman'),
      );
      expect(text, contains('- Consultation: ৳800.00'));
      expect(text, contains('- HbA1c: ৳1,200.00'));
      expect(text, contains('Subtotal: ৳2,000.00'));
      expect(text, contains('Discount: -৳200.00'));
      expect(text, contains('Total: ৳1,800.00'));
      expect(text, contains('Paid: ৳1,000.00'));
      expect(text, contains('Balance due: ৳800.00'));
      expect(text, contains('Status: Balance due'));
    });

    test('Bangla labels and paid-in-full status', () {
      final text = receiptShareTextFromInvoice(
        const Invoice(
          id: 'i2',
          number: 'INV-000913',
          patientName: 'আয়েশা সিদ্দিকা খাতুন',
          lines: [InvoiceLine('Consultation', 80000)],
          discountMinor: 0,
          taxMinor: 0,
          paidMinor: 80000,
        ),
        clinicName: 'Demo Care Clinic',
        date: _date,
        bangla: true,
      );
      expect(text, contains('রসিদ INV-000913'));
      expect(text, contains('তারিখ: 21 Dec 2026'));
      expect(text, contains('রোগী: আয়েশা সিদ্দিকা খাতুন'));
      expect(text, contains('মোট: ৳800.00'));
      expect(text, contains('পরিশোধিত: ৳800.00'));
      expect(text, contains('বকেয়া: ৳0.00'));
      expect(text, contains('অবস্থা: সম্পূর্ণ পরিশোধিত'));
      // No discount/tax: no subtotal clutter.
      expect(text, isNot(contains('উপমোট')));
    });

    test('live receipt data: server clinic, patient no., quantity, date', () {
      final text = receiptShareTextFromReceiptData({
        'clinic': {
          'organizationName': 'Live Org',
          'facilityName': 'Sherpur Chamber',
        },
        'patient': {'name': 'Nasrin Akter', 'patientNumber': 'P-000131'},
        'invoice': {
          'invoiceNumber': 'INV-1001',
          'issuedAt': '2026-12-20T04:00:00.000Z',
          'subtotalMinor': 170000,
          'discountMinor': 0,
          'taxMinor': 8500,
          'totalMinor': 178500,
          'paidMinor': 50000,
          'balanceDueMinor': 128500,
        },
        'lines': [
          {
            'description': 'Consultation',
            'quantity': 1,
            'lineTotalMinor': 80000,
          },
          {'description': 'TSH', 'quantity': 2, 'lineTotalMinor': 90000},
        ],
      });
      expect(text, isNotNull);
      expect(text, contains('Sherpur Chamber'));
      expect(text, contains('Receipt INV-1001'));
      expect(text, contains('Patient: Nasrin Akter · P-000131'));
      expect(text, contains('- TSH × 2: ৳900.00'));
      expect(text, contains('Tax: ৳85.00'));
      expect(text, contains('Total: ৳1,785.00'));
      expect(text, contains('Balance due: ৳1,285.00'));
    });

    test('empty receipt payload falls back (null)', () {
      expect(receiptShareTextFromReceiptData(const {}), isNull);
    });
  });

  group('prescription share text', () {
    test('demo items: clinic, Rx number, date, medicines, advice', () {
      final text = prescriptionShareTextFromItems(
        clinicName: 'Demo Care Clinic',
        doctorName: 'Dr. Farhana Rahman',
        prescriptionNumber: 'RX-000453',
        patientName: 'Mohammad Abdul Karim Chowdhury Rahman',
        patientDetail: '46 years · Male · P-000128',
        items: DemoClinicData.instance.draftPrescription(),
        advice: 'Review in 14 days with fasting glucose report.',
        date: _date,
      );
      expect(text, contains('Demo Care Clinic'));
      expect(text, contains('Dr. Farhana Rahman'));
      expect(text, contains('Prescription RX-000453'));
      expect(text, contains('Date: 21 Dec 2026'));
      expect(text, contains('P-000128'));
      expect(text, contains('1. Metformin 500 mg'));
      expect(text, contains('1+0+1 · 30 days · After food · Qty 60'));
      expect(text, contains('2. Amlodipine 5 mg'));
      expect(
        text,
        contains('Advice: Review in 14 days with fasting glucose report.'),
      );
    });

    test('Bangla labels; placeholder strength is omitted', () {
      final text = prescriptionShareTextFromItems(
        clinicName: 'Demo Care Clinic',
        prescriptionNumber: 'RX-000453',
        patientName: 'আয়েশা সিদ্দিকা খাতুন',
        items: const [
          MedicationItem(
            name: 'Paracetamol',
            strength: '—',
            frequency: '1+1+1',
            durationDays: 5,
            instruction: 'After food',
          ),
        ],
        date: _date,
        bangla: true,
      );
      expect(text, contains('প্রেসক্রিপশন RX-000453'));
      expect(text, contains('রোগী: আয়েশা সিদ্দিকা খাতুন'));
      expect(text, contains('ওষুধ:'));
      expect(text, contains('1. Paracetamol\n'));
      expect(text, contains('5 দিন'));
      expect(text, contains('পরিমাণ 15'));
      expect(text, isNot(contains('পরামর্শ')));
    });

    test('live print-data: server values win, phone/DOB never shared', () {
      final text = prescriptionShareTextFromPrintData({
        'printData': {
          'clinic': {
            'organizationName': 'Live Org',
            'facilityName': 'Sherpur Chamber',
          },
          'patient': {
            'patientNumber': 'P-000200',
            'fullName': 'Tanvir Hasan',
            'dateOfBirth': '2018-01-01',
            'sex': 'Male',
            'phone': '01512-345678',
          },
          'practitioner': {
            'fullName': 'Live Doctor',
            'title': 'Dr.',
            'registrationNumber': 'A-12345',
          },
          'prescription': {
            'prescriptionNumber': 'RX-9001',
            'signedAt': '2026-12-20T04:00:00.000Z',
            'advice': 'Drink more water.',
            'followUpDate': '2027-01-03T00:00:00.000Z',
            'items': [
              {
                'medicineName': 'Cetirizine',
                'strength': '10 mg',
                'frequencyCode': '0+0+1',
                'frequencyText': 'At night',
                'durationDays': 7,
                'quantity': 7,
                'instructions': 'After food',
              },
            ],
          },
          'signatureBlock': {
            'practitionerName': 'Dr. Live Doctor',
            'registrationNumber': 'A-12345',
            'signedAt': '2026-12-20T04:00:00.000Z',
          },
        },
      });
      expect(text, isNotNull);
      expect(text, contains('Sherpur Chamber'));
      expect(text, contains('Dr. Live Doctor · Reg. A-12345'));
      expect(text, contains('Prescription RX-9001'));
      expect(text, contains('Patient: Tanvir Hasan · Male · P-000200'));
      expect(text, contains('1. Cetirizine 10 mg'));
      expect(text, contains('At night · 7 days · After food · Qty 7'));
      expect(text, contains('Advice: Drink more water.'));
      expect(text, contains('Follow-up: 3 Jan 2027'));
      expect(text, isNot(contains('01512')));
      expect(text, isNot(contains('2018')));
    });

    test('empty print-data falls back (null)', () {
      expect(prescriptionShareTextFromPrintData(const {}), isNull);
      expect(
        prescriptionShareTextFromPrintData(const {'printData': {}}),
        isNull,
      );
    });
  });

  group('Share/Copy buttons', () {
    testWidgets('share and copy send the provider text; Bangla labels',
        (tester) async {
      final shared = <(String, String)>[];
      final copied = <String>[];
      await _pump(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(18),
            child: ShareCopyButtons(
              subject: 'রসিদ INV-1',
              textProvider: () async => 'summary text',
              shareFn: (text, subject) async => shared.add((text, subject)),
              copyFn: (text) async => copied.add(text),
            ),
          ),
        ),
        locale: const Locale('bn', 'BD'),
      );
      expect(find.text('শেয়ার'), findsOneWidget);
      expect(find.text('কপি করুন'), findsOneWidget);
      expect(find.text('টেক্সট সারসংক্ষেপ শেয়ার হবে।'), findsOneWidget);
      expect(find.textContaining('প্রিন্ট'), findsNothing);
      expect(find.textContaining('Print'), findsNothing);
      expect(find.textContaining('PDF'), findsNothing);

      await tester.tap(find.text('শেয়ার'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(shared, [('summary text', 'রসিদ INV-1')]);

      await tester.tap(find.text('কপি করুন'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copied, ['summary text']);
      await _settleSnack(tester);
      expect(find.textContaining('কপি হয়েছে'), findsOneWidget);
      await _drainSnack(tester);
    });

    testWidgets('failed share points at Copy instead of claiming success',
        (tester) async {
      await _pump(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(18),
            child: ShareCopyButtons(
              subject: 'Receipt INV-1',
              textProvider: () async => 'summary text',
              shareFn: (text, subject) async =>
                  throw StateError('no share sheet'),
              copyFn: (text) async {},
            ),
          ),
        ),
      );
      await tester.tap(find.text('Share'));
      await _settleSnack(tester);
      expect(find.text('Could not share. Use Copy instead.'), findsOneWidget);
      await _drainSnack(tester);
    });
  });

  group('owner screens', () {
    testWidgets('demo receipt: Share/Copy only, copy holds Bangla summary',
        (tester) async {
      _demoSession();
      final copied = _captureClipboard(tester);
      await _pump(
        tester,
        ReceiptScreen(invoice: _invoice()),
        locale: const Locale('bn', 'BD'),
      );
      expect(find.text('Demo Care Clinic'), findsOneWidget);
      expect(find.text('শেয়ার'), findsOneWidget);
      expect(find.text('কপি করুন'), findsOneWidget);
      expect(find.textContaining('প্রিন্ট'), findsNothing);
      expect(find.textContaining('PDF'), findsNothing);
      // The signed snackbar covers the buttons; let it leave first.
      await _drainSnack(tester);

      await tester.ensureVisible(find.text('কপি করুন'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('কপি করুন'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copied, hasLength(1));
      expect(copied.single, contains('রসিদ INV-000912'));
      expect(copied.single, contains('মোট: ৳1,800.00'));
      expect(copied.single, contains('বকেয়া: ৳800.00'));
      await _drainSnack(tester);
    });

    testWidgets('demo prescription: sign, then Share/Copy only',
        (tester) async {
      _demoSession();
      final copied = _captureClipboard(tester);
      await _pump(
        tester,
        const PrescriptionBuilderScreen(),
        locale: const Locale('bn', 'BD'),
      );
      // No share before signing.
      expect(find.text('শেয়ার'), findsNothing);

      await tester.ensureVisible(find.text('প্রেসক্রিপশন সাইন করুন'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('প্রেসক্রিপশন সাইন করুন'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('শেয়ার'), findsOneWidget);
      expect(find.text('কপি করুন'), findsOneWidget);
      expect(find.textContaining('প্রিন্ট'), findsNothing);
      expect(find.textContaining('PDF'), findsNothing);
      // The signed snackbar covers the buttons; let it leave first.
      await _drainSnack(tester);

      await tester.ensureVisible(find.text('কপি করুন'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('কপি করুন'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copied, hasLength(1));
      expect(copied.single, contains('প্রেসক্রিপশন RX-000453'));
      expect(copied.single, contains('Metformin 500 mg'));
      expect(copied.single, contains('পরামর্শ:'));
      await _drainSnack(tester);
    });

    testWidgets('live receipt copies server receipt data', (tester) async {
      _liveSession(
        MockClient((request) async {
          if (request.url.path == '/api/v1/billing/invoices/i9/receipt') {
            return http.Response(
              jsonEncode({
                'clinic': {'facilityName': 'Sherpur Chamber'},
                'patient': {
                  'name': 'Nasrin Akter',
                  'patientNumber': 'P-000131',
                },
                'invoice': {
                  'invoiceNumber': 'INV-1001',
                  'issuedAt': '2026-12-20T04:00:00.000Z',
                  'subtotalMinor': 80000,
                  'discountMinor': 0,
                  'taxMinor': 0,
                  'totalMinor': 80000,
                  'paidMinor': 80000,
                  'balanceDueMinor': 0,
                },
                'lines': [
                  {
                    'description': 'Consultation',
                    'quantity': 1,
                    'lineTotalMinor': 80000,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{}', 404);
        }),
      );
      final copied = _captureClipboard(tester);
      await _pump(
        tester,
        const ReceiptScreen(
          invoice: Invoice(
            id: 'i9',
            number: 'INV-1001',
            patientName: 'Nasrin Akter',
            lines: [InvoiceLine('Consultation', 80000)],
            discountMinor: 0,
            taxMinor: 0,
            paidMinor: 80000,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      // Server clinic replaces any demo name in live mode.
      expect(find.text('Sherpur Chamber'), findsOneWidget);
      expect(find.text('Demo Care Clinic'), findsNothing);

      await tester.ensureVisible(find.text('Copy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copied, hasLength(1));
      expect(copied.single, contains('Sherpur Chamber'));
      expect(copied.single, contains('Patient: Nasrin Akter · P-000131'));
      expect(copied.single, contains('Status: Paid in full'));
      await _drainSnack(tester);
    });

    testWidgets('live prescription copies signed print-data', (tester) async {
      _liveSession(
        MockClient((request) async {
          final path = request.url.path;
          Map<String, dynamic> body;
          if (path == '/api/v1/prescriptions' && request.method == 'POST') {
            body = {'id': 'rx1', 'prescriptionNumber': 'RX-9001'};
          } else if (path == '/api/v1/prescriptions/rx1/sign') {
            body = {'id': 'rx1', 'prescriptionNumber': 'RX-9001'};
          } else if (path == '/api/v1/prescriptions/rx1/print-data') {
            body = {
              'printData': {
                'clinic': {'facilityName': 'Sherpur Chamber'},
                'patient': {
                  'patientNumber': 'P-000200',
                  'fullName': 'Tanvir Hasan',
                  'sex': 'Male',
                  'phone': '01512-345678',
                },
                'prescription': {
                  'prescriptionNumber': 'RX-9001',
                  'signedAt': '2026-12-20T04:00:00.000Z',
                  'advice': 'Drink more water.',
                  'items': [
                    {
                      'medicineName': 'Cetirizine',
                      'strength': '10 mg',
                      'frequencyCode': '0+0+1',
                      'durationDays': 7,
                      'quantity': 7,
                      'instructions': 'After food',
                    },
                  ],
                },
                'signatureBlock': {
                  'practitionerName': 'Dr. Live Doctor',
                  'registrationNumber': 'A-12345',
                },
              },
            };
          } else {
            return http.Response('{}', 404);
          }
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final copied = _captureClipboard(tester);
      const patient = Patient(
        id: 'p9',
        patientNumber: 'P-000200',
        name: 'Tanvir Hasan',
        phone: '01512-345678',
        ageLabel: '8 years',
        sex: 'Male',
      );
      await _pump(
        tester,
        const PrescriptionBuilderScreen(
          encounterId: 'enc-1',
          patient: patient,
        ),
      );
      // Live preview must not show demo clinic/doctor/advice.
      expect(find.text('Demo Care Clinic'), findsNothing);
      expect(find.textContaining('fasting glucose'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextField, 'Add medicine'),
        'Cetirizine',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Add medicine').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add medicine').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.ensureVisible(find.text('Sign prescription'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign prescription'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.textContaining('Print'), findsNothing);
      // Advice from print-data now shows in the preview.
      expect(find.textContaining('Drink more water.'), findsOneWidget);
      await _drainSnack(tester);

      await tester.ensureVisible(find.text('Copy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copied, hasLength(1));
      expect(copied.single, contains('Sherpur Chamber'));
      expect(copied.single, contains('Prescription RX-9001'));
      expect(copied.single, contains('Cetirizine 10 mg'));
      expect(copied.single, contains('Advice: Drink more water.'));
      expect(copied.single, isNot(contains('01512')));
      await _drainSnack(tester);
    });
  });
}
