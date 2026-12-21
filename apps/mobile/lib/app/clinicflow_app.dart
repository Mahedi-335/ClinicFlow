import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/api/clinicflow_api_client.dart';
import '../core/session/clinic_data.dart';
import '../core/session/session.dart';
import '../features/auth/auth_screens.dart';
import '../features/shell/shell_controller.dart';
import 'theme.dart';
import 'translations.dart';

class ClinicFlowApp extends StatelessWidget {
  const ClinicFlowApp({
    super.key,
    this.startAtSplash = true,
    this.config = const ApiConfig.demo(),
  });

  /// Tests start at login in demo mode to avoid splash timers/network.
  final bool startAtSplash;

  /// Real runs pass ApiConfig.fromEnvironment() from main().
  final ApiConfig config;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<SessionController>()) {
      final session = SessionController(config: config);
      Get.put(session, permanent: true);
      Get.put(ClinicData(session), permanent: true);
    }
    if (!Get.isRegistered<ShellController>()) {
      Get.put(ShellController(), permanent: true);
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
