import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/catalog_models.dart';
import '../../core/models/models.dart' show formatMoney;
import '../../core/repositories/catalog_repository.dart';
import '../../core/repositories/facility_repository.dart'
    show DemoFacilityStructure;
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart' show RoleAssignment;
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Services & tests — the one owner place is
/// More > Services & tests. Catalog add/edit/deactivate live here
/// only; billing and diagnostics read prices, never edit them.
///
/// Permissions mirror the backend (see catalog_repository):
/// services read `billing.create|payments.record|reports.read` for
/// the listed facility, write `billing.create` for the item's
/// facility (org-wide items need an org-wide grant); tests read
/// diagnostics/encounters/billing/facility permissions and write
/// `diagnostics.order|facility.manage`, org-level. A tab the role
/// cannot read shows a clean no-access note; a readable tab the
/// role cannot write is read-only. Demo roles mirror the backend
/// role map on labelled local demo catalogs.
class CatalogsScreen extends StatefulWidget {
  const CatalogsScreen({super.key});

  @override
  State<CatalogsScreen> createState() => _CatalogsScreenState();
}

enum _CatalogTab { services, tests }

enum _StatusFilter { all, active, inactive }

class _CatalogsScreenState extends State<CatalogsScreen> {
  _CatalogTab _tab = _CatalogTab.services;
  _StatusFilter _filter = _StatusFilter.all;
  String _query = '';
  List<ServiceCatalogItem> _services = const [];
  List<DiagnosticCatalogItem> _tests = const [];
  final _busyIds = <String>{};
  bool _loading = true;
  bool _servicesFailed = false;
  bool _testsFailed = false;

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  /// Live: the session's real grants. Demo: the demo role's backend
  /// permission set as one org-wide grant, so both paths run the
  /// same permission mirrors.
  List<RoleAssignment> get _roles => _live
      ? (_data.session.user?.roles ?? const [])
      : [
          RoleAssignment(
            role: _shell.role.value.name,
            facilityId: null,
            permissions: _demoPermissions(_shell.role.value),
          ),
        ];

  static Set<String> _demoPermissions(ClinicRole role) => switch (role) {
        ClinicRole.administrator => {'facility.manage', 'reports.read'},
        ClinicRole.billing => {
            'billing.create',
            'payments.record',
            'reports.read',
          },
        ClinicRole.doctor => {'diagnostics.order', 'encounters.read'},
        ClinicRole.nurse => {'encounters.read'},
        ClinicRole.receptionist => <String>{},
      };

  /// Facility whose services are listed (org-wide items included).
  /// Normally the session facility; when the role can only read
  /// services at one other facility, that facility is used so a
  /// facility-scoped billing grant still works.
  String? get _facilityId {
    if (!_live) return DemoFacilityStructure.facilities.first.id;
    final sessionFacility = _data.session.facilityId;
    if (canReadServiceCatalog(_roles, facilityId: sessionFacility)) {
      return sessionFacility;
    }
    final scoped = {
      for (final role in _roles)
        if (role.facilityId != null &&
            role.permissions.any(serviceCatalogReadPermissions.contains))
          role.facilityId!,
    };
    return scoped.length == 1 ? scoped.single : sessionFacility;
  }

  String? get _facilityName {
    final id = _facilityId;
    if (id == null) return null;
    final facilities =
        _live ? _data.session.facilities : DemoFacilityStructure.facilities;
    for (final facility in facilities) {
      if (facility.id == id) return facility.name;
    }
    return null;
  }

  bool get _canReadServices =>
      canReadServiceCatalog(_roles, facilityId: _facilityId);
  bool get _canReadTests => canReadDiagnosticCatalog(_roles);
  bool get _canWriteTests => canWriteDiagnosticCatalog(_roles);

  bool get _canCreateServiceOrgWide =>
      canWriteServiceCatalog(_roles, facilityId: null);
  bool get _canCreateServiceAtFacility =>
      _facilityId != null &&
      canWriteServiceCatalog(_roles, facilityId: _facilityId);
  bool get _canCreateService =>
      _canCreateServiceOrgWide || _canCreateServiceAtFacility;

