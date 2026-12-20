import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../features/shell/role_shell.dart';
import '../features/shell/shell_controller.dart';
import 'theme.dart';

class ClinicFlowApp extends StatelessWidget {
  const ClinicFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    Get.put(ShellController());
    return GetMaterialApp(
      title: 'ClinicFlow',
      debugShowCheckedModeBanner: false,
      theme: clinicFlowTheme(),
      home: const RoleShell(),
    );
  }
}
