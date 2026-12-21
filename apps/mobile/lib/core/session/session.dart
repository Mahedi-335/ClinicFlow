import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../api/clinicflow_api_client.dart';

/// Secure key/value storage boundary. Production uses
/// flutter_secure_storage (Android Keystore-backed); tests and demo
/// mode use memory. Tokens are never logged anywhere.
abstract interface class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureKeyValueStore implements KeyValueStore {
  SecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

abstract final class StorageKeys {
  static const accessToken = 'cf.access_token';
  static const refreshToken = 'cf.refresh_token';
  static const organizationSlug = 'cf.organization_slug';
  static const facilityId = 'cf.facility_id';
  static const reminderPreset = 'cf.reminder_preset';
  static const displayFacilityId = 'cf.display_facility_id';
  static const displayPractitionerId = 'cf.display_practitioner_id';
  static String draft(String name) => 'cf.draft.$name';
  static String cache(String name) => 'cf.cache.$name';
}

/// One role assignment from GET /auth/me.
class RoleAssignment {
  const RoleAssignment({
    required this.role,
    required this.facilityId,
    required this.permissions,
  });
  final String role;
  final String? facilityId;
  final Set<String> permissions;

  factory RoleAssignment.fromJson(Map<String, dynamic> json) => RoleAssignment(
        role: '${json['role'] ?? ''}',
        facilityId: json['facilityId']?.toString(),
        permissions: {
          for (final p in (json['permissions'] as List? ?? const [])) '$p',
        },
      );
}

/// Authenticated principal from GET /auth/me. Navigation and actions
/// are filtered from these real permissions, never a demo switcher.
class SessionUser {
  const SessionUser({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.organizationId,
    required this.membershipId,
    required this.roles,
  });

  final String userId;
  final String email;
  final String displayName;
  final String organizationId;
  final String membershipId;
  final List<RoleAssignment> roles;

  factory SessionUser.fromJson(Map<String, dynamic> json) => SessionUser(
        userId: '${json['userId'] ?? ''}',
        email: '${json['email'] ?? ''}',
        displayName: '${json['displayName'] ?? ''}',
        organizationId: '${json['organizationId'] ?? ''}',
        membershipId: '${json['membershipId'] ?? ''}',
        roles: [
          for (final r in (json['roles'] as List? ?? const []))
            RoleAssignment.fromJson(asMap(r)),
        ],
      );

  Set<String> get roleCodes => {for (final r in roles) r.role};

  /// Facility-scoped grants count only for their facility; org-wide
  /// grants (facilityId null) count everywhere. Mirrors backend.
  bool hasPermission(String permission, {String? facilityId}) {
    return roles.any(
      (r) =>
          r.permissions.contains(permission) &&
          (r.facilityId == null ||
              (facilityId != null && r.facilityId == facilityId)),
    );
  }

  bool hasAnyPermission(List<String> permissions, {String? facilityId}) =>
      permissions.any((p) => hasPermission(p, facilityId: facilityId));

  Set<String> get facilityIds => {
        for (final r in roles)
          if (r.facilityId != null) r.facilityId!,
      };

  /// An org-wide grant (facilityId null) covers every facility.
  bool get hasOrgWideGrant => roles.any((r) => r.facilityId == null);

  /// May this user work in [facilityId] at all? Org-wide grant: yes.
  /// Otherwise only facilities named by a scoped grant. This is the
  /// facility-switcher rule; per-action permissions stay in
  /// [hasPermission].
  bool canAccessFacility(String facilityId) =>
      hasOrgWideGrant || facilityIds.contains(facilityId);
}

class Facility {
  const Facility({required this.id, required this.name, this.timezone});
  final String id;
  final String name;
  final String? timezone;
  factory Facility.fromJson(Map<String, dynamic> json) => Facility(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? 'Facility'}',
        timezone: json['timezone']?.toString(),
      );
}

sealed class LoginResult {
  const LoginResult();
}

class LoginSuccess extends LoginResult {
  const LoginSuccess(this.user);
  final SessionUser user;
}

class LoginMfaRequired extends LoginResult {
  const LoginMfaRequired(this.challengeToken);
  final String challengeToken;
}

/// Owns tokens + session restore + auth flows. Implements
/// [TokenProvider] so the API client can refresh-rotate.
class SessionController implements TokenProvider {
  SessionController({
    required this.config,
    KeyValueStore? store,
    http.Client? httpClient,
  }) : store = store ??
            (config.demoMode ? MemoryKeyValueStore() : SecureKeyValueStore()) {
    client = ClinicFlowApiClient(
      config: config,
      tokens: this,
      client: httpClient,
      // Runtime Explore-demo session: hard-block the network.
      networkBlocked: () => isDemo,
    );
  }

  final ApiConfig config;
  final KeyValueStore store;
  late final ClinicFlowApiClient client;

