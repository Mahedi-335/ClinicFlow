import '../api/clinicflow_api_client.dart';
import '../models/catalog_models.dart';
import '../session/session.dart' show RoleAssignment;
import 'api_repositories.dart';

/// Service + diagnostic catalog API (billing.controller
/// `POST/GET/PATCH /billing/services`, diagnostics.controller
/// `POST/GET/PATCH /diagnostics/catalog`). Management lives in
/// More > Services & tests only; billing/diagnostics screens read
/// prices, they never edit catalogs (one thing, one place).
///
/// Permission shapes, mirrored by the UI:
/// - Services read: `billing.create` | `payments.record` |
///   `reports.read`, checked against the listed facility (an
///   org-wide grant always counts; a facility-scoped grant counts
///   only for its facility). Listing a facility also returns
///   org-wide items.
/// - Services write: `billing.create` for the item's facility;
///   org-wide items (facilityId null) need an org-wide grant.
///   Updates carry the optimistic-lock `version`.
/// - Tests read: `diagnostics.order` | `diagnostics.result.enter` |
///   `diagnostics.result.authorize` | `encounters.read` |
///   `billing.create` | `facility.manage`, org-level with implied
///   scope (a grant scoped to exactly one facility counts).
/// - Tests write: `diagnostics.order` | `facility.manage`, same
///   implied scope. No version on diagnostic items.
/// The older untyped `billingServices()` / `diagnosticCatalog()` on
/// [ApiRepositories] stay for invoice/order pickers.
extension CatalogRepositories on ApiRepositories {
  Future<List<ServiceCatalogItem>> serviceCatalogList({
    String? facilityId,
    String? query,
    String? status,
    String? category,
  }) async =>
      [
        for (final item in asMapList(
          await client.getJson(
            ApiPaths.billingServices,
            query: {
              if (facilityId != null) 'facilityId': facilityId,
              if (query != null && query.trim().isNotEmpty)
                'query': query.trim(),
              if (status != null) 'status': status,
              if (category != null) 'category': category,
            },
          ),
        ))
          serviceCatalogItemFromJson(item),
      ];

  Future<ServiceCatalogItem> createServiceCatalogItem({
    String? facilityId,
    required String code,
    required String name,
    required String category,
    required int priceMinor,
    String currency = 'BDT',
    int taxRateBps = 0,
    String? diagnosticCatalogItemId,
    String status = 'active',
  }) async =>
      serviceCatalogItemFromJson(
        asMap(
          await client.postJson(
            ApiPaths.billingServices,
            body: {
              'facilityId': facilityId,
              'code': code.trim().toUpperCase(),
              'name': name.trim(),
              'category': category,
              'priceMinor': priceMinor,
              'currency': currency,
              'taxRateBps': taxRateBps,
              'diagnosticCatalogItemId': diagnosticCatalogItemId,
              'status': status,
            },
          ),
        ),
      );

  /// Full-field patch with the item's current [ServiceCatalogItem.version];
  /// a stale version is a 409 `version_conflict` from the backend.
  /// Code and facility cannot change (not in the update schema).
  Future<ServiceCatalogItem> updateServiceCatalogItem(
    ServiceCatalogItem item, {
    required String name,
    required String category,
    required int priceMinor,
    int taxRateBps = 0,
    String? diagnosticCatalogItemId,
    required String status,
  }) async =>
      serviceCatalogItemFromJson(
        asMap(
          await client.patchJson(
            '${ApiPaths.billingServices}/${item.id}',
            body: {
              'version': item.version,
              'name': name.trim(),
              'category': category,
              'priceMinor': priceMinor,
              'currency': item.currency,
              'taxRateBps': taxRateBps,
              'diagnosticCatalogItemId': diagnosticCatalogItemId,
              'status': status,
            },
          ),
        ),
      );

  Future<List<DiagnosticCatalogItem>> diagnosticCatalogList({
    String? query,
    String? status,
  }) async =>
      [
        for (final item in asMapList(
          await client.getJson(
            ApiPaths.diagnosticCatalog,
            query: {
              if (query != null && query.trim().isNotEmpty)
                'query': query.trim(),
              if (status != null) 'status': status,
            },
          ),
        ))
          diagnosticCatalogItemFromJson(item),
      ];

