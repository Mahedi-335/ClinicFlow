import 'dart:io';

import 'package:clinicflow/app/theme.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/repositories/facility_repository.dart';
import 'package:clinicflow/features/more/departments_rooms_screen.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Renders docs/app-screenshots/departments-*.png at 360x780.
/// Skipped in normal runs; regenerate with:
/// flutter test --dart-define=RENDER_SCREENSHOT=true --update-goldens \
///   test/screenshot_departments_rooms_test.dart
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
    Locale locale = const Locale('en', 'US'),
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Get.reset();
    DemoFacilityStructure.instance.reset();
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.administrator);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: locale,
        theme: clinicFlowTheme(),
        debugShowCheckedModeBanner: false,
        home: const DepartmentsRoomsScreen(),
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
    'render departments list 360x780',
    (tester) => render(tester, 'departments-list.png'),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render departments list bangla 360x780',
    (tester) => render(
      tester,
      'departments-list-bangla.png',
      locale: const Locale('bn', 'BD'),
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render add department sheet 360x780',
    (tester) => render(
      tester,
      'departments-add.png',
      interact: (tester) async {
        await tester.scrollUntilVisible(find.text('Add department'), 300);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add department'));
        await tester.pumpAndSettle();
      },
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render add room sheet 360x780',
    (tester) => render(
      tester,
      'departments-add-room.png',
      interact: (tester) async {
        await tester.tap(find.byTooltip('Medicine'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add room').last);
        await tester.pumpAndSettle();
      },
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );

  testWidgets(
    'render delete department confirm 360x780',
    (tester) => render(
      tester,
      'departments-delete-confirm.png',
      interact: (tester) async {
        await tester.tap(find.byTooltip('Medicine'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
      },
    ),
    skip: !const bool.fromEnvironment('RENDER_SCREENSHOT'),
  );
}
