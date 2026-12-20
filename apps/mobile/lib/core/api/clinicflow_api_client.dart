import 'dart:convert';

import 'package:http/http.dart' as http;

/// Typed client surface matching docs/openapi.json (132 paths exported
/// from the NestJS API). Phase 8 keeps demo repositories in the UI;
/// Phase 9 implements these calls with secure token storage, refresh
/// rotation and the queue WebSocket, then swaps repositories only.
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.service,
    required this.version,
  });

  final String status;
  final String service;
  final String version;

  factory HealthStatus.fromJson(Map<String, dynamic> json) => HealthStatus(
    status: json['status'] as String,
    service: json['service'] as String,
    version: json['version'] as String,
  );
}

/// Endpoint groups the app will consume, named after backend modules so
/// Phase 9 wiring is mechanical. Paths are relative to /api/v1.
abstract final class ApiPaths {
  static const health = '/health';
  static const login = '/auth/login';
  static const mfaVerify = '/auth/mfa/verify';
  static const refresh = '/auth/refresh';
  static const registerOrganization = '/auth/register-organization';
  static const me = '/auth/me';
  static const patients = '/patients';
  static const practitioners = '/practitioners';
  static const appointments = '/appointments';
  static const appointmentSlots = '/appointments/slots';
  static const walkIn = '/appointments/walk-in';
  static const queues = '/queues';
  static const queueDisplay = '/queues/display';
  static const queueStream = '/queue/stream';
  static const encounters = '/encounters';
  static const prescriptions = '/prescriptions';
  static const diagnosticOrders = '/diagnostic-orders';
  static const invoices = '/invoices';
  static const reportsDashboard = '/reports/dashboard';
  static const notifications = '/notifications';
  static const auditLogs = '/audit-logs';
}

class ClinicFlowApiClient {
  ClinicFlowApiClient({
    http.Client? client,
    this.baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:3000/api/v1',
    ),
    this.accessToken,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  /// Set by Phase 9 auth flow from secure storage; never hard-code.
  final String? accessToken;

  Map<String, String> get _headers => {
    'content-type': 'application/json',
    if (accessToken != null) 'authorization': 'Bearer $accessToken',
  };

  Future<HealthStatus> health() async {
    final response = await _client.get(
      Uri.parse('$baseUrl${ApiPaths.health}'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw StateError('Health check failed: HTTP ${response.statusCode}');
    }
    return HealthStatus.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// Generic JSON GET used by Phase 9 repositories.
  Future<Map<String, dynamic>> getJson(String path) async {
    final response = await _client.get(
      Uri.parse('$baseUrl$path'),
      headers: _headers,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('GET $path failed: HTTP ${response.statusCode}');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }
}
