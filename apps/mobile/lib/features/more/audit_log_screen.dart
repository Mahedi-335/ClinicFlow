import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/audit_models.dart';
import '../../core/repositories/api_repositories.dart'
    show dateLabel, dateTimeLabel;
import '../../core/repositories/audit_repository.dart';
import '../../core/repositories/facility_repository.dart'
    show DemoFacilityStructure;
import '../../core/repositories/staff_repository.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart' show RoleAssignment;
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Audit log — the one owner place is More > Audit log.
///
/// `audit.read` only, mirroring the backend: an organization-wide
/// grant sees every facility; a facility-scoped grant is searched
/// with its facility and sees only that facility. Search is the
/// backend action substring match; actor and date range are server
/// filters too, and the list pages with Load more. Metadata in the
/// detail sheet is secret-stripped by the backend and stripped
/// again on the device, so tokens/passwords never render.
///
/// The backend returns actor ids, not names. Names resolve from
/// the signed-in user and, when the role may read the staff list
/// (`users.manage`, e.g. the owner), from there; otherwise a short
/// actor id is shown. Demo mode uses labelled sample entries; the
/// demo administrator stands in for the owner/auditor so the list
/// can be judged, other demo roles see the permission state.
class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key});

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

enum _DatePreset { all, today, last7, last30, custom }

/// Action substring chips; null means every action.
const _actionChips = <(String labelKey, String? action)>[
  ('audit_all_actions', null),
  ('audit_action_patients', 'patient.'),
  ('audit_action_billing', 'billing.'),
  ('audit_action_appointments', 'appointment.'),
  ('audit_action_signin', 'auth.'),
];

class _AuditLogScreenState extends State<AuditLogScreen> {
  static const _pageSize = 20;

  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _searchText = '';
  String? _actionChip;
  String? _actorId;
  _DatePreset _datePreset = _DatePreset.all;
  DateTimeRange? _customRange;

  List<AuditEntry> _entries = const [];
  int _total = 0;
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _failed = false;
  bool _forbidden = false;
  int _requestSeq = 0;

  /// Actor id -> display name, learned from demo seed, the
  /// signed-in user, the staff list and loaded entries.
  final _actorLabels = <String, String>{};

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  List<RoleAssignment> get _roles => _live
      ? (_data.session.user?.roles ?? const [])
      : [
          RoleAssignment(
            role: _shell.role.value.name,
            facilityId: null,
            permissions: _shell.role.value == ClinicRole.administrator
                ? {'audit.read'}
                : const {},
          ),
        ];

  ({bool allowed, String? facilityId}) get _access => auditAccess(
        _roles,
        sessionFacilityId: _live ? _data.session.facilityId : null,
      );

  bool get _hasFilters =>
      _searchText.trim().isNotEmpty ||
      _actionChip != null ||
      _actorId != null ||
      _datePreset != _DatePreset.all;

  String? get _effectiveAction {
    final search = _searchText.trim();
    return search.isNotEmpty ? search : _actionChip;
  }

  /// Local date range for the preset; [AuditQuery] carries the
  /// instants and the repository sends them as UTC. `to` is the
  /// midnight after the last day (backend range is exclusive).
  ({DateTime? from, DateTime? to}) get _dateRange {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    return switch (_datePreset) {
      _DatePreset.all => (from: null, to: null),
      _DatePreset.today => (from: today, to: tomorrow),
      _DatePreset.last7 => (
          from: today.subtract(const Duration(days: 6)),
          to: tomorrow,
        ),
      _DatePreset.last30 => (
          from: today.subtract(const Duration(days: 29)),
          to: tomorrow,
        ),
      _DatePreset.custom => _customRange == null
          ? (from: null, to: null)
          : (
              from: DateTime(
                _customRange!.start.year,
                _customRange!.start.month,
                _customRange!.start.day,
              ),
              to: DateTime(
                _customRange!.end.year,
                _customRange!.end.month,
                _customRange!.end.day,
              ).add(const Duration(days: 1)),
            ),
    };
  }

  AuditQuery _query(int page) {
    final range = _dateRange;
    return AuditQuery(
      actorUserId: _actorId,
      action: _effectiveAction,
      facilityId: _access.facilityId,
      fromUtc: range.from,
      toUtc: range.to,
      page: page,
      pageSize: _pageSize,
    );
  }