  bool _canEditService(ServiceCatalogItem item) =>
      canWriteServiceCatalog(_roles, facilityId: item.facilityId);

  bool _matches(String query, Iterable<String?> fields) {
    if (query.isEmpty) return true;
    final needle = query.toLowerCase();
    return fields.any((f) => (f ?? '').toLowerCase().contains(needle));
  }

  bool _statusMatches(bool isActive) => switch (_filter) {
        _StatusFilter.all => true,
        _StatusFilter.active => isActive,
        _StatusFilter.inactive => !isActive,
      };

  List<ServiceCatalogItem> get _visibleServices => [
        for (final item in _services)
          if (_statusMatches(item.isActive) &&
              _matches(_query, [
                item.name,
                item.code,
                'service_category_${item.category}'.tr,
              ]))
            item,
      ];

  List<DiagnosticCatalogItem> get _visibleTests => [
        for (final item in _tests)
          if (_statusMatches(item.isActive) &&
              _matches(_query, [
                item.name,
                item.code,
                item.category,
                item.specimenType,
              ]))
            item,
      ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _servicesFailed = false;
        _testsFailed = false;
      });
    }
    final results = await Future.wait([_fetchServices(), _fetchTests()]);
    if (!mounted) return;
    final (services, servicesFailed) =
        results[0] as (List<ServiceCatalogItem>, bool);
    final (tests, testsFailed) =
        results[1] as (List<DiagnosticCatalogItem>, bool);
    if (silent && (servicesFailed || testsFailed)) {
      showClinicSnack('could_not_load_catalogs'.tr);
    }
    setState(() {
      if (!servicesFailed) _services = services;
      if (!testsFailed) _tests = tests;
      _servicesFailed = servicesFailed && _services.isEmpty;
      _testsFailed = testsFailed && _tests.isEmpty;
      _loading = false;
    });
  }

  Future<(List<ServiceCatalogItem>, bool)> _fetchServices() async {
    if (!_canReadServices) return (const <ServiceCatalogItem>[], false);
    try {
      final items = _live
          ? await _data.repositories.serviceCatalogList(facilityId: _facilityId)
          : DemoCatalogs.instance.services(facilityId: _facilityId);
      return (items, false);
    } catch (_) {
      return (const <ServiceCatalogItem>[], true);
    }
  }

  Future<(List<DiagnosticCatalogItem>, bool)> _fetchTests() async {
    if (!_canReadTests) return (const <DiagnosticCatalogItem>[], false);
    try {
      final items = _live
          ? await _data.repositories.diagnosticCatalogList()
          : DemoCatalogs.instance.tests();
      return (items, false);
    } catch (_) {
      return (const <DiagnosticCatalogItem>[], true);
    }
  }

  Future<void> _serviceSheet([ServiceCatalogItem? existing]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ServiceSheet(
        existing: existing,
        facilityId: _facilityId,
        facilityName: _facilityName,
        canCreateOrgWide: _canCreateServiceOrgWide,
        canCreateAtFacility: _canCreateServiceAtFacility,
        tests: _tests,
        existingCodes: {
          for (final item in _services)
            if (item.id != existing?.id) item.code.toLowerCase(),
        },
        live: _live,
      ),
    );
    if (saved == true && mounted) {
      showClinicSnack(
        (_live
                ? (existing == null ? 'service_added' : 'service_saved')
                : (existing == null
                    ? 'demo_service_added'
                    : 'demo_service_saved'))
            .tr,
      );
      await _load(silent: true);
    }
  }

  Future<void> _testSheet([DiagnosticCatalogItem? existing]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TestSheet(
        existing: existing,
        existingCodes: {
          for (final item in _tests)
            if (item.id != existing?.id) item.code.toLowerCase(),
        },
        live: _live,
      ),
    );
    if (saved == true && mounted) {
      showClinicSnack(
        (_live
                ? (existing == null ? 'test_added' : 'test_saved')
                : (existing == null ? 'demo_test_added' : 'demo_test_saved'))
            .tr,
      );
      await _load(silent: true);
    }
  }

  /// The active toggle lives on the row only (one thing, one
  /// place): edit sheets keep the current status untouched.
  Future<void> _toggleService(ServiceCatalogItem item, bool active) async {
    if (_busyIds.contains(item.id)) return;
    setState(() => _busyIds.add(item.id));
    try {
      final status = active ? 'active' : 'inactive';
      if (_live) {
        await _data.repositories.updateServiceCatalogItem(
          item,
          name: item.name,
          category: item.category,
          priceMinor: item.priceMinor,
          taxRateBps: item.taxRateBps,
          diagnosticCatalogItemId: item.diagnosticCatalogItemId,
          status: status,
        );
      } else {
        DemoCatalogs.instance.updateService(
          item,
          name: item.name,
          category: item.category,
          priceMinor: item.priceMinor,
          taxRateBps: item.taxRateBps,
          diagnosticCatalogItemId: item.diagnosticCatalogItemId,
          status: status,
        );
      }
      if (!mounted) return;
      showClinicSnack((_live ? 'service_saved' : 'demo_service_saved').tr);
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showClinicSnack(catalogErrorMessage(e));
      await _load(silent: true);
    } on StateError catch (e) {
      if (mounted) showClinicSnack(_stateErrorLabel(e));
      await _load(silent: true);
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.id));
    }
  }

  Future<void> _toggleTest(DiagnosticCatalogItem item, bool active) async {
    if (_busyIds.contains(item.id)) return;
    setState(() => _busyIds.add(item.id));
    try {
      final status = active ? 'active' : 'inactive';
      if (_live) {
        await _data.repositories.updateDiagnosticCatalogItem(
          item,
          name: item.name,
          category: item.category,
          specimenType: item.specimenType,
          priceMinor: item.priceMinor,
          referenceRange: item.referenceRange,
          turnaroundHours: item.turnaroundHours,
          status: status,
        );
      } else {
        DemoCatalogs.instance.updateTest(
          item,
          name: item.name,
          category: item.category,
          specimenType: item.specimenType,
          priceMinor: item.priceMinor,
          referenceRange: item.referenceRange,
          turnaroundHours: item.turnaroundHours,
          status: status,
        );
      }
      if (!mounted) return;
      showClinicSnack((_live ? 'test_saved' : 'demo_test_saved').tr);
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showClinicSnack(catalogErrorMessage(e));
      await _load(silent: true);
    } on StateError catch (e) {
      if (mounted) showClinicSnack(_stateErrorLabel(e));
      await _load(silent: true);
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final noAccess = !_canReadServices && !_canReadTests;
    return ClinicPage(
      title: 'catalogs'.tr,
      subtitle: _live ? 'catalogs_sub'.tr : 'demo_catalogs_sub'.tr,
      children: [
        if (!_live) ...[
          const _DemoChip(),
          const SizedBox(height: Space.md),
        ],
        if (noAccess)
          StateView(
            icon: Icons.lock_rounded,
            title: 'catalog_no_access'.tr,
            message: 'catalog_no_access_sub'.tr,
          )
        else ...[
          _CatalogTabs(
            tab: _tab,
            onChanged: (tab) => setState(() => _tab = tab),
          ),
          const SizedBox(height: Space.md),
          SearchField(
            hint: 'search_catalog'.tr,
            onChanged: (value) => setState(() => _query = value.trim()),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final filter in _StatusFilter.values)
                ChoiceChip(
                  label: Text(
                    switch (filter) {
                      _StatusFilter.all => 'catalog_all'.tr,
                      _StatusFilter.active => 'catalog_active'.tr,
                      _StatusFilter.inactive => 'catalog_inactive'.tr,
                    },
                  ),
                  selected: _filter == filter,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _filter = filter),
                ),
              Text(
                _countLabel(
                  _tab == _CatalogTab.services
                      ? _visibleServices.length
                      : _visibleTests.length,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: ClinicColors.slate,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          if (_tab == _CatalogTab.services)
            ..._servicesTab()
          else
            ..._testsTab(),
        ],
      ],
    );
  }

  List<Widget> _servicesTab() {
    if (!_canReadServices) {
      return [_LockNote(message: 'catalog_services_no_access'.tr)];
    }
    if (_loading) return const [_Loading()];
    if (_servicesFailed) {
      return [
        StateView(
          icon: Icons.cloud_off_rounded,
          title: 'could_not_load_catalogs'.tr,
          message: 'offline'.tr,
          actionLabel: 'retry'.tr,
          onAction: _load,
        ),
      ];
    }
    final visible = _visibleServices;
    return [
      if (!_canCreateService) ...[
        _LockNote(message: 'catalog_services_read_only'.tr),
        const SizedBox(height: Space.md),
      ],
      if (_services.isEmpty)
        StateView(
          icon: Icons.receipt_long_rounded,
          title: 'catalog_no_services'.tr,
          message: 'catalog_no_services_sub'.tr,
        )
      else if (visible.isEmpty)
        StateView(
          icon: Icons.search_off_rounded,
          title: 'catalog_no_matches'.tr,
          message: 'catalog_no_matches_sub'.tr,
        )
      else
        _FlatBox(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < visible.length; i++) ...[
                _CatalogRow(
                  name: visible[i].name,
                  meta: _serviceMeta(visible[i]),
                  priceMinor: visible[i].priceMinor,
                  currency: visible[i].currency,
                  isActive: visible[i].isActive,
                  canEdit: _canEditService(visible[i]),
                  busy: _busyIds.contains(visible[i].id),
                  onTap: () => _serviceSheet(visible[i]),
                  onToggle: (active) => _toggleService(visible[i], active),
                ),
                if (i < visible.length - 1) const Divider(indent: Space.lg),
              ],
            ],
          ),
        ),
      if (_canCreateService) ...[
        const SizedBox(height: Space.lg),
        PrimaryButton(
          label: 'add_service'.tr,
          icon: Icons.add_rounded,
          onPressed: () => _serviceSheet(),
        ),
      ],
    ];
  }

  List<Widget> _testsTab() {
    if (!_canReadTests) {
      return [_LockNote(message: 'catalog_tests_no_access'.tr)];
    }
    if (_loading) return const [_Loading()];
    if (_testsFailed) {
      return [
        StateView(
          icon: Icons.cloud_off_rounded,
          title: 'could_not_load_catalogs'.tr,
          message: 'offline'.tr,
          actionLabel: 'retry'.tr,
          onAction: _load,
        ),
      ];
    }
    final visible = _visibleTests;
    return [
      if (!_canWriteTests) ...[
        _LockNote(message: 'catalog_tests_read_only'.tr),
        const SizedBox(height: Space.md),
      ],
      if (_tests.isEmpty)
        StateView(
          icon: Icons.biotech_rounded,
          title: 'catalog_no_tests'.tr,
          message: 'catalog_no_tests_sub'.tr,
        )
      else if (visible.isEmpty)
        StateView(
          icon: Icons.search_off_rounded,
          title: 'catalog_no_matches'.tr,
          message: 'catalog_no_matches_sub'.tr,
        )
      else
        _FlatBox(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < visible.length; i++) ...[
                _CatalogRow(
                  name: visible[i].name,
                  meta: _testMeta(visible[i]),
                  priceMinor: visible[i].priceMinor,
                  currency: visible[i].currency,
                  isActive: visible[i].isActive,
                  canEdit: _canWriteTests,
                  busy: _busyIds.contains(visible[i].id),
                  onTap: () => _testSheet(visible[i]),
                  onToggle: (active) => _toggleTest(visible[i], active),
                ),
                if (i < visible.length - 1) const Divider(indent: Space.lg),
              ],
            ],
          ),
        ),
      if (_canWriteTests) ...[
        const SizedBox(height: Space.lg),
        PrimaryButton(
          label: 'add_test'.tr,
          icon: Icons.add_rounded,
          onPressed: () => _testSheet(),
        ),
      ],
    ];
  }

  String _serviceMeta(ServiceCatalogItem item) {
    final linked = _tests.where((t) => t.id == item.diagnosticCatalogItemId);
    return [
      item.code,
      'service_category_${item.category}'.tr,
      // Org-wide is the default and stays unlabelled; only a
      // facility-scoped item names its facility.
      if (item.facilityId != null) _facilityName ?? 'facility'.tr,
      if (item.taxRateBps > 0)
        'tax_label'.trParams({'percent': taxInputText(item.taxRateBps)}),
      if (linked.isNotEmpty) linked.first.code,
      if (!item.isActive) 'catalog_inactive'.tr,
    ].join(' · ');
  }

  String _testMeta(DiagnosticCatalogItem item) => [
        item.code,
        if (item.category != null) item.category!,
        if (item.specimenType != null) item.specimenType!,
        if (item.referenceRange != null)
          'reference_label'.trParams({'range': item.referenceRange!}),
        if (item.turnaroundHours != null)
          'turnaround_label'.trParams({'hours': '${item.turnaroundHours}'}),
        if (!item.isActive) 'catalog_inactive'.tr,
      ].join(' · ');
}

