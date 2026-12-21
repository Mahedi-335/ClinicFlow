import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/core/repositories/api_repositories.dart';
import 'package:clinicflow/core/repositories/repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/display_settings.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/billing/billing_screen.dart';
import 'package:clinicflow/features/queue/queue_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

Invoice _invoice({
  int paidMinor = 50000,
  List<InvoiceRefund> refunds = const [],
  List<InvoiceAdjustment> adjustments = const [],
  int adjustmentMinor = 0,
}) =>
    Invoice(
      id: 'i-test',
      number: 'INV-TEST',
      patientName: 'Nasrin Akter',
      lines: const [
        InvoiceLine('Consultation', 80000),
        InvoiceLine('TSH', 90000),
      ],
      discountMinor: 0,
      taxMinor: 8500,
      paidMinor: paidMinor,
      adjustments: adjustments,
      adjustmentMinor: adjustmentMinor,
      refunds: refunds,
    );

const _pendingRefund = InvoiceRefund(
  id: 'r1',
  amountMinor: 20000,
  reason: 'Duplicate charge',
  status: 'requested',
  requestedByUserId: 'demo-billing-officer',
);

Future<ShellController> _pump(
  WidgetTester tester,
  Widget home, {
  ClinicRole role = ClinicRole.billing,
  Locale locale = const Locale('en', 'US'),
}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Get.reset();
  final shell = Get.put(ShellController());
  shell.selectRole(role);
  await Get.find<ClinicData>().start();
  await tester.pumpWidget(
    GetMaterialApp(
      translations: ClinicTranslations(),
      locale: locale,
      theme: clinicFlowTheme(),
      debugShowCheckedModeBanner: false,
      home: home,
    ),
  );
  await tester.pump();
  return shell;
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    160,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
}

