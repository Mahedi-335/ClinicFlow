import 'dart:io';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/more/more_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/chunk5-notifications.png.
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_notifications_test.dart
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
    'render notifications 360x780',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.reset();
      final session = SessionController(
        config: const ApiConfig.demo(),
        store: MemoryKeyValueStore(),
      );
      Get.put(session, permanent: true);
      Get.put(ClinicData(session), permanent: true);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: clinicFlowTheme(),
          translations: ClinicTranslations(),
          locale: const Locale('en', 'US'),
          debugShowCheckedModeBanner: false,
          home: const NotificationsScreen(),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk5-notifications.png',
        ),
      );
    },
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