  @override
  void initState() {
    super.initState();
    if (!_live) {
      for (final actor in DemoAuditLog.instance.actors) {
        _actorLabels[actor.id] = actor.name;
      }
    } else {
      final user = _data.session.user;
      if (user != null) _actorLabels[user.userId] = user.displayName;
      _loadStaffNames();
    }
    _loadFirst();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Best-effort actor names from the staff list; only roles with
  /// organization-wide `users.manage` may read it, and a failure
  /// simply leaves short actor ids.
  Future<void> _loadStaffNames() async {
    final user = _data.session.user;
    if (user == null || !user.hasPermission('users.manage')) return;
    try {
      final staff = await _data.repositories.staffList();
      if (!mounted) return;
      setState(() {
        for (final member in staff) {
          _actorLabels[member.userId] = member.displayName;
        }
      });
    } catch (_) {
      // Names are a nicety; the audit list itself still loads.
    }
  }

  Future<AuditPage> _fetch(int page) => _live
      ? _data.repositories.auditSearch(_query(page))
      : Future.value(DemoAuditLog.instance.search(_query(page)));

  Future<void> _loadFirst() async {
    if (!_access.allowed) {
      setState(() => _loading = false);
      return;
    }
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _failed = false;
      _forbidden = false;
    });
    try {
      final result = await _fetch(1);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _entries = result.items;
        _total = result.total;
        _page = result.page;
        _loading = false;
        _learnActorNames(result.items);
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _entries = const [];
        _total = 0;
        _loading = false;
        _forbidden = e.statusCode == 403;
        _failed = e.statusCode != 403;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _entries = const [];
        _total = 0;
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _entries.length >= _total) return;
    final seq = _requestSeq;
    setState(() => _loadingMore = true);
    try {
      final result = await _fetch(_page + 1);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        final seen = {for (final entry in _entries) entry.id};
        _entries = [
          ..._entries,
          for (final entry in result.items)
            if (!seen.contains(entry.id)) entry,
        ];
        _total = result.total;
        _page = result.page;
        _loadingMore = false;
        _learnActorNames(result.items);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showClinicSnack('could_not_load_audit'.tr);
    }
  }

  void _learnActorNames(List<AuditEntry> items) {
    for (final entry in items) {
      final id = entry.actorUserId;
      if (id != null && entry.actorName != null) {
        _actorLabels[id] = entry.actorName!;
      }
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || value.trim() == _searchText.trim()) return;
      setState(() => _searchText = value);
      _loadFirst();
    });
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchText = '';
      _actionChip = null;
      _actorId = null;
      _datePreset = _DatePreset.all;
      _customRange = null;
    });
    _loadFirst();
  }

  String _actorLabel(String? actorId, {String? actorName}) {
    if (actorId == null) return 'audit_system'.tr;
    final name = actorName ?? _actorLabels[actorId];
    if (name != null && name.isNotEmpty) return name;
    if (_live && actorId == _data.session.user?.userId) {
      return 'audit_you'.tr;
    }
    return actorId.length > 8 ? actorId.substring(0, 8) : actorId;
  }

  String? _facilityName(String? facilityId) {
    if (facilityId == null) return null;
    final facilities =
        _live ? _data.session.facilities : DemoFacilityStructure.facilities;
    for (final facility in facilities) {
      if (facility.id == facilityId) return facility.name;
    }
    return null;
  }

  String get _dateButtonLabel => switch (_datePreset) {
        _DatePreset.all => 'audit_all_time'.tr,
        _DatePreset.today => 'audit_today'.tr,
        _DatePreset.last7 => 'audit_last_7_days'.tr,
        _DatePreset.last30 => 'audit_last_30_days'.tr,
        _DatePreset.custom => _customRange == null
            ? 'audit_custom_range'.tr
            : '${dateLabel(_customRange!.start)} – '
                '${dateLabel(_customRange!.end)}',
      };

  Future<void> _pickActor() async {
    final actors = <({String? id, String label})>[
      (id: null, label: 'audit_all_actors'.tr),
      for (final entry in _actorLabels.entries)
        (
          id: entry.key,
          label: _live && entry.key == _data.session.user?.userId
              ? '${entry.value} (${'audit_you'.tr})'
              : entry.value,
        ),
      // Actors seen in the list whose names never resolved.
      for (final entry in _entries)
        if (entry.actorUserId != null &&
            !_actorLabels.containsKey(entry.actorUserId))
          (id: entry.actorUserId, label: _actorLabel(entry.actorUserId)),
    ];
    final seen = <String?>{};
    actors.retainWhere((actor) => seen.add(actor.id));
    final picked = await showModalBottomSheet<({String? id})>(
      context: context,
      builder: (_) => _PickSheet(
        title: 'audit_actor'.tr,
        options: [
          for (final actor in actors)
            (
              label: actor.label,
              selected: actor.id == _actorId,
              value: (id: actor.id),
            ),
        ],
      ),
    );
    if (picked == null || !mounted || picked.id == _actorId) return;
    setState(() => _actorId = picked.id);
    _loadFirst();
  }

  Future<void> _pickDate() async {
    final picked = await showModalBottomSheet<_DatePreset>(
      context: context,
      builder: (_) => _PickSheet(
        title: 'audit_time'.tr,
        options: [
          for (final preset in _DatePreset.values)
            (
              label: switch (preset) {
                _DatePreset.all => 'audit_all_time'.tr,
                _DatePreset.today => 'audit_today'.tr,
                _DatePreset.last7 => 'audit_last_7_days'.tr,
                _DatePreset.last30 => 'audit_last_30_days'.tr,
                _DatePreset.custom => 'audit_custom_range'.tr,
              },
              selected: preset == _datePreset,
              value: preset,
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    if (picked != _DatePreset.custom) {
      if (picked == _datePreset) return;
      setState(() => _datePreset = picked);
      _loadFirst();
      return;
    }
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _customRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 6)),
            end: now,
          ),
    );
    if (range == null || !mounted) return;
    setState(() {
      _datePreset = _DatePreset.custom;
      _customRange = range;
    });
    _loadFirst();
  }

  void _showDetail(AuditEntry entry) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AuditDetailSheet(
        entry: entry,
        actorLabel: _actorLabel(entry.actorUserId, actorName: entry.actorName),
        facilityName: _facilityName(entry.facilityId),
        demo: !_live,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    return ClinicPage(
      title: 'audit_log'.tr,
      subtitle: _live ? 'audit_log_sub'.tr : 'demo_audit_log_sub'.tr,
      children: [
        if (!_live) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: StatusChip(
              label: 'demo_data'.tr,
              icon: Icons.science_rounded,
              color: ClinicColors.amber,
              soft: ClinicColors.amberSoft,
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        if (!access.allowed || _forbidden)
          StateView(
            icon: Icons.lock_rounded,
            title: 'audit_no_access'.tr,
            message: 'audit_no_access_sub'.tr,
          )
        else ...[
          SearchField(
            hint: 'search_audit'.tr,
            controller: _searchController,
            onChanged: _onSearchChanged,
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final (labelKey, action) in _actionChips)
                ChoiceChip(
                  label: Text(labelKey.tr),
                  selected: _searchText.trim().isEmpty && _actionChip == action,
                  showCheckmark: false,
                  onSelected: (_) {
                    _searchDebounce?.cancel();
                    _searchController.clear();
                    setState(() {
                      _searchText = '';
                      _actionChip = action;
                    });
                    _loadFirst();
                  },
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: _FilterButton(
                  icon: Icons.person_rounded,
                  label: _actorId == null
                      ? 'audit_all_actors'.tr
                      : _actorLabel(_actorId),
                  active: _actorId != null,
                  onTap: _pickActor,
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: _FilterButton(
                  icon: Icons.calendar_month_rounded,
                  label: _dateButtonLabel,
                  active: _datePreset != _DatePreset.all,
                  onTap: _pickDate,
                ),
              ),
            ],
          ),
          if (access.facilityId != null) ...[
            const SizedBox(height: Space.md),
            Row(
              children: [
                const Icon(
                  Icons.apartment_rounded,
                  size: 17,
                  color: ClinicColors.slate,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'audit_facility_only'.trParams({
                      'facility':
                          _facilityName(access.facilityId) ?? 'facility'.tr,
                    }),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ClinicColors.slate,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: Space.md),
          ..._body(),
        ],
      ],
    );
  }

  List<Widget> _body() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: Space.xxl),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_failed) {
      return [
        StateView(
          icon: Icons.cloud_off_rounded,
          title: 'could_not_load_audit'.tr,
          message: 'offline'.tr,
          actionLabel: 'retry'.tr,
          onAction: _loadFirst,
        ),
      ];
    }
    if (_entries.isEmpty) {
      return [
        StateView(
          icon:
              _hasFilters ? Icons.search_off_rounded : Icons.fact_check_rounded,
          title: (_hasFilters ? 'audit_no_matches' : 'audit_no_entries').tr,
          message:
              (_hasFilters ? 'audit_no_matches_sub' : 'audit_no_entries_sub')
                  .tr,
          actionLabel: _hasFilters ? 'audit_clear_filters'.tr : null,
          onAction: _hasFilters ? _clearFilters : null,
        ),
      ];
    }
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              'audit_count'.trParams({
                'shown': '${_entries.length}',
                'total': '$_total',
              }),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ClinicColors.slate,
              ),
            ),
          ),
          if (_hasFilters)
            TextButton(
              onPressed: _clearFilters,
              child: Text('audit_clear_filters'.tr),
            ),
        ],
      ),
      const SizedBox(height: Space.sm),
      _FlatBox(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < _entries.length; i++) ...[
              _AuditRow(
                entry: _entries[i],
                actorLabel: _actorLabel(
                  _entries[i].actorUserId,
                  actorName: _entries[i].actorName,
                ),
                onTap: () => _showDetail(_entries[i]),
              ),
              if (i < _entries.length - 1) const Divider(indent: 68),
            ],
          ],
        ),
      ),
      if (_entries.length < _total) ...[
        const SizedBox(height: Space.lg),
        OutlinedButton.icon(
          onPressed: _loadingMore ? null : _loadMore,
          icon: _loadingMore
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.expand_more_rounded, size: 20),
          label: Text('audit_load_more'.tr),
        ),
      ],
    ];
  }
}

