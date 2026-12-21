import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Phase 9 API configuration.
///
/// Live mode is the real run path: `main()` builds this from
/// `--dart-define=API_BASE_URL=...` (default emulator host
/// `http://10.0.2.2:3000`). Demo mode is an explicit, labelled
/// fallback: `--dart-define=DEMO_MODE=true`, an empty
/// `API_BASE_URL`, or the runtime Explore-demo session entered from
/// the login screen in any build (see SessionController.enterDemo).
/// Widget tests construct the app in demo mode.
class ApiConfig {
  const ApiConfig({required this.baseUrl, required this.demoMode});

  factory ApiConfig.fromEnvironment() {
    const base = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:3000',
    );
    const demo = bool.fromEnvironment('DEMO_MODE');
    return ApiConfig(baseUrl: base, demoMode: demo || base.trim().isEmpty);
  }

  const ApiConfig.demo()
      : baseUrl = '',
        demoMode = true;

  /// Origin only, e.g. http://10.0.2.2:3000 (physical phone: PC LAN IP).
  final String baseUrl;
  final bool demoMode;

  String get apiBase {
    final trimmed = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return trimmed.endsWith('/api/v1') ? trimmed : '$trimmed/api/v1';
  }

  Uri uri(String path, [Map<String, String>? query]) {
    final clean = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$apiBase$clean').replace(queryParameters: query);
  }

  /// ws(s)://host/api/v1/queue/stream?token=...
  Uri queueStreamUri(String accessToken) {
    final httpUri = uri('/queue/stream', {'token': accessToken});
    return httpUri.replace(
      scheme: httpUri.scheme == 'https' ? 'wss' : 'ws',
    );
  }
}

abstract final class ApiPaths {
  static const health = '/health';
  static const login = '/auth/login';
  static const mfaVerify = '/auth/mfa/verify';
  static const refresh = '/auth/refresh';
  static const logout = '/auth/logout';
  static const registerOrganization = '/auth/register-organization';
  static const me = '/auth/me';
  static const facilities = '/facilities';
  static const facilityWizard = '/facilities/wizard';
  static const patients = '/patients';
  static const practitioners = '/practitioners';
  static const appointments = '/appointments';
  static const appointmentSlots = '/appointments/slots';
  static const walkIn = '/appointments/walk-in';
  static const queues = '/queues';
  static const queueDisplay = '/queues/display';
  static const encounters = '/encounters';
  static const prescriptions = '/prescriptions';
  static const diagnosticCatalog = '/diagnostics/catalog';
  static const diagnosticOrders = '/diagnostics/orders';
  static const billingServices = '/billing/services';
  static const invoices = '/billing/invoices';
  static const dashboard = '/dashboard';
  static const audit = '/audit';
  static const dataExports = '/data-exports';
  static const reportExports = '/reports/exports';
  static const notifications = '/notifications';
  static const users = '/users';
  static const departments = '/departments';
  static const rooms = '/rooms';
}

/// Friendly, code-preserving API error. [code] keeps backend codes such
/// as `duplicate_patient_warning`, allergy and conflict codes so the
/// UI can show the right dialog instead of a generic failure.
class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.message,
    this.code,
    this.body = const {},
    this.isNetwork = false,
  });

  final int statusCode;
  final String message;
  final String? code;
  final Map<String, dynamic> body;
  final bool isNetwork;

  bool get isDuplicatePatient => code == 'duplicate_patient_warning';
  bool get isAllergyWarning =>
      (code ?? '').contains('allergy') ||
      body['allergyWarnings'] != null ||
      body['warnings'] != null;
  bool get isConflict => statusCode == 409;

  List<Map<String, dynamic>> get candidates {
    final raw = body['candidates'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  static String friendlyMessage(int status, String? serverMessage) {
    if (serverMessage != null && serverMessage.trim().isNotEmpty) {
      return serverMessage;
    }
    return switch (status) {
      400 => 'Please check the form and try again.',
      401 => 'Your session has expired. Please sign in again.',
      403 => 'You do not have permission for this action.',
      404 => 'This record was not found.',
      409 => 'This conflicts with an existing record.',
      >= 500 => 'Clinic server problem. Please try again shortly.',
      _ => 'Request failed (HTTP $status).',
    };
  }

  factory ApiException.fromResponse(int status, String rawBody) {
    Map<String, dynamic> body = const {};
    String? message;
    String? code;
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is Map) {
        body = Map<String, dynamic>.from(decoded);
        message = (body['message'] ?? body['error'])?.toString();
        code = body['code']?.toString();
        // Nest-style nested message lists.
        if (body['message'] is List) {
          message = (body['message'] as List).join('\n');
        }
      }
    } catch (_) {
      // Non-JSON body: friendly fallback below.
    }
    return ApiException(
      statusCode: status,
      message: friendlyMessage(status, message),
      code: code,
      body: body,
    );
  }

  @override
  String toString() => message;
}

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
        status: '${json['status'] ?? ''}',
        service: '${json['service'] ?? ''}',
        version: '${json['version'] ?? ''}',
      );
}

/// Token source the client reads/writes. Implemented by the session
/// controller with secure storage; tests use an in-memory fake.
abstract interface class TokenProvider {
  String? get accessToken;
  String? get refreshToken;
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  });
  Future<void> clearTokens();
}

typedef Sleeper = Future<void> Function(Duration);