String _countLabel(int count) => count == 1
    ? 'catalog_count_one'.tr
    : 'catalog_count'.trParams({'count': '$count'});

String _stateErrorLabel(StateError e) {
  final label = e.message.tr;
  return label == e.message ? e.message : label;
}

/// Clean message for backend failures here: duplicate codes and
/// version conflicts get plain words; anything else keeps the
/// server text.
String catalogErrorMessage(ApiException e) {
  if (e.code == 'service_code_exists' ||
      e.code == 'catalog_code_exists' ||
      e.message.toLowerCase().contains('code already exists')) {
    return 'catalog_code_already_used'.tr;
  }
  if (e.code == 'version_conflict' || e.statusCode == 409) {
    return 'catalog_version_conflict'.tr;
  }
  if (e.statusCode == 403) return 'catalog_no_access'.tr;
  if (e.statusCode == 404) return 'record_not_found_reload'.tr;
  return e.message;
}

/// Equal halves, selected is filled — same pattern as the language
/// toggle in Settings.
class _CatalogTabs extends StatelessWidget {
  const _CatalogTabs({required this.tab, required this.onChanged});

  final _CatalogTab tab;
  final ValueChanged<_CatalogTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(color: ClinicColors.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _CatalogTabButton(
              icon: Icons.receipt_long_rounded,
              label: 'catalog_services'.tr,
              selected: tab == _CatalogTab.services,
              onTap: () => onChanged(_CatalogTab.services),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _CatalogTabButton(
              icon: Icons.biotech_rounded,
              label: 'catalog_tests'.tr,
              selected: tab == _CatalogTab.tests,
              onTap: () => onChanged(_CatalogTab.tests),
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogTabButton extends StatelessWidget {
  const _CatalogTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.inner - 4),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              gradient: selected ? heroGradient : null,
              borderRadius: BorderRadius.circular(Radii.inner - 4),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected ? ClinicColors.mint : ClinicColors.slate,
                ),
                const SizedBox(width: Space.sm),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : ClinicColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.name,
    required this.meta,
    required this.priceMinor,
    required this.currency,
    required this.isActive,
    required this.canEdit,
    required this.busy,
    required this.onTap,
    required this.onToggle,
  });

