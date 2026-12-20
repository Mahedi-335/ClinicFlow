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

/// Renders the live-config login (with Explore demo) and the demo
/// dashboard at 360dp:
/// docs/app-screenshots/chunk4-explore-demo-login.png and
/// docs/app-screenshots/chunk4-explore-demo-dashboard.png
/// (stitched side by side into chunk4-explore-demo.png).
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_explore_demo_test.dart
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
    'render live login + demo dashboard 360x780',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.reset();
      const config = ApiConfig(
        baseUrl: 'http://192.168.1.10:3000',
        demoMode: false,
      );
      var calls = 0;
      final session = SessionController(
        config: config,
        store: MemoryKeyValueStore(),
        httpClient: MockClient((request) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      Get.put(session, permanent: true);
      Get.put(ClinicData(session), permanent: true);
      Get.put(ShellController(), permanent: true);
      await tester.pumpWidget(
        const ClinicFlowApp(startAtSplash: false, config: config),
      );
      await tester.pumpAndSettle();
      expect(find.text('Explore demo'), findsOneWidget);
      await expectLater(
        find.byType(GetMaterialApp),
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk4-explore-demo-login.png',
        ),
      );

      await tester.ensureVisible(find.text('Explore demo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Explore demo'));
      await tester.pumpAndSettle();
      expect(find.text('Demo data — not a real clinic'), findsOneWidget);
      expect(calls, 0);
      await expectLater(
        find.byType(GetMaterialApp),
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk4-explore-demo-dashboard.png',
        ),
      );
    },
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
