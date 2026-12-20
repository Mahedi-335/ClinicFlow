import 'dart:convert';

import 'package:http/http.dart' as http;

/// Typed stub matching docs/openapi.json (exported from the NestJS API).
/// When OpenAPI codegen is wired into CI this file is replaced by the
/// generated client; method shapes must keep matching the contract.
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

class ClinicFlowApiClient {
  ClinicFlowApiClient({
    http.Client? client,
    this.baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:3000/api/v1',
    ),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  Future<HealthStatus> health() async {
    final response = await _client.get(Uri.parse('$baseUrl/health'));
    if (response.statusCode != 200) {
      throw StateError('Health check failed: HTTP ${response.statusCode}');
    }
    return HealthStatus.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }
}