void main() {
  group('invoice adjustment and refund math', () {
    test('credit and write-off reduce balance, debit increases it', () {
      final credit = _invoice(adjustmentMinor: -30000);
      expect(credit.totalMinor, 178500);
      expect(credit.payableMinor, 148500);
      expect(credit.balanceMinor, 98500);
      final debit = _invoice(adjustmentMinor: 10000);
      expect(debit.balanceMinor, 138500);
      expect(
        const InvoiceAdjustment(
          id: 'a',
          kind: 'write_off',
          amountMinor: 5000,
          reason: 'poor patient',
        ).signedMinor,
        -5000,
      );
    });

    test('refundable excludes pending requests', () {
      final invoice = _invoice(refunds: const [_pendingRefund]);
      expect(invoice.refundableMinor, 30000);
      expect(invoice.pendingRefund?.id, 'r1');
      expect(invoice.effectiveRefundState, 'requested');
    });

    test('invoiceFromJson parses adjustments and refunds', () {
      final invoice = invoiceFromJson({
        'id': 'inv-1',
        'invoiceNumber': 'INV-1',
        'patientName': 'Patient',
        'lines': [
          {'description': 'Consultation', 'lineTotalMinor': 80000},
        ],
        'discountMinor': 0,
        'taxMinor': 0,
        'paidMinor': 60000,
        'adjustmentMinor': -10000,
        'status': 'partially_paid',
        'adjustments': [
          {
            'id': 'adj-1',
            'kind': 'credit',
            'amountMinor': 10000,
            'reason': 'service not taken',
          },
        ],
        'refunds': [
          {
            'id': 'ref-1',
            'amountMinor': 20000,
            'reason': 'duplicate',
            'status': 'requested',
            'method': 'card',
            'requestedByUserId': 'user-9',
          },
        ],
      });
      expect(invoice.payableMinor, 70000);
      expect(invoice.balanceMinor, 10000);
      expect(invoice.adjustments.single.reason, 'service not taken');
      expect(invoice.pendingRefund?.requestedByUserId, 'user-9');
      expect(invoice.refundableMinor, 40000);
    });
  });

  group('waiting display privacy and selection', () {
    test('payload parser keeps tokens, doctor and room only', () {
      final views = displayViewsFromPayload({
        'queues': [
          {
            'practitionerName': 'Dr. A',
            'roomName': 'Room 3',
            'nowServing': 'A-014',
            'called': ['A-015'],
            'waiting': [
              {'tokenNumber': 'A-016', 'status': 'waiting'},
            ],
            'patientName': 'Must Never Show',
          },
        ],
      });
      expect(views.single.nowServing, 'A-014');
      expect(views.single.called, ['A-015']);
      expect(views.single.waiting, ['A-016']);
      expect(views.single.practitionerName, 'Dr. A');
    });

    test('demo views filter by doctor', () {
      final views = demoDisplayViews(
        DemoClinicData.instance.entries(),
        practitionerName: DemoClinicData.doctorName,
      );
      expect(views.single.nowServing, 'A-014');
      expect(
        demoDisplayViews(
          DemoClinicData.instance.entries(),
          practitionerName: 'Dr. Nobody',
        ),
        isEmpty,
      );
    });

    test('selection store round-trips and clears the doctor', () async {
      final store = DisplaySettingsStore(MemoryKeyValueStore());
      await store.save(
        const DisplaySelection(facilityId: 'fac-2', practitionerId: 'doc-1'),
      );
      var loaded = await store.load();
      expect(loaded.facilityId, 'fac-2');
      expect(loaded.practitionerId, 'doc-1');
      await store.save(const DisplaySelection(facilityId: 'fac-2'));
      loaded = await store.load();
      expect(loaded.facilityId, 'fac-2');
      expect(loaded.practitionerId, isNull);
    });
  });

  group('invoice detail demo flows', () {
    testWidgets('billing sees pending refund waiting for an approver',
        (tester) async {
      await _pump(
        tester,
        InvoiceDetailScreen(invoice: _invoice(refunds: const [_pendingRefund])),
      );
      await _scrollTo(
        tester,
        find.textContaining('another approver must decide'),
      );
      expect(find.text('Refund requested'), findsWidgets);
      expect(
        find.textContaining('You requested this refund'),
        findsOneWidget,
      );
      expect(find.text('Approve refund'), findsNothing);
      expect(find.text('Adjust invoice'), findsOneWidget);
    });

    testWidgets('credit adjustment updates the balance with a reason',
        (tester) async {
      await _pump(tester, InvoiceDetailScreen(invoice: _invoice()));
      await _scrollTo(tester, find.text('Adjust invoice'));
      await tester.tap(find.text('Adjust invoice'));
      await tester.pumpAndSettle();
      // New balance preview starts at the current balance.
      expect(find.text('New balance'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount (৳)').last,
        '285',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason (required)').last,
        'TSH not done',
      );
      await tester.pump();
      await tester.tap(find.text('Adjust invoice').last);
      await tester.pumpAndSettle();
      // 1785 total - 285 credit - 500 paid = 1000 balance.
      expect(find.textContaining('TSH not done'), findsOneWidget);
      await _scrollTo(tester, find.text('Payable after adjustment'));
      expect(find.text('৳1,500.00'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('administrator rejects a pending refund', (tester) async {
      await _pump(
        tester,
        InvoiceDetailScreen(invoice: _invoice(refunds: const [_pendingRefund])),
        role: ClinicRole.administrator,
      );
      await _scrollTo(tester, find.text('Reject refund'));
      expect(find.text('Approve refund'), findsOneWidget);
      await tester.tap(find.text('Reject refund'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reject refund').last);
      await tester.pumpAndSettle();
      expect(find.text('Refund rejected'), findsOneWidget);
      expect(find.text('Approve refund'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('administrator approves and balance reopens', (tester) async {
      await _pump(
        tester,
        InvoiceDetailScreen(invoice: _invoice(refunds: const [_pendingRefund])),
        role: ClinicRole.administrator,
      );
      await _scrollTo(tester, find.text('Approve refund'));
      await tester.tap(find.text('Approve refund'));
      await tester.pumpAndSettle();
      // 1285 balance + 200 refund = 1485 new balance in the dialog.
      expect(find.text('৳1,485.00'), findsOneWidget);
      await tester.tap(find.text('Approve refund').last);
      await tester.pumpAndSettle();
      expect(find.text('Refund approved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('requester cannot decide their own refund', (tester) async {
      await _pump(
        tester,
        InvoiceDetailScreen(
          invoice: _invoice(
            refunds: const [
              InvoiceRefund(
                id: 'r2',
                amountMinor: 10000,
                reason: 'own request',
                status: 'requested',
                requestedByUserId: 'demo-administrator',
              ),
            ],
          ),
        ),
        role: ClinicRole.administrator,
      );
      await _scrollTo(
        tester,
        find.textContaining('another approver must decide'),
      );
      expect(
        find.textContaining('another approver must decide'),
        findsOneWidget,
      );
      expect(find.text('Approve refund'), findsNothing);
    });

    testWidgets('billing requests a refund with amount and reason',
        (tester) async {
      await _pump(tester, InvoiceDetailScreen(invoice: _invoice()));
      await _scrollTo(tester, find.text('Request refund'));
      await tester.tap(find.text('Request refund'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason (required)').last,
        'Duplicate charge',
      );
      await tester.tap(find.text('Request refund').last);
      await tester.pumpAndSettle();
      expect(find.text('Refund requested'), findsWidgets);
      expect(
        find.textContaining('You requested this refund'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('Bangla labels render', (tester) async {
      await _pump(
        tester,
        InvoiceDetailScreen(invoice: _invoice()),
        locale: const Locale('bn', 'BD'),
      );
      await _scrollTo(tester, find.text('ফেরত (রিফান্ড)'));
      expect(find.text('বিল সমন্বয়'), findsWidgets);
    });
  });

  group('waiting display demo', () {
    testWidgets('settings card is on Queue and opens token-only display',
        (tester) async {
      await _pump(
        tester,
        const Scaffold(body: SingleChildScrollView(child: QueueScreen())),
        role: ClinicRole.receptionist,
      );
      await _scrollTo(tester, find.text('Waiting display settings'));
      expect(find.text('Branch'), findsOneWidget);
      expect(find.text('Doctor'), findsOneWidget);
      await tester.tap(find.text('Open waiting-room display'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('A-014'), findsOneWidget);
      expect(find.textContaining('Main Chamber'), findsOneWidget);
      // Privacy: no patient names on the public screen.
      expect(find.textContaining('Mohammad Abdul Karim'), findsNothing);
      expect(find.textContaining('আয়েশা'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('north branch selection shows no main-chamber tokens',
        (tester) async {
      await _pump(
        tester,
        const WaitingDisplayScreen(),
        role: ClinicRole.receptionist,
      );
      final data = Get.find<ClinicData>();
      await data.selectDisplay(
        facilityId: 'demo-fac-north',
        practitionerId: null,
      );
      // Reopen with the saved selection.
      await tester.pumpWidget(
        GetMaterialApp(
          translations: ClinicTranslations(),
          locale: const Locale('en', 'US'),
          theme: clinicFlowTheme(),
          home: const WaitingDisplayScreen(),
        ),
      );
      await tester.pump();
      expect(find.textContaining('North Branch'), findsOneWidget);
      expect(find.text('A-014'), findsNothing);
      expect(
        find.text('Please wait — you will be called soon'),
        findsOneWidget,
      );
    });
  });
}
