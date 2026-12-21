import 'dart:io';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/repositories/staff_repository.dart';
import 'package:clinicflow/features/more/staff_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/staff-*.png at 360x780.
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_staff_test.dart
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

  Future<void> render(
    WidgetTester tester,
    String file, {
    Future<void> Function(WidgetTester)? interact,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Get.reset();
    DemoStaff.instance.reset();
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        theme: clinicFlowTheme(),
        debugShowCheckedModeBanner: false,
        home: const StaffScreen(),
      ),
    );
    await tester.pumpAndSettle();
    if (interact != null) await interact(tester);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('../../../docs/app-screenshots/$file'),
    );
  }

  testWidgets(
    'render staff list 360x780',
    (tester) => render(tester, 'staff-list.png'),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render edit roles sheet 360x780',
    (tester) => render(
      tester,
      'staff-edit-roles.png',
      interact: (tester) async {
        await tester.tap(find.byTooltip('Arif Hossain'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit roles & access'));
        await tester.pumpAndSettle();
      },
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render invite sheet 360x780',
    (tester) => render(
      tester,
      'staff-invite.png',
      interact: (tester) async {
        await tester.scrollUntilVisible(
          find.text('Invite staff member'),
          300,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Invite staff member'));
        await tester.pumpAndSettle();
      },
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render suspend confirm 360x780',
    (tester) => render(
      tester,
      'staff-suspend-confirm.png',
      interact: (tester) async {
        await tester.tap(find.byTooltip('Arif Hossain'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Suspend'));
        await tester.pumpAndSettle();
      },
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