  Future<DiagnosticCatalogItem> createDiagnosticCatalogItem({
    required String code,
    required String name,
    String? category,
    String? specimenType,
    required int priceMinor,
    String currency = 'BDT',
    String? referenceRange,
    int? turnaroundHours,
  }) async =>
      diagnosticCatalogItemFromJson(
        _catalogItemBody(
          await client.postJson(
            ApiPaths.diagnosticCatalog,
            body: {
              'code': code.trim().toUpperCase(),
              'name': name.trim(),
              'category': _blankToNull(category),
              'specimenType': _blankToNull(specimenType),
              'priceMinor': priceMinor,
              'currency': currency,
              'referenceRange': _blankToNull(referenceRange),
              'turnaroundHours': turnaroundHours,
            },
          ),
        ),
      );

  /// Explicit nulls clear optional fields (the backend patches only
  /// keys that are present). Code cannot change.
  Future<DiagnosticCatalogItem> updateDiagnosticCatalogItem(
    DiagnosticCatalogItem item, {
    required String name,
    String? category,
    String? specimenType,
    required int priceMinor,
    String? referenceRange,
    int? turnaroundHours,
    required String status,
  }) async =>
      diagnosticCatalogItemFromJson(
        _catalogItemBody(
          await client.patchJson(
            '${ApiPaths.diagnosticCatalog}/${item.id}',
            body: {
              'name': name.trim(),
              'category': _blankToNull(category),
              'specimenType': _blankToNull(specimenType),
              'priceMinor': priceMinor,
              'currency': item.currency,
              'referenceRange': _blankToNull(referenceRange),
              'turnaroundHours': turnaroundHours,
              'status': status,
            },
          ),
        ),
      );
}