/// Human title for a backend action code; the raw code stays
/// visible in the detail sheet.
String auditActionTitle(String action) {
  const known = {
    'auth.login': 'Signed in',
    'auth.login_failed': 'Sign-in failed',
    'auth.logout': 'Signed out',
    'auth.refresh': 'Session refreshed',
    'auth.refresh_reuse_detected': 'Session reuse detected',
    'checked_in': 'Checked in',
  };
  final mapped = known[action];
  if (mapped != null) return mapped;
  final words =
      action.split(RegExp(r'[._]')).where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return action;
  return [
    '${words.first[0].toUpperCase()}${words.first.substring(1)}',
    ...words.skip(1),
  ].join(' ');
}

String auditEntityTitle(String entityType) {
  final words = entityType.split('_').where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return entityType;
  return [
    '${words.first[0].toUpperCase()}${words.first.substring(1)}',
    ...words.skip(1),
  ].join(' ');
}

String _shortId(String? id) {
  if (id == null || id.isEmpty) return '';
  return id.length > 12 ? '${id.substring(0, 8)}…' : id;
}

(IconData, Color, Color) _actionStyle(String action) {
  if (action.startsWith('patient.')) {
    return (Icons.person_rounded, ClinicColors.blue, ClinicColors.blueSoft);
  }
  if (action.startsWith('billing.')) {
    return (
      Icons.receipt_long_rounded,
      ClinicColors.green,
      ClinicColors.greenSoft,
    );
  }
  if (action.startsWith('appointment.') || action.startsWith('queue.')) {
    return (
      Icons.calendar_month_rounded,
      ClinicColors.tealDark,
      ClinicColors.tealSoft,
    );
  }
  if (action.startsWith('auth.') || action.startsWith('user.')) {
    return (Icons.lock_rounded, ClinicColors.violet, ClinicColors.violetSoft);
  }
  if (action.startsWith('prescription.') ||
      action.startsWith('clinical_note.') ||
      action.startsWith('encounter.')) {
    return (
      Icons.medication_rounded,
      ClinicColors.violet,
      ClinicColors.violetSoft,
    );
  }
  if (action.startsWith('diagnostic')) {
    return (Icons.biotech_rounded, ClinicColors.amber, ClinicColors.amberSoft);
  }
  return (Icons.fact_check_rounded, ClinicColors.slate, ClinicColors.surface);
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({
    required this.entry,
    required this.actorLabel,
    required this.onTap,
  });

  final AuditEntry entry;
  final String actorLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, accent, soft) = _actionStyle(entry.action);
    final meta = [
      actorLabel,
      auditEntityTitle(entry.entityType),
    ].join(' · ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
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
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: accent, size: 21),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auditActionTitle(entry.action),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: ClinicColors.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        dateTimeLabel(entry.createdAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ClinicColors.slate,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.sm),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: ClinicColors.slate,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Equal filter buttons for actor and date; the label is the
/// current selection, filled soft when a filter is active.
class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: active ? ClinicColors.tealSoft : Colors.white,
        borderRadius: BorderRadius.circular(Radii.inner),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.inner),
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.inner),
              border: Border.all(
                color: active
                    ? ClinicColors.teal.withValues(alpha: 0.45)
                    : ClinicColors.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: active ? ClinicColors.tealDark : ClinicColors.slate,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: active ? ClinicColors.tealDark : ClinicColors.ink,
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: ClinicColors.slate,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Simple one-choice bottom sheet (actor / date preset).
class _PickSheet<T> extends StatelessWidget {
  const _PickSheet({required this.title, required this.options});

  final String title;
  final List<({String label, bool selected, T value})> options;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.lg,
          Space.page,
          Space.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: ClinicColors.ink,
              ),
            ),
            const SizedBox(height: Space.sm),
            for (final option in options)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 52,
                title: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight:
                        option.selected ? FontWeight.w800 : FontWeight.w600,
                    color: ClinicColors.ink,
                  ),
                ),
                trailing: option.selected
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: ClinicColors.tealDark,
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(option.value),
              ),
          ],
        ),
      ),
    );
  }
}