/// JSON API client: bearer auth, single-flight refresh-on-401 with
/// rotation, timeout, and bounded retry with backoff ONLY for
/// idempotent requests (GETs and calls carrying an idempotency key).
/// Unsafe non-idempotent calls are never auto-retried.
class ClinicFlowApiClient {
  ClinicFlowApiClient({
    required this.config,
    http.Client? client,
    this.tokens,
    this.timeout = const Duration(seconds: 15),
    this.maxRetries = 2,
    Sleeper? sleeper,
    bool Function()? networkBlocked,
  })  : _client = client ?? http.Client(),
        _sleep = sleeper ?? ((d) => Future<void>.delayed(d)),
        _networkBlocked = networkBlocked;

  final ApiConfig config;
  final TokenProvider? tokens;

  /// Runtime demo session (Explore demo in a live build): when this
  /// returns true every request is refused before any socket is
  /// touched, so demo screens can never reach the live API or send
  /// a live token even if a code path forgets its demo branch.
  final bool Function()? _networkBlocked;

  bool get networkBlocked =>
      config.demoMode || (_networkBlocked?.call() ?? false);
  final Duration timeout;
  final int maxRetries;
  final http.Client _client;
  final Sleeper _sleep;
  Future<bool>? _refreshInFlight;

  Future<HealthStatus> health() async =>
      HealthStatus.fromJson(await getJson(ApiPaths.health, auth: false));

  Future<dynamic> getJson(
    String path, {
    Map<String, String>? query,
    bool auth = true,
  }) =>
      _request('GET', path, query: query, auth: auth);

  Future<dynamic> postJson(
    String path, {
    Object? body,
    bool auth = true,
    String? idempotencyKey,
  }) =>
      _request(
        'POST',
        path,
        body: body,
        auth: auth,
        idempotencyKey: idempotencyKey,
      );

  Future<dynamic> patchJson(String path, {Object? body}) =>
      _request('PATCH', path, body: body);

  Future<dynamic> putJson(String path, {Object? body}) =>
      _request('PUT', path, body: body);

  Future<dynamic> deleteJson(String path) => _request('DELETE', path);

  bool _retryable(String method, String? idempotencyKey) =>
      method == 'GET' || idempotencyKey != null;

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
    String? idempotencyKey,
    bool isRetryAfterRefresh = false,
  }) async {
    if (networkBlocked) {
      throw const ApiException(
        statusCode: 0,
        code: 'demo_mode',
        message: 'Demo mode: no live server calls are made.',
      );
    }
    var attempt = 0;
    while (true) {
      attempt++;
      http.Response response;
      try {
        response = await _send(
          method,
          path,
          query: query,
          body: body,
          auth: auth,
          key: idempotencyKey,
        );
      } catch (error) {
        if (_retryable(method, idempotencyKey) && attempt <= maxRetries) {
          await _sleep(Duration(milliseconds: 300 * attempt * attempt));
          continue;
        }
        throw ApiException(
          statusCode: 0,
          isNetwork: true,
          message:
              'Cannot reach the clinic server. Check Wi-Fi and that the API is running.',
        );
      }
      if (response.statusCode == 401 &&
          auth &&
          !isRetryAfterRefresh &&
          tokens?.refreshToken != null) {
        final refreshed = await _refreshOnce();
        if (refreshed) {
          return _request(
            method,
            path,
            query: query,
            body: body,
            auth: auth,
            idempotencyKey: idempotencyKey,
            isRetryAfterRefresh: true,
          );
        }
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (response.body.trim().isEmpty) return <String, dynamic>{};
        return jsonDecode(response.body);
      }
      if (response.statusCode >= 500 &&
          _retryable(method, idempotencyKey) &&
          attempt <= maxRetries) {
        await _sleep(Duration(milliseconds: 300 * attempt * attempt));
        continue;
      }
      throw ApiException.fromResponse(response.statusCode, response.body);
    }
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    required bool auth,
    String? key,
  }) {
    final headers = <String, String>{
      'content-type': 'application/json',
      'accept': 'application/json',
      if (auth && tokens?.accessToken != null)
        'authorization': 'Bearer ${tokens!.accessToken}',
      if (key != null) 'idempotency-key': key,
    };
    final uri = config.uri(path, query);
    final encoded = body == null ? null : jsonEncode(body);
    final future = switch (method) {
      'GET' => _client.get(uri, headers: headers),
      'POST' => _client.post(uri, headers: headers, body: encoded),
      'PATCH' => _client.patch(uri, headers: headers, body: encoded),
      'PUT' => _client.put(uri, headers: headers, body: encoded),
      'DELETE' => _client.delete(uri, headers: headers),
      _ => throw ArgumentError(method),
    };
    return future.timeout(timeout);
  }

  /// Single-flight: concurrent 401s share one refresh rotation.
  Future<bool> _refreshOnce() {
    return _refreshInFlight ??= _doRefresh().whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<bool> _doRefresh() async {
    final refreshToken = tokens?.refreshToken;
    if (refreshToken == null) return false;
    try {
      final response = await _client
          .post(
            config.uri(ApiPaths.refresh),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'refreshToken': refreshToken}),
          )
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await tokens?.clearTokens();
        return false;
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final access = json['accessToken']?.toString();
      final refresh = json['refreshToken']?.toString();
      if (access == null || refresh == null) return false;
      await tokens?.saveTokens(accessToken: access, refreshToken: refresh);
      return true;
    } catch (_) {
      return false;
    }
  }
}

Map<String, dynamic> asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> asMapList(dynamic value) {
  if (value is List) {
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  final map = asMap(value);
  for (final key in ['items', 'data', 'results']) {
    if (map[key] is List) return asMapList(map[key]);
  }
  return const [];
}
