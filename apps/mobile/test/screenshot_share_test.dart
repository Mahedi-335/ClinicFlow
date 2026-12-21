import 'dart:io';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/repositories/repositories.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/billing/billing_screen.dart';
import 'package:clinicflow/features/consultation/doctor_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/chunk4-share-receipt.png and
/// chunk4-share-prescription.png (360x780, Bangla labels).
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_share_test.dart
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

void _demoSession() {
  Get.reset();
  final session = SessionController(
    config: const ApiConfig.demo(),
    store: MemoryKeyValueStore(),
  );
  Get.put(session, permanent: true);
  Get.put(ClinicData(session), permanent: true);
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GetMaterialApp(
      theme: clinicFlowTheme(),
      translations: ClinicTranslations(),
      locale: const Locale('bn', 'BD'),
      debugShowCheckedModeBanner: false,
      home: home,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(_loadFonts);
  const skip = !bool.fromEnvironment('RENDER_SCREENSHOT');

  testWidgets(
    'render receipt share 360x780',
    (tester) async {
      _demoSession();
      await _pump(
        tester,
        ReceiptScreen(invoice: DemoClinicData.instance.invoices().first),
      );
      await tester.pumpAndSettle();
      // Bring the Share/Copy note fully into the 360x780 frame.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -90));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk4-share-receipt.png',
        ),
      );
    },
    skip: skip,
  );

  testWidgets(
    'render prescription share 360x780',
    (tester) async {
      _demoSession();
      await _pump(tester, const PrescriptionBuilderScreen());
      await tester.ensureVisible(find.text('প্রেসক্রিপশন সাইন করুন'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('প্রেসক্রিপশন সাইন করুন'));
      await tester.pump();
      // Let the signed snackbar leave so it cannot cover the buttons.
      for (var round = 0; round < 2; round++) {
        await tester.pump(const Duration(seconds: 4));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      await tester.ensureVisible(find.text('শেয়ার'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk4-share-prescription.png',
        ),
      );
    },
    skip: skip,
  );
}