class _AuditDetailSheet extends StatelessWidget {
  const _AuditDetailSheet({
    required this.entry,
    required this.actorLabel,
    required this.facilityName,
    required this.demo,
  });

  final AuditEntry entry;
  final String actorLabel;
  final String? facilityName;
  final bool demo;

  @override
  Widget build(BuildContext context) {
    final metadata = _flattenMetadata(entry.after);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.lg,
          Space.page,
          Space.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auditActionTitle(entry.action),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: ClinicColors.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entry.action,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: ClinicColors.slate,
                        ),
                      ),
                    ],
                  ),
                ),
                if (demo) ...[
                  const SizedBox(width: Space.sm),
                  StatusChip(
                    label: 'demo_data'.tr,
                    icon: Icons.science_rounded,
                    color: ClinicColors.amber,
                    soft: ClinicColors.amberSoft,
                  ),
                ],
              ],
            ),
            const SizedBox(height: Space.lg),
            _DetailRow(label: 'audit_actor'.tr, value: actorLabel),
            _DetailRow(
              label: 'audit_entity'.tr,
              value: [
                auditEntityTitle(entry.entityType),
                if (_shortId(entry.entityId).isNotEmpty)
                  _shortId(entry.entityId),
              ].join(' · '),
            ),
            if (facilityName != null)
              _DetailRow(label: 'facility'.tr, value: facilityName!),
            _DetailRow(
              label: 'audit_time'.tr,
              value: dateTimeLabel(entry.createdAt),
            ),
            const SizedBox(height: Space.lg),
            Text(
              'audit_metadata'.tr,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: ClinicColors.slate,
              ),
            ),
            const SizedBox(height: Space.sm),
            if (metadata.isEmpty)
              Text(
                'audit_no_metadata'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              _FlatBox(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.sm,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < metadata.length; i++) ...[
                      _DetailRow(
                        label: metadata[i].$1,
                        value: metadata[i].$2,
                        compact: true,
                      ),
                      if (i < metadata.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.compact = false,
  });

  final String label;
  final String value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 8 : 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ClinicColors.slate,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: ClinicColors.ink,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Flatten `after` metadata into label/value rows. Secret keys are
/// stripped again here (the backend and repository already strip),
/// so a token/password value can never render.
List<(String, String)> _flattenMetadata(Map<String, dynamic>? after) {
  if (after == null) return const [];
  final clean = stripAuditSecrets(after);
  if (clean is! Map<String, dynamic>) return const [];
  final rows = <(String, String)>[];
  void walk(String prefix, dynamic value) {
    if (value is Map) {
      if (value.isEmpty) {
        rows.add((prefix, '—'));
        return;
      }
      for (final entry in value.entries) {
        walk(
          prefix.isEmpty ? '${entry.key}' : '$prefix · ${entry.key}',
          entry.value,
        );
      }
      return;
    }
    if (value is List) {
      if (value.every((item) => item is! Map && item is! List)) {
        rows.add((prefix, value.join(', ')));
        return;
      }
      for (var i = 0; i < value.length; i++) {
        walk('$prefix ${i + 1}', value[i]);
      }
      return;
    }
    rows.add((prefix, value == null ? '—' : '$value'));
  }

  walk('', clean);
  return rows;
}

/// Flat white box: border only, no shadow, no floating-card look
/// (same as the catalogs list).
class _FlatBox extends StatelessWidget {
  const _FlatBox({required this.child, this.padding = EdgeInsets.zero});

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