  final String name;
  final String meta;
  final int priceMinor;
  final String currency;
  final bool isActive;
  final bool canEdit;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final price = formatMoney(
      priceMinor,
      symbol: currency == 'BDT' ? '৳' : '$currency ',
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: canEdit && !busy ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            10,
            Space.md,
            10,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                        color: isActive ? ClinicColors.ink : ClinicColors.slate,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    price,
                    maxLines: 1,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      color: ClinicColors.ink,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.all(Space.sm),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else if (canEdit)
                    Semantics(
                      label: name,
                      child: Switch(
                        value: isActive,
                        activeThumbColor: ClinicColors.tealDark,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: onToggle,
                      ),
                    )
                  else
                    StatusChip(
                      label:
                          (isActive ? 'catalog_active' : 'catalog_inactive').tr,
                      icon: isActive
                          ? Icons.check_circle_rounded
                          : Icons.pause_circle_rounded,
                      color: isActive ? ClinicColors.green : ClinicColors.slate,
                      soft: isActive
                          ? ClinicColors.greenSoft
                          : ClinicColors.surface,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Flat white box: border only, no shadow, no floating-card look.
class _FlatBox extends StatelessWidget {
  const _FlatBox({
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: ClinicColors.cardBorder),
        borderRadius: BorderRadius.circular(Radii.inner),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );
  }
}

class _DemoChip extends StatelessWidget {
  const _DemoChip();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: StatusChip(
        label: 'demo_data'.tr,
        icon: Icons.science_rounded,
        color: ClinicColors.amber,
        soft: ClinicColors.amberSoft,
      ),
    );
  }
}