String? _blankToNull(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

/// Diagnostic create/update wrap the item: `{catalogItem: {...}}`.
Map<String, dynamic> _catalogItemBody(dynamic json) {
  final map = asMap(json);
  return asMap(map['catalogItem'] ?? map);
}

int _int(dynamic value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

String? _text(dynamic value) {
  final text = value?.toString().trim();
  return (text == null || text.isEmpty) ? null : text;
}

ServiceCatalogItem serviceCatalogItemFromJson(Map<String, dynamic> json) =>
    ServiceCatalogItem(
      id: '${json['id'] ?? ''}',
      facilityId: _text(json['facilityId']),
      code: '${json['code'] ?? ''}',
      name: '${json['name'] ?? 'Service'}',
      category: serviceCategories.contains(json['category'])
          ? '${json['category']}'
          : 'other',
      priceMinor: _int(json['priceMinor']),
      currency: _text(json['currency']) ?? 'BDT',
      taxRateBps: _int(json['taxRateBps']),
      diagnosticCatalogItemId: _text(json['diagnosticCatalogItemId']),
      status: json['status'] == 'inactive' ? 'inactive' : 'active',
      version: _int(json['version'], 1),
    );

DiagnosticCatalogItem diagnosticCatalogItemFromJson(
  Map<String, dynamic> json,
) =>
    DiagnosticCatalogItem(
      id: '${json['id'] ?? ''}',
      code: '${json['code'] ?? ''}',
      name: '${json['name'] ?? 'Diagnostic test'}',
      category: _text(json['category']),
      specimenType: _text(json['specimenType']),
      priceMinor: _int(json['priceMinor']),
      currency: _text(json['currency']) ?? 'BDT',
      referenceRange: _text(json['referenceRange']),
      turnaroundHours: json['turnaroundHours'] == null
          ? null
          : _int(json['turnaroundHours']),
      status: json['status'] == 'inactive' ? 'inactive' : 'active',
    );

/* Permission mirrors -------------------------------------------------- */

/// Backend `principalHasPermission`: org-wide grants count
/// everywhere; a facility-scoped grant counts only for its facility
/// (so checking with facilityId null means org-wide only).
bool _hasPermission(
  List<RoleAssignment> roles,
  String permission, {
  String? facilityId,
}) =>
    roles.any(
      (r) =>
          r.permissions.contains(permission) &&
          (r.facilityId == null ||
              (facilityId != null && r.facilityId == facilityId)),
    );

/// Backend `principalHasPermissionInScope` for org-level records:
/// an org-wide grant counts, and so does a scoped grant when every
/// grant carrying the permission is scoped to exactly one facility.
bool _hasPermissionInScope(List<RoleAssignment> roles, String permission) {
  final grants = [
    for (final r in roles)
      if (r.permissions.contains(permission)) r,
  ];
  if (grants.isEmpty) return false;
  if (grants.any((r) => r.facilityId == null)) return true;
  return {for (final r in grants) r.facilityId}.length == 1;
}

const serviceCatalogReadPermissions = [
  'billing.create',
  'payments.record',
  'reports.read',
];

const diagnosticCatalogReadPermissions = [
  'diagnostics.order',
  'diagnostics.result.enter',
  'diagnostics.result.authorize',
  'encounters.read',
  'billing.create',
  'facility.manage',
];

/// Can list services for [facilityId] (null = org-wide list, which
/// needs an org-wide read grant).
bool canReadServiceCatalog(List<RoleAssignment> roles, {String? facilityId}) =>
    serviceCatalogReadPermissions.any(
      (p) => _hasPermission(roles, p, facilityId: facilityId),
    );

/// Can create a service for [facilityId] (null = all facilities,
/// org-wide `billing.create` only) or edit an item scoped there.
bool canWriteServiceCatalog(List<RoleAssignment> roles, {String? facilityId}) =>
    _hasPermission(roles, 'billing.create', facilityId: facilityId);

bool canReadDiagnosticCatalog(List<RoleAssignment> roles) =>
    diagnosticCatalogReadPermissions.any(
      (p) => _hasPermissionInScope(roles, p),
    );

bool canWriteDiagnosticCatalog(List<RoleAssignment> roles) =>
    _hasPermissionInScope(roles, 'diagnostics.order') ||
    _hasPermissionInScope(roles, 'facility.manage');

/// More-entry gate: the role holds any catalog read permission
/// (any scope — the screen resolves which facility/tab it can
/// actually read and shows clean notes for the rest).
bool canOpenCatalogs(List<RoleAssignment> roles) => roles.any(
      (r) => r.permissions.any(
        (p) =>
            serviceCatalogReadPermissions.contains(p) ||
            diagnosticCatalogReadPermissions.contains(p),
      ),
    );

/* Demo catalogs ------------------------------------------------------- */

/// Demo services & tests: clearly labelled demo data, local
/// mutations only, nothing leaves the device. Mirrors the live
/// rules (code unique per organization, code/facility immutable,
/// service version bumps on every edit, inactive instead of
/// delete) so the same screen renders both paths. Facility ids
/// match the departments demo seed.
class DemoCatalogs {
  DemoCatalogs._();
  static final instance = DemoCatalogs._();

  List<ServiceCatalogItem> _services = _seedServices();
  List<DiagnosticCatalogItem> _tests = _seedTests();
  var _nextId = 100;

  static List<ServiceCatalogItem> _seedServices() => const [
        ServiceCatalogItem(
          id: 'demo-svc-consult',
          code: 'CONS-GEN',
          name: 'General consultation',
          category: 'consultation',
          priceMinor: 80000,
        ),
        ServiceCatalogItem(
          id: 'demo-svc-followup',
          code: 'CONS-FUP',
          name: 'Follow-up consultation',
          category: 'consultation',
          priceMinor: 50000,
        ),
        ServiceCatalogItem(
          id: 'demo-svc-dressing',
          facilityId: 'demo-fac-main',
          code: 'DRESS',
          name: 'Dressing',
          category: 'procedure',
          priceMinor: 30000,
        ),
        ServiceCatalogItem(
          id: 'demo-svc-ecg',
          code: 'ECG-SVC',
          name: 'ECG',
          category: 'diagnostic',
          priceMinor: 40000,
          diagnosticCatalogItemId: 'demo-test-ecg',
        ),
        ServiceCatalogItem(
          id: 'demo-svc-nebulizer',
          code: 'NEB',
          name: 'Nebulizer',
          category: 'procedure',
          priceMinor: 25000,
          status: 'inactive',
        ),
      ];

  static List<DiagnosticCatalogItem> _seedTests() => const [
        DiagnosticCatalogItem(
          id: 'demo-test-cbc',
          code: 'CBC',
          name: 'Complete blood count',
          category: 'Haematology',
          specimenType: 'Blood',
          priceMinor: 60000,
          referenceRange: 'Hb 12–16 g/dL',
          turnaroundHours: 6,
        ),
        DiagnosticCatalogItem(
          id: 'demo-test-fbs',
          code: 'FBS',
          name: 'Fasting blood sugar',
          category: 'Biochemistry',
          specimenType: 'Blood',
          priceMinor: 25000,
          referenceRange: '70–100 mg/dL',
          turnaroundHours: 4,
        ),
        DiagnosticCatalogItem(
          id: 'demo-test-ecg',
          code: 'ECG',
          name: 'Electrocardiogram',
          category: 'Cardiology',
          priceMinor: 40000,
          turnaroundHours: 1,
        ),
        DiagnosticCatalogItem(
          id: 'demo-test-usg',
          code: 'USG-ABD',
          name: 'Ultrasonogram of whole abdomen',
          category: 'Imaging',
          priceMinor: 180000,
          turnaroundHours: 24,
        ),
        DiagnosticCatalogItem(
          id: 'demo-test-widal',
          code: 'WIDAL',
          name: 'Widal test',
          category: 'Serology',
          specimenType: 'Blood',
          priceMinor: 50000,
          turnaroundHours: 24,
          status: 'inactive',
        ),
      ];

  /// Test/screenshot isolation: back to the seeded catalogs.
  void reset() {
    _services = _seedServices();
    _tests = _seedTests();
    _nextId = 100;
  }

  /// Org-wide items plus the selected facility's, like the live list.
  List<ServiceCatalogItem> services({String? facilityId}) => [
        for (final item in _services)
          if (facilityId == null ||
              item.facilityId == null ||
              item.facilityId == facilityId)
            item,
      ];

  List<DiagnosticCatalogItem> tests() => [..._tests];

  void _checkServiceCode(String code) {
    if (_services
        .any((i) => i.code.toLowerCase() == code.trim().toLowerCase())) {
      throw StateError('catalog_code_already_used');
    }
  }

  void _checkTestCode(String code) {
    if (_tests.any((i) => i.code.toLowerCase() == code.trim().toLowerCase())) {
      throw StateError('catalog_code_already_used');
    }
  }

  ServiceCatalogItem createService({
    String? facilityId,
    required String code,
    required String name,
    required String category,
    required int priceMinor,
    int taxRateBps = 0,
    String? diagnosticCatalogItemId,
    String status = 'active',
  }) {
    _checkServiceCode(code);
    final item = ServiceCatalogItem(
      id: 'demo-svc-${_nextId++}',
      facilityId: facilityId,
      code: code.trim().toUpperCase(),
      name: name.trim(),
      category: category,
      priceMinor: priceMinor,
      taxRateBps: taxRateBps,
      diagnosticCatalogItemId: diagnosticCatalogItemId,
      status: status,
    );
    _services = [..._services, item];
    return item;
  }

  ServiceCatalogItem updateService(
    ServiceCatalogItem item, {
    required String name,
    required String category,
    required int priceMinor,
    int taxRateBps = 0,
    String? diagnosticCatalogItemId,
    required String status,
  }) {
    final index = _services.indexWhere((i) => i.id == item.id);
    if (index < 0) throw StateError('service not found');
    if (_services[index].version != item.version) {
      throw StateError('catalog_version_conflict');
    }
    _services = [..._services]..[index] = _services[index].copyWith(
        name: name.trim(),
        category: category,
        priceMinor: priceMinor,
        taxRateBps: taxRateBps,
        diagnosticCatalogItemId: diagnosticCatalogItemId,
        clearDiagnosticLink: diagnosticCatalogItemId == null,
        status: status,
        version: item.version + 1,
      );
    return _services[index];
  }

  DiagnosticCatalogItem createTest({
    required String code,
    required String name,
    String? category,
    String? specimenType,
    required int priceMinor,
    String? referenceRange,
    int? turnaroundHours,
  }) {
    _checkTestCode(code);
    final item = DiagnosticCatalogItem(
      id: 'demo-test-${_nextId++}',
      code: code.trim().toUpperCase(),
      name: name.trim(),
      category: _blankToNull(category),
      specimenType: _blankToNull(specimenType),
      priceMinor: priceMinor,
      referenceRange: _blankToNull(referenceRange),
      turnaroundHours: turnaroundHours,
    );
    _tests = [..._tests, item];
    return item;
  }

  DiagnosticCatalogItem updateTest(
    DiagnosticCatalogItem item, {
    required String name,
    String? category,
    String? specimenType,
    required int priceMinor,
    String? referenceRange,
    int? turnaroundHours,
    required String status,
  }) {
    final index = _tests.indexWhere((i) => i.id == item.id);
    if (index < 0) throw StateError('test not found');
    _tests = [..._tests]..[index] = _tests[index].copyWith(
        name: name.trim(),
        category: _blankToNull(category),
        clearCategory: _blankToNull(category) == null,
        specimenType: _blankToNull(specimenType),
        clearSpecimenType: _blankToNull(specimenType) == null,
        priceMinor: priceMinor,
        referenceRange: _blankToNull(referenceRange),
        clearReferenceRange: _blankToNull(referenceRange) == null,
        turnaroundHours: turnaroundHours,
        clearTurnaround: turnaroundHours == null,
        status: status,
      );
    return _tests[index];
  }
}
