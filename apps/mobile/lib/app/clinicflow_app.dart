import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../features/auth/auth_screens.dart';
import '../features/shell/shell_controller.dart';
import 'theme.dart';
import 'translations.dart';

class ClinicFlowApp extends StatelessWidget {
  const ClinicFlowApp({super.key, this.startAtSplash = true});

  /// Tests can start at login to avoid splash timers.
  final bool startAtSplash;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<ShellController>()) {
      Get.put(ShellController());
    }
    return GetMaterialApp(
      title: 'ClinicFlow',
      debugShowCheckedModeBanner: false,
      theme: clinicFlowTheme(),
      translations: ClinicTranslations(),
      locale: const Locale('en', 'US'),
      fallbackLocale: const Locale('en', 'US'),
      home: startAtSplash ? const SplashScreen() : const LoginScreen(),
    );
  }
}