class _LockNote extends StatelessWidget {
  const _LockNote({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_rounded, size: 18, color: ClinicColors.slate),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: ClinicColors.slate,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: Space.xxl),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// Shared bottom-sheet shell: title, fields, inline error, one save
/// button. Returns true when saved.
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.title,
    required this.live,
    required this.saving,
    required this.error,
    required this.onSave,
    required this.children,
  });

  final String title;
  final bool live;
  final bool saving;
  final String? error;
  final VoidCallback onSave;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Space.page,
          Space.lg,
          Space.page,
          Space.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: ClinicColors.ink,
              ),
            ),
            const SizedBox(height: Space.md),
            if (!live) ...[
              const _DemoChip(),
              const SizedBox(height: Space.md),
            ],
            ...children,
            if (error != null) ...[
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: ClinicColors.red,
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      error!,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ClinicColors.red,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Space.lg),
            PrimaryButton(
              label: saving ? 'checking'.tr : 'save'.tr,
              icon: Icons.check_rounded,
              onPressed: saving ? null : onSave,
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.controller,
    required this.existingCodes,
    required this.enabled,
    this.pattern,
    this.maxLength = 64,
  });

  final TextEditingController controller;

  /// Lower-cased codes already used in this catalog (self excluded).
  final Set<String> existingCodes;
  final bool enabled;

  /// Backend code pattern when it has one (diagnostic catalog).
  final RegExp? pattern;
  final int maxLength;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          enabled: enabled,
          textCapitalization: TextCapitalization.characters,
          maxLength: maxLength,
          decoration: InputDecoration(
            labelText: 'code_label'.tr,
            counterText: '',
          ),
          validator: (value) {
            final code = (value ?? '').trim();
            if (code.isEmpty) return 'code_required'.tr;
            if (pattern != null && !pattern!.hasMatch(code)) {
              return 'catalog_code_invalid'.tr;
            }
            if (existingCodes.contains(code.toLowerCase())) {
              return 'catalog_code_already_used'.tr;
            }
            return null;
          },
        ),
        if (enabled) ...[
          const SizedBox(height: Space.xs),
          Text(
            'catalog_code_hint'.tr,
            style: const TextStyle(
              color: ClinicColors.slate,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

class _PriceField extends StatelessWidget {
  const _PriceField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: 'price_taka'.tr),
      validator: (value) =>
          parsePriceMinor(value ?? '') == null ? 'price_invalid'.tr : null,
    );
  }
}