  String? _accessToken;
  String? _refreshToken;
  String? organizationSlug;
  SessionUser? user;
  List<Facility> facilities = const [];
  String? facilityId;

  /// Runtime Explore-demo session entered from the login screen.
  /// Memory only: never written to storage, so an app restart
  /// returns to the login screen (or a real restored live session),
  /// never to a persisted demo session.
  bool _demoSession = false;

  /// Demo data only: either a DEMO_MODE build or the runtime
  /// Explore-demo session. Every screen branches on [isLive], so
  /// flipping this one flag puts the whole app on demo repositories.
  bool get isDemo => config.demoMode || _demoSession;
  bool get isLive => !isDemo;
  bool get isSignedIn => user != null;

  /// Tokens are never exposed while in demo, even in memory.
  @override
  String? get accessToken => isDemo ? null : _accessToken;
  @override
  String? get refreshToken => isDemo ? null : _refreshToken;

  /// Enter the runtime demo session from the login screen.
  ///
  /// Only valid signed out (the login screen is only reachable that
  /// way): a live signed-in session is refused untouched. Any stale
  /// stored tokens are discarded — never read, sent or shown — so a
  /// restart cannot resurrect a live session out of demo, and demo
  /// can never leak one. Returns false when refused.
  Future<bool> enterDemo() async {
    if (user != null) return false;
    _demoSession = true;
    user = null;
    facilities = const [];
    // Demo default branch (DemoPractitioners.facilities.first);
    // switching in More > Settings changes it in memory only.
    facilityId = 'demo-fac-main';
    organizationSlug = null;
    _accessToken = null;
    _refreshToken = null;
    await store.delete(StorageKeys.accessToken);
    await store.delete(StorageKeys.refreshToken);
    return true;
  }

