import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/repositories/repositories.dart';
import 'package:clinicflow/features/patients/patients_screens.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/chunk1-patient-profile.png.
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_patient_profile_test.dart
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
    'render patient profile 360x780',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.reset();
      Get.put(ShellController());
      final patient = DemoClinicData.instance.search('').first;
      await tester.pumpWidget(
        GetMaterialApp(
          translations: ClinicTranslations(),
          locale: const Locale('en', 'US'),
          debugShowCheckedModeBanner: false,
          home: PatientProfileScreen(patient: patient),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Documents'), 300);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(PatientProfileScreen),
        matchesGoldenFile(
          '../../../docs/app-screenshots/chunk1-patient-profile.png',
        ),
      );
    },
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