class _ServiceSheet extends StatefulWidget {
  const _ServiceSheet({
    required this.existing,
    required this.facilityId,
    required this.facilityName,
    required this.canCreateOrgWide,
    required this.canCreateAtFacility,
    required this.tests,
    required this.existingCodes,
    required this.live,
  });

  final ServiceCatalogItem? existing;
  final String? facilityId;
  final String? facilityName;
  final bool canCreateOrgWide;
  final bool canCreateAtFacility;
  final List<DiagnosticCatalogItem> tests;
  final Set<String> existingCodes;
  final bool live;

  @override
  State<_ServiceSheet> createState() => _ServiceSheetState();
}

class _ServiceSheetState extends State<_ServiceSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _code = TextEditingController(text: widget.existing?.code);
  late final _price = TextEditingController(
    text: widget.existing == null
        ? ''
        : priceInputText(widget.existing!.priceMinor),
  );
  late final _tax = TextEditingController(
    text: taxInputText(widget.existing?.taxRateBps ?? 0),
  );
  late String _category = widget.existing?.category ?? 'consultation';

  /// Create scope: null = all facilities. Defaults to all
  /// facilities when permitted (usable on every invoice), else the
  /// listed facility.
  late String? _scopeFacilityId =
      widget.canCreateOrgWide ? null : widget.facilityId;
  late String? _linkedTestId = widget.existing?.diagnosticCatalogItemId;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _price.dispose();
    _tax.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final existing = widget.existing;
      final priceMinor = parsePriceMinor(_price.text)!;
      final taxRateBps = parseTaxRateBps(_tax.text)!;
      if (widget.live) {
        final repositories = Get.find<ClinicData>().repositories;
        if (existing == null) {
          await repositories.createServiceCatalogItem(
            facilityId: _scopeFacilityId,
            code: _code.text,
            name: _name.text,
            category: _category,
            priceMinor: priceMinor,
            taxRateBps: taxRateBps,
            diagnosticCatalogItemId: _linkedTestId,
          );
        } else {
          await repositories.updateServiceCatalogItem(
            existing,
            name: _name.text,
            category: _category,
            priceMinor: priceMinor,
            taxRateBps: taxRateBps,
            diagnosticCatalogItemId: _linkedTestId,
            status: existing.status,
          );
        }
      } else if (existing == null) {
        DemoCatalogs.instance.createService(
          facilityId: _scopeFacilityId,
          code: _code.text,
          name: _name.text,
          category: _category,
          priceMinor: priceMinor,
          taxRateBps: taxRateBps,
          diagnosticCatalogItemId: _linkedTestId,
        );
      } else {
        DemoCatalogs.instance.updateService(
          existing,
          name: _name.text,
          category: _category,
          priceMinor: priceMinor,
          taxRateBps: taxRateBps,
          diagnosticCatalogItemId: _linkedTestId,
          status: existing.status,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = catalogErrorMessage(e));
    } on StateError catch (e) {
      if (mounted) setState(() => _error = _stateErrorLabel(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final linkedMissing = _linkedTestId != null &&
        !widget.tests.any((t) => t.id == _linkedTestId);
    return _SheetShell(
      title: (existing == null ? 'add_service' : 'edit_service').tr,
      live: widget.live,
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: 'service_name'.tr,
                  counterText: '',
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'catalog_name_required'.tr
                    : null,
              ),
              const SizedBox(height: Space.md),
              _CodeField(
                controller: _code,
                existingCodes: widget.existingCodes,
                enabled: existing == null,
              ),
              const SizedBox(height: Space.md),
              DropdownButtonFormField<String>(
                key: ValueKey('category-$_category'),
                initialValue: _category,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'category_label'.tr),
                items: [
                  for (final category in serviceCategories)
                    DropdownMenuItem<String>(
                      value: category,
                      child: Text(
                        'service_category_$category'.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _category = value ?? _category),
              ),
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _PriceField(controller: _price)),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: TextFormField(
                      controller: _tax,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(labelText: 'tax_percent'.tr),
                      validator: (value) => parseTaxRateBps(value ?? '') == null
                          ? 'tax_invalid'.tr
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              if (existing == null)
                DropdownButtonFormField<String?>(
                  key: ValueKey('scope-$_scopeFacilityId'),
                  initialValue: _scopeFacilityId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: 'catalog_scope'.tr),
                  items: [
                    if (widget.canCreateOrgWide)
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          'all_facilities'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (widget.canCreateAtFacility)
                      DropdownMenuItem<String?>(
                        value: widget.facilityId,
                        child: Text(
                          widget.facilityName ?? 'facility'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _scopeFacilityId = value),
                )
              else
                _ScopeLine(
                  label: existing.facilityId == null
                      ? 'all_facilities'.tr
                      : (widget.facilityName ?? 'facility'.tr),
                ),
              if (widget.tests.isNotEmpty || linkedMissing) ...[
                const SizedBox(height: Space.md),
                DropdownButtonFormField<String?>(
                  key: ValueKey('linked-$_linkedTestId'),
                  initialValue: _linkedTestId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: 'linked_test'.tr),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'no_linked_test'.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (linkedMissing)
                      DropdownMenuItem<String?>(
                        value: _linkedTestId,
                        child: Text(
                          'linked_test'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    for (final test in widget.tests)
                      DropdownMenuItem<String?>(
                        value: test.id,
                        child: Text(
                          test.isActive
                              ? '${test.name} (${test.code})'
                              : '${test.name} (${test.code}) · '
                                  '${'catalog_inactive'.tr}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _linkedTestId = value),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ScopeLine extends StatelessWidget {
  const _ScopeLine({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.apartment_rounded,
          size: 18,
          color: ClinicColors.slate,
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            '${'catalog_scope'.tr}: $label',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: ClinicColors.slate,
            ),
          ),
        ),
      ],
    );
  }
}

class _TestSheet extends StatefulWidget {
  const _TestSheet({
    required this.existing,
    required this.existingCodes,
    required this.live,
  });

  final DiagnosticCatalogItem? existing;
  final Set<String> existingCodes;
  final bool live;

  @override
  State<_TestSheet> createState() => _TestSheetState();
}

class _TestSheetState extends State<_TestSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _code = TextEditingController(text: widget.existing?.code);
  late final _category = TextEditingController(text: widget.existing?.category);
  late final _specimen =
      TextEditingController(text: widget.existing?.specimenType);
  late final _price = TextEditingController(
    text: widget.existing == null
        ? ''
        : priceInputText(widget.existing!.priceMinor),
  );
  late final _reference =
      TextEditingController(text: widget.existing?.referenceRange);
  late final _turnaround = TextEditingController(
    text: widget.existing?.turnaroundHours?.toString() ?? '',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _category.dispose();
    _specimen.dispose();
    _price.dispose();
    _reference.dispose();
    _turnaround.dispose();
    super.dispose();
  }

  int? get _turnaroundHours {
    final text = _turnaround.text.trim();
    return text.isEmpty ? null : int.tryParse(text);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final existing = widget.existing;
      final priceMinor = parsePriceMinor(_price.text)!;
      if (widget.live) {
        final repositories = Get.find<ClinicData>().repositories;
        if (existing == null) {
          await repositories.createDiagnosticCatalogItem(
            code: _code.text,
            name: _name.text,
            category: _category.text,
            specimenType: _specimen.text,
            priceMinor: priceMinor,
            referenceRange: _reference.text,
            turnaroundHours: _turnaroundHours,
          );
        } else {
          await repositories.updateDiagnosticCatalogItem(
            existing,
            name: _name.text,
            category: _category.text,
            specimenType: _specimen.text,
            priceMinor: priceMinor,
            referenceRange: _reference.text,
            turnaroundHours: _turnaroundHours,
            status: existing.status,
          );
        }
      } else if (existing == null) {
        DemoCatalogs.instance.createTest(
          code: _code.text,
          name: _name.text,
          category: _category.text,
          specimenType: _specimen.text,
          priceMinor: priceMinor,
          referenceRange: _reference.text,
          turnaroundHours: _turnaroundHours,
        );
      } else {
        DemoCatalogs.instance.updateTest(
          existing,
          name: _name.text,
          category: _category.text,
          specimenType: _specimen.text,
          priceMinor: priceMinor,
          referenceRange: _reference.text,
          turnaroundHours: _turnaroundHours,
          status: existing.status,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = catalogErrorMessage(e));
    } on StateError catch (e) {
      if (mounted) setState(() => _error = _stateErrorLabel(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return _SheetShell(
      title: (existing == null ? 'add_test' : 'edit_test').tr,
      live: widget.live,
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: 'test_name'.tr,
                  counterText: '',
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'catalog_name_required'.tr
                    : null,
              ),
              const SizedBox(height: Space.md),
              _CodeField(
                controller: _code,
                existingCodes: widget.existingCodes,
                enabled: existing == null,
                pattern: RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$'),
                maxLength: 50,
              ),
              const SizedBox(height: Space.md),
              _PriceField(controller: _price),
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _category,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 100,
                      decoration: InputDecoration(
                        labelText: 'test_category'.tr,
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: TextFormField(
                      controller: _specimen,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 100,
                      decoration: InputDecoration(
                        labelText: 'specimen_type'.tr,
                        counterText: '',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _reference,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: 'reference_range'.tr,
                  counterText: '',
                ),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _turnaround,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'turnaround_hours'.tr,
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) return null;
                  final hours = int.tryParse(text);
                  return (hours == null || hours < 1 || hours > 720)
                      ? 'turnaround_invalid'.tr
                      : null;
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
