import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'app/clinicflow_app.dart';
import 'core/api/clinicflow_api_client.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Live by default: API_BASE_URL dart-define, default emulator host
  // http://10.0.2.2:3000. DEMO_MODE=true (or empty API_BASE_URL)
  // selects the clearly labelled demo fallback.
  runApp(ClinicFlowApp(config: ApiConfig.fromEnvironment()));
}

typedef AppRoot = GetMaterialApp;
