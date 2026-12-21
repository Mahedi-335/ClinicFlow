import 'dart:io';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/features/billing/billing_screen.dart';
import 'package:clinicflow/features/queue/queue_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/chunk6-billing-display.png at
/// 360x780: invoice adjustment + refund decision (top, as the
/// administrator who may approve) and the Queue waiting-display
/// settings card (bottom), stacked as one proof sheet. Skipped in
/// normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_chunk6_test.dart
Future<void> _loadFonts() async {
  const material =
      '/home/hatch/workspace/.tooling/flutter/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      final file = File(path);
      if (file.existsSync()) {
        loader.addFont(
          file.readAsBytes().then((b) => ByteData.view(b.buffer)),
        );
      }
    }
    await loader.load();
  }

  await load('Roboto', [
    '$material/Roboto-Regular.ttf',
    '$material/Roboto-Medium.ttf',
    '$material/Roboto-Bold.ttf',
    '$material/Roboto-Black.ttf',
  ]);
  await load('MaterialIcons', ['$material/MaterialIcons-Regular.otf']);
  await load('Noto Sans Bengali', [
    '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansBengali-Bold.ttf',
  ]);
}

void main() {
  setUpAll(_loadFonts);

  testWidgets(
    'render chunk6 billing + display settings 360x780',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.reset();
      final shell = Get.put(ShellController());
      shell.selectRole(ClinicRole.administrator);
      await Get.find<ClinicData>().start();
      await tester.pumpWidget(
        GetMaterialApp(
          translations: ClinicTranslations(),
          locale: const Locale('en', 'US'),
          theme: clinicFlowTheme(),
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: ClinicColors.surface,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Expanded(
                  child: InvoiceDetailScreen(
                    invoice: Invoice(
                      id: 'i3',
                      number: 'INV-000908',
                      patientName: 'Nasrin Akter',
                      lines: [
                        InvoiceLine('Consultation', 80000),
                        InvoiceLine('TSH', 90000),
                      ],
                      discountMinor: 0,
                      taxMinor: 8500,
                      paidMinor: 50000,
                      adjustmentMinor: -28500,
                      adjustments: [
                        InvoiceAdjustment(
                          id: 'adj-1',
                          kind: 'credit',
                          amountMinor: 28500,
                          reason: 'TSH not done',
                        ),
                      ],
                      refunds: [
                        InvoiceRefund(
                          id: 'demo-refund-1',
                          amountMinor: 20000,
                          reason: 'Duplicate charge at desk (demo)',
                          status: 'requested',
                          requestedByUserId: 'demo-billing-officer',
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  color: ClinicColors.navy,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.page,
                    vertical: Space.sm,
                  ),
                  child: const Text(
                    'Queue - waiting display settings (branch + doctor)',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.page,
                    Space.md,
                    Space.page,
                    Space.lg,
                  ),
                  child: WaitingDisplaySettingsCard(),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Invoice adjustments').last,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text('Invoice adjustments').last),
        alignment: 0.05,
      );
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, -70),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk6-billing-display.png',
        ),
      );
    },
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
