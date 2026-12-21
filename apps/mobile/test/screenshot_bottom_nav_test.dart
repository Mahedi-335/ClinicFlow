import 'dart:io';

import 'package:clinicflow/app/clinicflow_app.dart';
import 'package:clinicflow/core/api/clinicflow_api_client.dart';
import 'package:clinicflow/core/session/clinic_data.dart';
import 'package:clinicflow/core/session/session.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Renders Sample 1 light docked bottom nav at 360dp:
/// dashboard, patients, Bangla dashboard, large-text dashboard.
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_bottom_nav_test.dart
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
    'render light docked bottom nav 360x780',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.reset();
      const config = ApiConfig(baseUrl: '', demoMode: true);
      final session = SessionController(
        config: config,
        store: MemoryKeyValueStore(),
        httpClient: MockClient((request) async => http.Response('{}', 200)),
      );
      Get.put(session, permanent: true);
      Get.put(ClinicData(session), permanent: true);
      final shell = Get.put(ShellController(), permanent: true);
      await tester.pumpWidget(
        const ClinicFlowApp(startAtSplash: false, config: config),
      );
      await tester.pumpAndSettle();
      // Demo login -> Explore demo if present, else sign in demo.
      if (find.text('Explore demo').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('Explore demo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Explore demo'));
        await tester.pumpAndSettle();
      }
      await expectLater(
        find.byType(GetMaterialApp),
        matchesGoldenFile('../../../docs/app-screenshots/bottom-nav-new.png'),
      );

      // Patients tab (receptionist role has it).
      shell.selectRole(ClinicRole.receptionist);
      await tester.pumpAndSettle();
      final patientsIndex = shell.destinations.indexWhere(
        (d) => d.tab == ShellTab.patients,
      );
      shell.selectTab(patientsIndex);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(GetMaterialApp),
        matchesGoldenFile(
          '../../../docs/app-screenshots/bottom-nav-patients.png',
        ),
      );

      // Bangla dashboard.
      shell.selectRole(ClinicRole.administrator);
      shell.selectTab(0);
      shell.toggleLanguage();
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(GetMaterialApp),
        matchesGoldenFile(
          '../../../docs/app-screenshots/bottom-nav-bangla.png',
        ),
      );
      shell.toggleLanguage();
      await tester.pumpAndSettle();
    },
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
