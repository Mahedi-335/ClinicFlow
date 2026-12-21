import 'package:clinicflow/app/clinicflow_app.dart';
import 'package:clinicflow/app/translations.dart';
import 'package:clinicflow/core/models/models.dart';
import 'package:clinicflow/features/billing/billing_screen.dart';
import 'package:clinicflow/features/consultation/doctor_workspace.dart';
import 'package:clinicflow/features/patients/patients_screens.dart';
import 'package:clinicflow/features/queue/queue_screen.dart';
import 'package:clinicflow/features/shell/role_shell.dart';
import 'package:clinicflow/features/shell/shell_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

Future<void> pumpShell(WidgetTester tester, {ClinicRole? role}) async {
  Get.reset();
  final shell = Get.put(ShellController());
  if (role != null) shell.selectRole(role);
  await tester.pumpWidget(
    GetMaterialApp(
      translations: ClinicTranslations(),
      locale: const Locale('en', 'US'),
      home: const RoleShell(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Get.reset());
  tearDown(() => Get.reset());

  testWidgets('login validation blocks bad email and short password', (
    tester,
  ) async {
    await tester.pumpWidget(const ClinicFlowApp(startAtSplash: false));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'not-an-email',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'short',
    );
    await tester.tap(find.widgetWithText(InkWell, 'Sign in').last);
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
  });

  testWidgets('role navigation filters clinical and billing sections', (
    tester,
  ) async {
    await pumpShell(tester, role: ClinicRole.receptionist);
    expect(find.text('Appointments'), findsWidgets);
    final tabs =
        Get.find<ShellController>().destinations.map((d) => d.tab).toList();
    expect(tabs, isNot(contains(ShellTab.consult)));
    expect(tabs, isNot(contains(ShellTab.billing)));

    // Role switcher lives in More > Settings now, not a header chip row.
    Get.find<ShellController>().selectRole(ClinicRole.billing);
    await tester.pumpAndSettle();
    // Billing role must not get the doctor workspace tab.
    final billingTabs =
        Get.find<ShellController>().destinations.map((d) => d.tab).toList();
    expect(billingTabs, contains(ShellTab.billing));
    expect(billingTabs, isNot(contains(ShellTab.consult)));
  });

  testWidgets('duplicate warning shows candidate and never auto-merges', (
    tester,
  ) async {
    Get.put(ShellController());
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const PatientRegistrationScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'Karim Rahman',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile number'),
      '01712-345678',
    );
    await tester.ensureVisible(find.text('Register patient').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Register patient').last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Possible duplicate patient'), findsOneWidget);
    expect(find.textContaining('never merges'), findsOneWidget);
    expect(find.text('Register anyway'), findsOneWidget);
  });

  testWidgets('waiting display is privacy-safe: tokens, no patient names', (
    tester,
  ) async {
    Get.put(ShellController());
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const WaitingDisplayScreen(),
      ),
    );
    // Pulse rings animate continuously by design; pump fixed frames.
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('A-014'), findsWidgets);
    expect(find.textContaining('Mohammad Abdul'), findsNothing);
    expect(find.textContaining('আয়েশা'), findsNothing);
    expect(find.textContaining('01712'), findsNothing);
  });

  testWidgets('prescription allergy warning needs explicit confirmation', (
    tester,
  ) async {
    Get.put(ShellController());
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const PrescriptionBuilderScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Allergy: Penicillin'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Add medicine'),
      'Penicillin V',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('I understand this patient is allergic'),
      findsOneWidget,
    );
  });

  testWidgets('billing balance is server-style minor-unit math', (
    tester,
  ) async {
    final shell = Get.put(ShellController());
    shell.selectRole(ClinicRole.billing);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        home: const Scaffold(
          body: SingleChildScrollView(child: BillingScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // INV-000912: 800 + 1200 - 200 discount = 1800, paid 1000, balance 800.
    expect(find.textContaining('Balance ৳800.00'), findsOneWidget);
    expect(formatMoney(180000), '৳1,800.00');
  });

  testWidgets('language toggle switches navigation to Bangla', (tester) async {
    await pumpShell(tester);
    expect(find.text('Home'), findsWidgets);
    Get.find<ShellController>().toggleLanguage();
    await tester.pumpAndSettle();
    expect(find.text('হোম'), findsWidgets);
  });

  testWidgets('large text and long names do not overflow key screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Get.put(ShellController());
    await tester.pumpWidget(
      GetMaterialApp(
        translations: ClinicTranslations(),
        locale: const Locale('en', 'US'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const RoleShell(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Long patient name renders with ellipsis, not overflow.
    await tester.tap(find.text('Patients').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Mohammad Abdul Karim'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
