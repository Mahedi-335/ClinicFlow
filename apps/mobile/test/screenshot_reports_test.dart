import 'dart:io';

import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/features/more/reports_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/chunk2-reports.png.
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_reports_test.dart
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
    'render reports 360x780',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.reset();
      final shell = Get.put(ShellController());
      shell.selectRole(ClinicRole.administrator);
      await tester.pumpWidget(
        GetMaterialApp(
          translations: ClinicTranslations(),
          locale: const Locale('en', 'US'),
          debugShowCheckedModeBanner: false,
          home: const Scaffold(
            backgroundColor: Color(0xFFF4F7F5),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(18, 14, 18, 24),
                child: ReportsScreen(embedded: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk2-reports.png',
        ),
      );
    },
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
