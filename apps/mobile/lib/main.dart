import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'app/clinicflow_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ClinicFlowApp());
}

/// Re-exported so tests and future entry points have one import surface.
typedef AppRoot = GetMaterialApp;