  /// Leave demo and return to a clean signed-out live state. The
  /// next live login works normally; nothing demo is persisted.
  /// In a DEMO_MODE build the app stays demo (build behaviour is
  /// unchanged) and Explore demo on the login screen re-enters.
  void exitDemo() {
    _demoSession = false;
    user = null;
    facilities = const [];
    facilityId = null;
    _accessToken = null;
    _refreshToken = null;
  }

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    // Demo never persists tokens.
    if (isDemo) return;
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    await store.write(StorageKeys.accessToken, accessToken);
    await store.write(StorageKeys.refreshToken, refreshToken);
  }

  @override
  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    await store.delete(StorageKeys.accessToken);
    await store.delete(StorageKeys.refreshToken);
  }

  /// Restore a previous session on app start (live mode only).
  Future<bool> restore() async {
    if (!isLive) return false;
    _accessToken = await store.read(StorageKeys.accessToken);
    _refreshToken = await store.read(StorageKeys.refreshToken);
    organizationSlug = await store.read(StorageKeys.organizationSlug);
    facilityId = await store.read(StorageKeys.facilityId);
    if (_accessToken == null && _refreshToken == null) return false;
    try {
      await _loadMeAndFacilities();
      return true;
    } catch (_) {
      await clearTokens();
      user = null;
      return false;
    }
  }

  Future<LoginResult> login({
    required String organizationSlug,
    required String email,
    required String password,
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.login,
        auth: false,
        body: {
          'organizationSlug': organizationSlug.trim(),
          'email': email.trim(),
          'password': password,
        },
      ),
    );
    if (json['mfaRequired'] == true) {
      return LoginMfaRequired('${json['challengeToken'] ?? ''}');
    }
    await _acceptSession(json, organizationSlug);
    return LoginSuccess(user!);
  }

  Future<SessionUser> verifyMfa({
    required String challengeToken,
    required String code,
    required String organizationSlug,
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.mfaVerify,
        auth: false,
        body: {'challengeToken': challengeToken, 'code': code.trim()},
      ),
    );
    await _acceptSession(json, organizationSlug);
    return user!;
  }

  Future<SessionUser> registerOrganization({
    required String organizationName,
    required String organizationSlug,
    required String ownerName,
    required String email,
    required String password,
    String? facilityName,
    String? facilityType,
    String timezone = 'Asia/Dhaka',
    String currency = 'BDT',
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.registerOrganization,
        auth: false,
        body: {
          'organizationName': organizationName.trim(),
          'organizationSlug': organizationSlug.trim(),
          'ownerDisplayName': ownerName.trim(),
          'ownerEmail': email.trim(),
          'ownerPassword': password,
          'timezone': timezone,
          'defaultCurrency': currency,
          if (facilityName != null && facilityName.trim().isNotEmpty)
            'facility': {
              'name': facilityName.trim(),
              'code': 'MAIN',
              'type': facilityType ?? 'multi_doctor_clinic',
            },
        },
      ),
    );
    await _acceptSession(json, organizationSlug);
    return user!;
  }

  Future<Facility> runFacilityWizard({
    required String name,
    required String facilityType,
    List<String> departments = const [],
    List<String> rooms = const [],
    String timezone = 'Asia/Dhaka',
  }) async {
    final json = asMap(
      await client.postJson(
        ApiPaths.facilityWizard,
        body: {
          'facility': {
            'name': name,
            'code': 'MAIN',
            'type': facilityType,
            'timezone': timezone,
          },
          'departments': [
            for (final (i, d) in departments.indexed)
              {
                'name': d,
                'code': 'D${i + 1}',
                'rooms': [
                  if (i == 0)
                    for (final (j, r) in rooms.indexed)
                      {'name': r, 'code': 'R${j + 1}'},
                ],
              },
          ],
        },
      ),
    );
    await _loadFacilities();
    final facility = Facility.fromJson(
      asMap(json['facility'] ?? json),
    );
    if (facility.id.isNotEmpty) await selectFacility(facility.id);
    return facility;
  }

  Future<void> _acceptSession(
    Map<String, dynamic> json,
    String slug,
  ) async {
    final access = json['accessToken']?.toString();
    final refresh = json['refreshToken']?.toString();
    if (access == null || refresh == null) {
      throw const ApiException(
        statusCode: 0,
        message: 'Server did not return a session. Please try again.',
      );
    }
    organizationSlug = slug.trim();
    await store.write(StorageKeys.organizationSlug, organizationSlug!);
    await saveTokens(accessToken: access, refreshToken: refresh);
    await _loadMeAndFacilities();
  }

  Future<void> _loadMeAndFacilities() async {
    user = SessionUser.fromJson(asMap(await client.getJson(ApiPaths.me)));
    await _loadFacilities();
  }

  /// Facilities this user may switch to. `GET /facilities` returns
  /// every facility in the organization, so scoped grants are
  /// filtered here: org-wide grant = all, otherwise only the
  /// facilities named by the user's grants.
  List<Facility> get allowedFacilities {
    final current = user;
    if (current == null) return const [];
    return facilities.where((f) => current.canAccessFacility(f.id)).toList();
  }

  Future<void> _loadFacilities() async {
    try {
      facilities = [
        for (final f in asMapList(await client.getJson(ApiPaths.facilities)))
          Facility.fromJson(f),
      ];
    } catch (_) {
      facilities = const [];
    }
    // Keep the stored/current choice only while it is still one the
    // user's grants allow (grants can be revoked, or another user
    // signed in on this device); otherwise fall back to the first
    // allowed facility.
    final allowed = allowedFacilities;
    if (facilityId == null || !allowed.any((f) => f.id == facilityId)) {
      facilityId = allowed.isEmpty ? null : allowed.first.id;
    }
  }

  /// Switch the active facility. Live: refused (returns false,
  /// nothing persisted) when the user's grants do not cover [id];
  /// accepted choices persist in secure storage so a restart
  /// restores them. Demo: memory only, never written over live
  /// prefs, and demo facility ids are accepted as-is.
  Future<bool> selectFacility(String id) async {
    if (isDemo) {
      facilityId = id;
      return true;
    }
    if (user != null && !allowedFacilities.any((f) => f.id == id)) {
      return false;
    }
    facilityId = id;
    await store.write(StorageKeys.facilityId, id);
    return true;
  }

  Future<void> logout() async {
    if (isDemo) {
      // Exiting demo is local only: no server call, no token use.
      exitDemo();
      return;
    }
    try {
      if (isLive && _refreshToken != null) {
        await client.postJson(
          ApiPaths.logout,
          auth: false,
          body: {'refreshToken': _refreshToken},
        );
      }
    } catch (_) {
      // Local sign-out must succeed even when offline.
    }
    user = null;
    facilities = const [];
    await clearTokens();
  }

  bool can(String permission) =>
      user?.hasPermission(permission, facilityId: facilityId) ?? false;
  bool canAny(List<String> permissions) =>
      user?.hasAnyPermission(permissions, facilityId: facilityId) ?? false;
}

/// Form drafts that survive app restart (note, prescription,
/// registration). Stored in secure storage on device.
class DraftStore {
  DraftStore(this.store);
  final KeyValueStore store;

  Future<void> save(String name, Map<String, dynamic> draft) =>
      store.write(StorageKeys.draft(name), jsonEncode(draft));

  Future<Map<String, dynamic>?> load(String name) async {
    final raw = await store.read(StorageKeys.draft(name));
    if (raw == null) return null;
    try {
      return asMap(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> clear(String name) => store.delete(StorageKeys.draft(name));
}

/// Last-known lists for offline display (dashboard/queue/patients).
class CacheStore {
  CacheStore(this.store);
  final KeyValueStore store;

  Future<void> saveJson(String name, Object value) =>
      store.write(StorageKeys.cache(name), jsonEncode(value));

  Future<dynamic> loadJson(String name) async {
    final raw = await store.read(StorageKeys.cache(name));
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }
}
