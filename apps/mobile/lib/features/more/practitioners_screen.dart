import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/models.dart' show formatMoney;
import '../../core/models/practitioner_models.dart';
import '../../core/repositories/practitioner_repository.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart' show Facility;
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Practitioner management — the one owner place is More > Practitioners.
/// List, add/edit, credentials, facility assignment, weekly availability,
/// leave/exceptions and capacity rules live here only; booking screens
/// keep picking from practitioners read-only.
///
/// Permissions mirror the backend: reads need patients.read, writes
/// need facility.manage (org-wide for practitioner/credential/
/// exception/capacity changes, facility-scoped is enough to assign a
/// facility or add a
/// weekly session there). Demo: administrator manages, other demo
/// roles see the same list read-only with labelled demo data.
class PractitionersScreen extends StatefulWidget {
  const PractitionersScreen({super.key});

  @override
  State<PractitionersScreen> createState() => _PractitionersScreenState();
}

class _PractitionersScreenState extends State<PractitionersScreen> {
  final _search = TextEditingController();
  Timer? _searchTimer;
  List<Practitioner> _items = const [];
  bool _loading = true;
  bool _failed = false;
  bool _permissionDenied = false;

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  bool get _canRead {
    if (!_live) return true;
    final user = _data.session.user;
    if (user == null) return false;
    return user.roles.any((r) => r.permissions.contains('patients.read'));
  }

  bool get _canManageOrg => _live
      ? (_data.session.user?.hasPermission('facility.manage') ?? false)
      : _shell.role.value == ClinicRole.administrator;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_canRead) {
      setState(() {
        _loading = false;
        _permissionDenied = true;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
      _permissionDenied = false;
    });
    try {
      final items = _live
          ? await _data.repositories.practitionerList(
              query: _search.text,
              // Facility context only when the grant covers the
              // selected facility; otherwise the backend implies a
              // single-facility scope.
              facilityId:
                  _data.session.can('patients.read') ? _data.facilityId : null,
            )
          : DemoPractitioners.instance.list(_search.text);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionDenied = e.statusCode == 403;
        _failed = e.statusCode != 403;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _add() async {
    final saved = await Get.to<Practitioner>(
      () => const PractitionerFormScreen(),
    );
    if (saved == null || !mounted) return;
    showClinicSnack('practitioner_saved'.tr);
    await _load();
    if (!mounted) return;
    await Get.to<void>(
      () => PractitionerDetailScreen(practitionerId: saved.id),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'practitioners'.tr,
      subtitle: _live ? 'practitioners_sub'.tr : 'demo_practitioners_sub'.tr,
      children: [
        if (_permissionDenied)
          _PermissionState()
        else ...[
          if (!_live) ...[
            const _DemoChip(),
            const SizedBox(height: Space.md),
          ],
          if (!_canManageOrg) ...[
            _ReadOnlyNote(),
            const SizedBox(height: Space.md),
          ],
          SearchField(
            hint: 'search_practitioners'.tr,
            controller: _search,
            onChanged: (_) {
              _searchTimer?.cancel();
              _searchTimer = Timer(
                const Duration(milliseconds: 350),
                _load,
              );
            },
          ),
          const SizedBox(height: Space.md),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            StateView(
              icon: Icons.cloud_off_rounded,
              title: 'could_not_load_practitioners'.tr,
              message: 'offline'.tr,
              actionLabel: 'retry'.tr,
              onAction: _load,
            )
          else if (_items.isEmpty)
            StateView(
              icon: Icons.medical_services_rounded,
              title: 'no_practitioners'.tr,
              message: 'no_practitioners_sub'.tr,
            )
          else
            _FlatBox(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < _items.length; i++) ...[
                    _PractitionerRow(
                      practitioner: _items[i],
                      onTap: () async {
                        await Get.to<void>(
                          () => PractitionerDetailScreen(
                            practitionerId: _items[i].id,
                          ),
                        );
                        if (mounted) await _load();
                      },
                    ),
                    if (i < _items.length - 1) const Divider(indent: 78),
                  ],
                ],
              ),
            ),
          if (_canManageOrg) ...[
            const SizedBox(height: Space.lg),
            PrimaryButton(
              label: 'add_practitioner'.tr,
              icon: Icons.person_add_rounded,
              onPressed: _add,
            ),
          ],
        ],
      ],
    );
  }
}

class _PractitionerRow extends StatelessWidget {
  const _PractitionerRow({required this.practitioner, required this.onTap});

  final Practitioner practitioner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if ((practitioner.specialty ?? '').isNotEmpty) practitioner.specialty!,
      if ((practitioner.title ?? '').isNotEmpty) practitioner.title!,
      if (practitioner.consultationFeeMinor != null)
        formatMoney(practitioner.consultationFeeMinor!),
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AvatarBadge(initials: practitioner.initials, size: 46),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    practitioner.fullName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: ClinicColors.ink,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: Space.sm),
                  _StatusChip(status: practitioner.status),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            const Padding(
              padding: EdgeInsets.only(top: Space.sm),
              child: Icon(
                Icons.chevron_right_rounded,
                color: ClinicColors.slate,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, icon, color, soft) = switch (status) {
      'on_leave' => (
          'status_on_leave'.tr,
          Icons.event_busy_rounded,
          ClinicColors.amber,
          ClinicColors.amberSoft,
        ),
      'inactive' => (
          'status_inactive'.tr,
          Icons.person_off_rounded,
          ClinicColors.slate,
          ClinicColors.surface,
        ),
      _ => (
          'active'.tr,
          Icons.check_circle_rounded,
          ClinicColors.green,
          ClinicColors.greenSoft,
        ),
    };
    return StatusChip(label: label, icon: icon, color: color, soft: soft);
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

class _ReadOnlyNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_rounded, size: 18, color: ClinicColors.slate),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            'practitioner_read_only'.tr,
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

class _PermissionState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return StateView(
      icon: Icons.lock_rounded,
      title: 'practitioners'.tr,
      message: 'practitioner_no_access'.tr,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ClinicColors.ink,
            ),
          ),
        ),
        if (actionLabel != null)
          Flexible(
            child: TextButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                actionLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

/// Clean expiry state: expired red, within 90 days amber, valid
/// green, no date slate.
class _ExpiryChip extends StatelessWidget {
  const _ExpiryChip({required this.status});
  final CredentialExpiry status;

  @override
  Widget build(BuildContext context) {
    final (label, icon, color, soft) = switch (status) {
      CredentialExpiry.expired => (
          'expiry_expired'.tr,
          Icons.error_rounded,
          ClinicColors.red,
          ClinicColors.redSoft,
        ),
      CredentialExpiry.expiringSoon => (
          'expiry_soon'.tr,
          Icons.schedule_rounded,
          ClinicColors.amber,
          ClinicColors.amberSoft,
        ),
      CredentialExpiry.valid => (
          'expiry_valid'.tr,
          Icons.check_circle_rounded,
          ClinicColors.green,
          ClinicColors.greenSoft,
        ),
      CredentialExpiry.none => (
          'no_expiry'.tr,
          Icons.event_note_rounded,
          ClinicColors.slate,
          ClinicColors.surface,
        ),
    };
    return StatusChip(label: label, icon: icon, color: color, soft: soft);
  }
}

/// One practitioner: profile, credentials, assignment, weekly time,
/// leave and capacity. Actions appear only with facility.manage;
/// everyone else
/// with patients.read sees the same facts read-only.
class PractitionerDetailScreen extends StatefulWidget {
  const PractitionerDetailScreen({super.key, required this.practitionerId});

  final String practitionerId;

  @override
  State<PractitionerDetailScreen> createState() =>
      _PractitionerDetailScreenState();
}

class _PractitionerDetailScreenState extends State<PractitionerDetailScreen> {
  Practitioner? _practitioner;
  List<FacilityUnitOption> _departments = const [];
  List<FacilityUnitOption> _rooms = const [];
  bool _loading = true;
  bool _failed = false;
  bool _permissionDenied = false;
  bool _busy = false;

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  List<Facility> get _facilities =>
      _live ? _data.session.facilities : DemoPractitioners.facilities;

  bool get _canManageOrg => _live
      ? (_data.session.user?.hasPermission('facility.manage') ?? false)
      : _shell.role.value == ClinicRole.administrator;

  bool _canManageFacility(String facilityId) => _live
      ? (_data.session.user
              ?.hasPermission('facility.manage', facilityId: facilityId) ??
          false)
      : _shell.role.value == ClinicRole.administrator;

  List<Facility> get _manageableFacilities =>
      _facilities.where((f) => _canManageFacility(f.id)).toList();

  String _facilityName(String? id) {
    if (id == null) return 'all_facilities'.tr;
    for (final f in _facilities) {
      if (f.id == id) return f.name;
    }
    return 'facility'.tr;
  }

  String _unitName(List<FacilityUnitOption> units, String? id) {
    if (id == null) return '';
    for (final u in units) {
      if (u.id == id) return u.name;
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _permissionDenied = false;
    });
    try {
      if (_live) {
        final results = await Future.wait([
          _data.repositories.practitionerDetail(widget.practitionerId),
          _data.repositories.practitionerFacilityUnits(),
        ]);
        if (!mounted) return;
        final units = results[1] as ({
          List<FacilityUnitOption> departments,
          List<FacilityUnitOption> rooms
        });
        setState(() {
          _practitioner = results[0] as Practitioner;
          _departments = units.departments;
          _rooms = units.rooms;
          _loading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _practitioner =
              DemoPractitioners.instance.detail(widget.practitionerId);
          _departments = DemoPractitioners.departments;
          _rooms = DemoPractitioners.rooms;
          _loading = false;
          _failed = _practitioner == null;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionDenied = e.statusCode == 403;
        _failed = e.statusCode != 403;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      showClinicSnack('saved'.tr);
      await _load();
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } catch (_) {
      showClinicSnack('could_not_load_practitioners'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('delete_confirm'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('delete'.tr),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _edit() async {
    final current = _practitioner;
    if (current == null) return;
    final saved = await Get.to<Practitioner>(
      () => PractitionerFormScreen(existing: current),
    );
    if (saved != null && mounted) {
      showClinicSnack('practitioner_saved'.tr);
      await _load();
    }
  }

  Future<void> _sheet(Widget child) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => child,
    );
    if (saved == true && mounted) {
      showClinicSnack('saved'.tr);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final practitioner = _practitioner;
    return ClinicPage(
      title: 'practitioners'.tr,
      subtitle: _live ? 'practitioners_sub'.tr : 'demo_practitioners_sub'.tr,
      children: [
        if (_permissionDenied)
          _PermissionState()
        else if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Space.xxl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed || practitioner == null)
          StateView(
            icon: Icons.cloud_off_rounded,
            title: 'could_not_load_practitioners'.tr,
            message: 'offline'.tr,
            actionLabel: 'retry'.tr,
            onAction: _load,
          )
        else ...[
          if (!_live) ...[
            const _DemoChip(),
            const SizedBox(height: Space.md),
          ],
          if (!_canManageOrg && _manageableFacilities.isEmpty) ...[
            _ReadOnlyNote(),
            const SizedBox(height: Space.md),
          ],
          _profile(practitioner),
          const SizedBox(height: Space.xl),
          _credentials(practitioner),
          const SizedBox(height: Space.xl),
          _assignments(practitioner),
          const SizedBox(height: Space.xl),
          _availability(practitioner),
          const SizedBox(height: Space.xl),
          _exceptions(practitioner),
          const SizedBox(height: Space.xl),
          _capacity(practitioner),
        ],
      ],
    );
  }

  Widget _profile(Practitioner p) {
    final rows = <(IconData, String)>[
      if ((p.specialty ?? '').isNotEmpty)
        (Icons.medical_services_rounded, p.specialty!),
      if ((p.title ?? '').isNotEmpty) (Icons.school_rounded, p.title!),
      if ((p.registrationNumber ?? '').isNotEmpty)
        (Icons.badge_rounded, p.registrationNumber!),
      if ((p.phone ?? '').isNotEmpty) (Icons.phone_rounded, p.phone!),
      if ((p.email ?? '').isNotEmpty) (Icons.mail_rounded, p.email!),
      if (p.consultationFeeMinor != null)
        (
          Icons.payments_rounded,
          formatMoney(p.consultationFeeMinor!),
        ),
    ];
    return _FlatBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AvatarBadge(initials: p.initials, size: 46),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ClinicColors.ink,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    _StatusChip(status: p.status),
                  ],
                ),
              ),
            ],
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Row(
                  children: [
                    Icon(row.$1, size: 18, color: ClinicColors.tealDark),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        row.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: ClinicColors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (_canManageOrg) ...[
            const SizedBox(height: Space.sm),
            OutlinedButton.icon(
              onPressed: _busy ? null : _edit,
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: Text('edit_practitioner'.tr),
            ),
          ],
        ],
      ),
    );
  }

  Widget _credentials(Practitioner p) {
    // Sorted so the most urgent expiry is first; no-expiry last.
    final sorted = [...p.credentials]..sort((a, b) {
        final ae = a.expiresOn, be = b.expiresOn;
        if (ae == null && be == null) return 0;
        if (ae == null) return 1;
        if (be == null) return -1;
        return ae.compareTo(be);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'credentials'.tr,
          // Credential writes need org-wide facility.manage (the
          // routes carry no facility id), same as profile edits.
          actionLabel: _canManageOrg ? 'add_credential'.tr : null,
          onAction: () => _sheet(
            _CredentialSheet(
              practitionerId: p.id,
              existingCredentials: p.credentials,
              live: _live,
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        _FlatBox(
          padding: EdgeInsets.zero,
          child: sorted.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: _EmptyLine('no_credentials'.tr),
                )
              : Column(
                  children: [
                    for (var i = 0; i < sorted.length; i++) ...[
                      _credentialRow(p, sorted[i]),
                      if (i < sorted.length - 1) const Divider(indent: 56),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _credentialRow(Practitioner p, PractitionerCredential credential) {
    final muted = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.md,
        Space.sm,
        Space.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.badge_rounded,
              color: ClinicColors.tealDark,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'credential_type_${credential.credentialType}'.tr,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ClinicColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    credential.credentialNumber,
                    if ((credential.issuingAuthority ?? '').isNotEmpty)
                      credential.issuingAuthority!,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
                if (credential.issuedOn != null || credential.expiresOn != null)
                  Text(
                    [
                      if (credential.issuedOn != null)
                        '${'issued_on'.tr} ${credential.issuedOn}',
                      if (credential.expiresOn != null)
                        '${'expires_on'.tr} ${credential.expiresOn}',
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.xs,
                  children: [
                    _ExpiryChip(
                      status: credentialExpiryStatus(credential.expiresOn),
                    ),
                    StatusChip(
                      label: credential.verified
                          ? 'verified'.tr
                          : 'not_verified'.tr,
                      icon: credential.verified
                          ? Icons.verified_rounded
                          : Icons.help_outline_rounded,
                      color: credential.verified
                          ? ClinicColors.tealDark
                          : ClinicColors.slate,
                      soft: credential.verified
                          ? ClinicColors.tealSoft
                          : ClinicColors.surface,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_canManageOrg) ...[
            IconButton(
              tooltip: 'edit_credential'.tr,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_rounded),
              onPressed: _busy
                  ? null
                  : () => _sheet(
                        _CredentialSheet(
                          practitionerId: p.id,
                          existingCredentials: p.credentials,
                          live: _live,
                          existing: credential,
                        ),
                      ),
            ),
            IconButton(
              tooltip: 'delete'.tr,
              visualDensity: VisualDensity.compact,
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: ClinicColors.red,
              ),
              onPressed: _busy
                  ? null
                  : () async {
                      if (!await _confirmDelete()) return;
                      await _run(() async {
                        if (_live) {
                          await _data.repositories.deletePractitionerCredential(
                            p.id,
                            credential.id,
                          );
                        } else {
                          DemoPractitioners.instance.deleteCredential(
                            p.id,
                            credential.id,
                          );
                        }
                      });
                    },
            ),
          ],
        ],
      ),
    );
  }

  Widget _assignments(Practitioner p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'facility_assignment'.tr,
          actionLabel:
              _manageableFacilities.isEmpty ? null : 'add_assignment'.tr,
          onAction: () => _sheet(
            _AssignmentSheet(
              practitionerId: p.id,
              facilities: _manageableFacilities,
              departments: _departments,
              rooms: _rooms,
              live: _live,
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        _FlatBox(
          padding: EdgeInsets.zero,
          child: p.assignments.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: _EmptyLine('no_assignment'.tr),
                )
              : Column(
                  children: [
                    for (var i = 0; i < p.assignments.length; i++) ...[
                      ListTile(
                        minTileHeight: 64,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Space.lg,
                          vertical: Space.xs,
                        ),
                        leading: const Icon(
                          Icons.apartment_rounded,
                          color: ClinicColors.tealDark,
                        ),
                        title: Text(
                          _facilityName(p.assignments[i].facilityId),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ClinicColors.ink,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                _unitName(
                                  _departments,
                                  p.assignments[i].departmentId,
                                ),
                                _unitName(_rooms, p.assignments[i].roomId),
                              ].where((e) => e.isNotEmpty).join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (p.assignments[i].isPrimary) ...[
                              const SizedBox(height: Space.xs),
                              StatusChip(
                                label: 'primary'.tr,
                                icon: Icons.star_rounded,
                                color: ClinicColors.tealDark,
                                soft: ClinicColors.tealSoft,
                              ),
                            ],
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_canManageOrg)
                              IconButton(
                                tooltip: 'delete'.tr,
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: ClinicColors.red,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        if (!await _confirmDelete()) return;
                                        await _run(() async {
                                          if (_live) {
                                            await _data.repositories
                                                .deletePractitionerAssignment(
                                              p.id,
                                              p.assignments[i].id,
                                            );
                                          } else {
                                            DemoPractitioners.instance
                                                .deleteAssignment(
                                              p.id,
                                              p.assignments[i].id,
                                            );
                                          }
                                        });
                                      },
                              ),
                          ],
                        ),
                      ),
                      if (i < p.assignments.length - 1)
                        const Divider(indent: 56),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _availability(Practitioner p) {
    final sorted = [...p.availability]..sort((a, b) {
        final day = practitionerWeekOrder
            .indexOf(a.dayOfWeek)
            .compareTo(practitionerWeekOrder.indexOf(b.dayOfWeek));
        return day != 0 ? day : a.startsAt.compareTo(b.startsAt);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'weekly_availability'.tr,
          actionLabel:
              _manageableFacilities.isEmpty ? null : 'add_availability'.tr,
          onAction: () => _sheet(
            _AvailabilitySheet(
              practitionerId: p.id,
              facilities: _manageableFacilities,
              live: _live,
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        _FlatBox(
          padding: EdgeInsets.zero,
          child: sorted.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: _EmptyLine('no_availability'.tr),
                )
              : Column(
                  children: [
                    for (var i = 0; i < sorted.length; i++) ...[
                      ListTile(
                        minTileHeight: 64,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Space.lg,
                          vertical: Space.xs,
                        ),
                        title: Text(
                          '${practitionerDayKey(sorted[i].dayOfWeek).tr} · '
                          '${practitionerTimeLabel(sorted[i].startsAt)}–'
                          '${practitionerTimeLabel(sorted[i].endsAt)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ClinicColors.ink,
                          ),
                        ),
                        subtitle: Text(
                          [
                            _facilityName(sorted[i].facilityId),
                            '${sorted[i].slotMinutes} ${'min_short'.tr}',
                            if (sorted[i].maxPatients != null)
                              '${'max_patients'.tr}: ${sorted[i].maxPatients}',
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: _canManageOrg
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'edit_availability'.tr,
                                    icon: const Icon(Icons.edit_rounded),
                                    onPressed: _busy
                                        ? null
                                        : () => _sheet(
                                              _AvailabilitySheet(
                                                practitionerId: p.id,
                                                facilities: _facilities,
                                                live: _live,
                                                existing: sorted[i],
                                              ),
                                            ),
                                  ),
                                  IconButton(
                                    tooltip: 'delete'.tr,
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      color: ClinicColors.red,
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            if (!await _confirmDelete()) {
                                              return;
                                            }
                                            await _run(() async {
                                              if (_live) {
                                                await _data.repositories
                                                    .deletePractitionerAvailability(
                                                  p.id,
                                                  sorted[i].id,
                                                );
                                              } else {
                                                DemoPractitioners.instance
                                                    .deleteAvailability(
                                                  p.id,
                                                  sorted[i].id,
                                                );
                                              }
                                            });
                                          },
                                  ),
                                ],
                              )
                            : null,
                      ),
                      if (i < sorted.length - 1) const Divider(indent: 16),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _exceptions(Practitioner p) {
    final sorted = [...p.exceptions]
      ..sort((a, b) => a.startsOn.compareTo(b.startsOn));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'leave_exceptions'.tr,
          actionLabel: _canManageOrg ? 'add_exception'.tr : null,
          onAction: () => _sheet(
            _ExceptionSheet(
              practitionerId: p.id,
              facilities: _facilities,
              live: _live,
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        _FlatBox(
          padding: EdgeInsets.zero,
          child: sorted.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: _EmptyLine('no_exceptions'.tr),
                )
              : Column(
                  children: [
                    for (var i = 0; i < sorted.length; i++) ...[
                      ListTile(
                        minTileHeight: 64,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Space.lg,
                          vertical: Space.xs,
                        ),
                        leading: const Icon(
                          Icons.event_busy_rounded,
                          color: ClinicColors.amber,
                        ),
                        title: Text(
                          '${'kind_${sorted[i].kind}'.tr} · '
                          '${sorted[i].startsOn}'
                          '${sorted[i].endsOn == sorted[i].startsOn ? '' : ' → ${sorted[i].endsOn}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ClinicColors.ink,
                          ),
                        ),
                        subtitle: Text(
                          [
                            _facilityName(sorted[i].facilityId),
                            if (sorted[i].isWholeDay)
                              'whole_day'.tr
                            else
                              '${practitionerTimeLabel(sorted[i].startsAt!)}–'
                                  '${practitionerTimeLabel(sorted[i].endsAt!)}',
                            if ((sorted[i].reason ?? '').isNotEmpty)
                              sorted[i].reason!,
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: _canManageOrg
                            ? IconButton(
                                tooltip: 'delete'.tr,
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: ClinicColors.red,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        if (!await _confirmDelete()) return;
                                        await _run(() async {
                                          if (_live) {
                                            await _data.repositories
                                                .deletePractitionerException(
                                              p.id,
                                              sorted[i].id,
                                            );
                                          } else {
                                            DemoPractitioners.instance
                                                .deleteException(
                                              p.id,
                                              sorted[i].id,
                                            );
                                          }
                                        });
                                      },
                              )
                            : null,
                      ),
                      if (i < sorted.length - 1) const Divider(indent: 56),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _capacity(Practitioner p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'capacity_rules'.tr,
          actionLabel: _canManageOrg ? 'set_capacity'.tr : null,
          onAction: () => _sheet(
            _CapacitySheet(
              practitionerId: p.id,
              facilities: _facilities,
              live: _live,
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        _FlatBox(
          padding: EdgeInsets.zero,
          child: p.capacityRules.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: _EmptyLine('no_capacity'.tr),
                )
              : Column(
                  children: [
                    for (var i = 0; i < p.capacityRules.length; i++) ...[
                      ListTile(
                        minTileHeight: 64,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Space.lg,
                          vertical: Space.xs,
                        ),
                        leading: const Icon(
                          Icons.groups_rounded,
                          color: ClinicColors.tealDark,
                        ),
                        title: Text(
                          _facilityName(p.capacityRules[i].facilityId),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ClinicColors.ink,
                          ),
                        ),
                        subtitle: Text(
                          [
                            if (p.capacityRules[i].maxPerSession != null)
                              '${'max_per_session'.tr}: '
                                  '${p.capacityRules[i].maxPerSession}',
                            if (p.capacityRules[i].maxPerDay != null)
                              '${'max_per_day'.tr}: '
                                  '${p.capacityRules[i].maxPerDay}',
                            if (p.capacityRules[i].effectiveFrom != null)
                              '${p.capacityRules[i].effectiveFrom} → '
                                  '${p.capacityRules[i].effectiveTo ?? ''}',
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (i < p.capacityRules.length - 1)
                        const Divider(indent: 56),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

/// Add / edit practitioner. Returns the saved practitioner.
class PractitionerFormScreen extends StatefulWidget {
  const PractitionerFormScreen({super.key, this.existing});

  final Practitioner? existing;

  @override
  State<PractitionerFormScreen> createState() => _PractitionerFormScreenState();
}

class _PractitionerFormScreenState extends State<PractitionerFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.fullName);
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _specialty =
      TextEditingController(text: widget.existing?.specialty);
  late final _registration =
      TextEditingController(text: widget.existing?.registrationNumber);
  late final _phone = TextEditingController(text: widget.existing?.phone);
  late final _email = TextEditingController(text: widget.existing?.email);
  late final _fee = TextEditingController(
    text: widget.existing?.consultationFeeMinor == null
        ? ''
        : '${widget.existing!.consultationFeeMinor! ~/ 100}',
  );
  late String _status = widget.existing?.status ?? 'active';
  bool _saving = false;

  ClinicData get _data => Get.find<ClinicData>();
  bool get _live => _data.isLive;
  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    for (final c in [
      _name,
      _title,
      _specialty,
      _registration,
      _phone,
      _email,
      _fee,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _feeMinor {
    final text = _fee.text.trim();
    if (text.isEmpty) return null;
    final taka = double.tryParse(text);
    if (taka == null || taka < 0) return null;
    return (taka * 100).round();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    setState(() => _saving = true);
    try {
      final Practitioner saved;
      if (_live) {
        saved = _isEdit
            ? await _data.repositories.updatePractitioner(
                widget.existing!.id,
                version: widget.existing!.version,
                fullName: _name.text,
                title: _title.text,
                specialty: _specialty.text,
                registrationNumber: _registration.text,
                phone: _phone.text,
                email: _email.text,
                consultationFeeMinor: _feeMinor,
                status: _status,
              )
            : await _data.repositories.createPractitioner(
                fullName: _name.text,
                title: _title.text,
                specialty: _specialty.text,
                registrationNumber: _registration.text,
                phone: _phone.text,
                email: _email.text,
                consultationFeeMinor: _feeMinor,
              );
      } else if (_isEdit) {
        saved = DemoPractitioners.instance.update(
              widget.existing!.id,
              fullName: _name.text,
              title: _title.text,
              specialty: _specialty.text,
              registrationNumber: _registration.text,
              phone: _phone.text,
              email: _email.text,
              consultationFeeMinor: _feeMinor,
              status: _status,
            ) ??
            widget.existing!;
      } else {
        saved = DemoPractitioners.instance.create(
          fullName: _name.text,
          title: _title.text,
          specialty: _specialty.text,
          registrationNumber: _registration.text,
          phone: _phone.text,
          email: _email.text,
          consultationFeeMinor: _feeMinor,
        );
      }
      if (mounted) Get.back<Practitioner>(result: saved);
    } on ApiException catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: _isEdit ? 'edit_practitioner'.tr : 'add_practitioner'.tr,
      subtitle: _live ? 'practitioners_sub'.tr : 'demo_practitioners_sub'.tr,
      children: [
        if (!_live) ...[
          const _DemoChip(),
          const SizedBox(height: Space.md),
        ],
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'full_name'.tr),
                validator: (v) =>
                    (v ?? '').trim().length < 2 ? 'name_too_short'.tr : null,
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _specialty,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'specialty'.tr),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _title,
                decoration: InputDecoration(labelText: 'title_degrees'.tr),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _registration,
                decoration:
                    InputDecoration(labelText: 'registration_number'.tr),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: 'phone'.tr),
                validator: (v) {
                  final text = (v ?? '').trim();
                  return text.isNotEmpty && text.length < 5
                      ? 'phone_too_short'.tr
                      : null;
                },
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: 'email'.tr),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.isEmpty) return null;
                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)
                      ? null
                      : 'email_invalid'.tr;
                },
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _fee,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(labelText: 'consultation_fee'.tr),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.isEmpty) return null;
                  final taka = double.tryParse(text);
                  return taka == null || taka < 0 ? 'fee_invalid'.tr : null;
                },
              ),
              if (_isEdit) ...[
                const SizedBox(height: Space.md),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: InputDecoration(labelText: 'status'.tr),
                  items: [
                    DropdownMenuItem(
                      value: 'active',
                      child: Text('status_active'.tr),
                    ),
                    DropdownMenuItem(
                      value: 'on_leave',
                      child: Text('status_on_leave'.tr),
                    ),
                    DropdownMenuItem(
                      value: 'inactive',
                      child: Text('status_inactive'.tr),
                    ),
                  ],
                  onChanged: (v) => setState(() => _status = v ?? _status),
                ),
              ],
              const SizedBox(height: Space.lg),
              PrimaryButton(
                label: _saving ? 'checking'.tr : 'save'.tr,
                icon: Icons.check_rounded,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shared bottom-sheet shell for the small editors: title, fields,
/// one save button. Returns true when saved.
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.title,
    required this.children,
    required this.onSave,
    required this.saving,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final bool saving;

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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: ClinicColors.ink,
              ),
            ),
            const SizedBox(height: Space.lg),
            ...children,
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

Future<void> _saveSheet(
  BuildContext context,
  void Function(bool) setSaving,
  Future<void> Function() action,
) async {
  setSaving(true);
  try {
    await action();
    if (context.mounted) Navigator.pop(context, true);
  } on ApiException catch (e) {
    showClinicSnack(e.message);
  } finally {
    if (context.mounted) setSaving(false);
  }
}

/// Add / edit one credential. Same fields both ways; the backend
/// PATCH is a full replace, so clearing an optional field clears it.
class _CredentialSheet extends StatefulWidget {
  const _CredentialSheet({
    required this.practitionerId,
    required this.existingCredentials,
    required this.live,
    this.existing,
  });

  final String practitionerId;

  /// For the duplicate type+number check (server 409 is the guard;
  /// this just explains it before saving, demo included).
  final List<PractitionerCredential> existingCredentials;
  final bool live;
  final PractitionerCredential? existing;

  @override
  State<_CredentialSheet> createState() => _CredentialSheetState();
}

class _CredentialSheetState extends State<_CredentialSheet> {
  late String _type =
      widget.existing?.credentialType ?? practitionerCredentialTypes.first;
  late final _number =
      TextEditingController(text: widget.existing?.credentialNumber ?? '');
  late final _authority =
      TextEditingController(text: widget.existing?.issuingAuthority ?? '');
  late DateTime? _issuedOn = _parse(widget.existing?.issuedOn);
  late DateTime? _expiresOn = _parse(widget.existing?.expiresOn);
  late bool _verified = widget.existing?.verified ?? false;
  String? _error;
  bool _saving = false;

  static DateTime? _parse(String? value) =>
      value == null ? null : DateTime.tryParse(value);

  @override
  void dispose() {
    _number.dispose();
    _authority.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final number = _number.text.trim();
    if (number.isEmpty) {
      setState(() => _error = 'credential_number_required'.tr);
      return;
    }
    if (_issuedOn != null &&
        _expiresOn != null &&
        !_expiresOn!.isAfter(_issuedOn!)) {
      setState(() => _error = 'expiry_before_issue'.tr);
      return;
    }
    final duplicate = widget.existingCredentials.any(
      (c) =>
          c.id != widget.existing?.id &&
          c.credentialType == _type &&
          c.credentialNumber.trim().toLowerCase() == number.toLowerCase(),
    );
    if (duplicate) {
      setState(() => _error = 'credential_duplicate'.tr);
      return;
    }
    setState(() => _error = null);
    final issuedOn =
        _issuedOn == null ? null : practitionerDateOnly(_issuedOn!);
    final expiresOn =
        _expiresOn == null ? null : practitionerDateOnly(_expiresOn!);
    await _saveSheet(
      context,
      (v) => setState(() => _saving = v),
      () async {
        if (widget.live) {
          final repos = Get.find<ClinicData>().repositories;
          if (widget.existing == null) {
            await repos.addPractitionerCredential(
              widget.practitionerId,
              credentialType: _type,
              credentialNumber: number,
              issuingAuthority: _authority.text,
              issuedOn: issuedOn,
              expiresOn: expiresOn,
              verified: _verified,
            );
          } else {
            await repos.updatePractitionerCredential(
              widget.practitionerId,
              widget.existing!.id,
              credentialType: _type,
              credentialNumber: number,
              issuingAuthority: _authority.text,
              issuedOn: issuedOn,
              expiresOn: expiresOn,
              verified: _verified,
            );
          }
        } else if (widget.existing == null) {
          DemoPractitioners.instance.addCredential(
            widget.practitionerId,
            credentialType: _type,
            credentialNumber: number,
            issuingAuthority: _authority.text,
            issuedOn: issuedOn,
            expiresOn: expiresOn,
            verified: _verified,
          );
        } else {
          DemoPractitioners.instance.updateCredential(
            widget.practitionerId,
            widget.existing!.id,
            credentialType: _type,
            credentialNumber: number,
            issuingAuthority: _authority.text,
            issuedOn: issuedOn,
            expiresOn: expiresOn,
            verified: _verified,
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title:
          widget.existing == null ? 'add_credential'.tr : 'edit_credential'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _type,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'credential_type'.tr),
          items: [
            for (final type in practitionerCredentialTypes)
              DropdownMenuItem(
                value: type,
                child: Text(
                  'credential_type_$type'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _type = v ?? _type),
        ),
        const SizedBox(height: Space.md),
        TextField(
          controller: _number,
          decoration: InputDecoration(labelText: 'credential_number'.tr),
        ),
        const SizedBox(height: Space.md),
        TextField(
          controller: _authority,
          decoration: InputDecoration(labelText: 'issuing_authority'.tr),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: _DateField(
                label: 'issued_on'.tr,
                date: _issuedOn,
                clearable: true,
                firstYearOffset: -50,
                lastYearOffset: 20,
                onChanged: (d) => setState(() => _issuedOn = d),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: _DateField(
                label: 'expires_on'.tr,
                date: _expiresOn,
                clearable: true,
                firstYearOffset: -50,
                lastYearOffset: 20,
                onChanged: (d) => setState(() => _expiresOn = d),
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('verified'.tr),
          value: _verified,
          onChanged: (v) => setState(() => _verified = v),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            _error!,
            style: const TextStyle(
              color: ClinicColors.red,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

class _AssignmentSheet extends StatefulWidget {
  const _AssignmentSheet({
    required this.practitionerId,
    required this.facilities,
    required this.departments,
    required this.rooms,
    required this.live,
  });

  final String practitionerId;
  final List<Facility> facilities;
  final List<FacilityUnitOption> departments;
  final List<FacilityUnitOption> rooms;
  final bool live;

  @override
  State<_AssignmentSheet> createState() => _AssignmentSheetState();
}

class _AssignmentSheetState extends State<_AssignmentSheet> {
  late String _facilityId = widget.facilities.first.id;
  String? _departmentId;
  String? _roomId;
  bool _primary = false;
  bool _saving = false;

  List<FacilityUnitOption> get _departments =>
      widget.departments.where((d) => d.facilityId == _facilityId).toList();

  List<FacilityUnitOption> get _rooms => widget.rooms
      .where(
        (r) =>
            r.facilityId == _facilityId &&
            (_departmentId == null ||
                r.departmentId == null ||
                r.departmentId == _departmentId),
      )
      .toList();

  Future<void> _save() => _saveSheet(
        context,
        (v) => setState(() => _saving = v),
        () async {
          if (widget.live) {
            await Get.find<ClinicData>().repositories.addPractitionerAssignment(
                  widget.practitionerId,
                  facilityId: _facilityId,
                  departmentId: _departmentId,
                  roomId: _roomId,
                  isPrimary: _primary,
                );
          } else {
            DemoPractitioners.instance.addAssignment(
              widget.practitionerId,
              facilityId: _facilityId,
              departmentId: _departmentId,
              roomId: _roomId,
              isPrimary: _primary,
            );
          }
        },
      );

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'add_assignment'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _facilityId,
          decoration: InputDecoration(labelText: 'facility'.tr),
          items: [
            for (final f in widget.facilities)
              DropdownMenuItem(value: f.id, child: Text(f.name)),
          ],
          onChanged: (v) => setState(() {
            _facilityId = v ?? _facilityId;
            _departmentId = null;
            _roomId = null;
          }),
        ),
        const SizedBox(height: Space.md),
        DropdownButtonFormField<String?>(
          key: ValueKey('dept-$_facilityId'),
          initialValue: _departmentId,
          decoration: InputDecoration(labelText: 'department'.tr),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text('none'.tr)),
            for (final d in _departments)
              DropdownMenuItem<String?>(value: d.id, child: Text(d.name)),
          ],
          onChanged: (v) => setState(() {
            _departmentId = v;
            _roomId = null;
          }),
        ),
        const SizedBox(height: Space.md),
        DropdownButtonFormField<String?>(
          key: ValueKey('room-$_facilityId-$_departmentId'),
          initialValue: _roomId,
          decoration: InputDecoration(labelText: 'room'.tr),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text('none'.tr)),
            for (final r in _rooms)
              DropdownMenuItem<String?>(value: r.id, child: Text(r.name)),
          ],
          onChanged: (v) => setState(() => _roomId = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('primary'.tr),
          value: _primary,
          onChanged: (v) => setState(() => _primary = v),
        ),
      ],
    );
  }
}

TimeOfDay _parseTime(String hhmm) {
  final parts = hhmm.split(':');
  return TimeOfDay(
    hour: int.tryParse(parts.first) ?? 10,
    minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
  );
}

String _formatTime(TimeOfDay time) => '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.time,
    required this.onChanged,
  });

  final String label;
  final TimeOfDay time;
  final ValueChanged<TimeOfDay> onChanged;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: time,
        );
        if (picked != null) onChanged(picked);
      },
      icon: const Icon(Icons.schedule_rounded, size: 18),
      label: Text(
        '$label ${practitionerTimeLabel(_formatTime(time))}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onChanged,
    this.clearable = false,
    this.firstYearOffset = -1,
    this.lastYearOffset = 3,
  });

  final String label;
  final DateTime? date;
  final ValueChanged<DateTime?> onChanged;
  final bool clearable;

  /// Picker range relative to this year. Credentials pass a wide
  /// range (issued long ago, expires far ahead); leave/exceptions
  /// keep the narrow default.
  final int firstYearOffset;
  final int lastYearOffset;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final first = DateTime(now.year + firstYearOffset);
              final last = DateTime(now.year + lastYearOffset, 12, 31);
              var initial = date ?? now;
              if (initial.isBefore(first)) initial = first;
              if (initial.isAfter(last)) initial = last;
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: first,
                lastDate: last,
              );
              if (picked != null) onChanged(picked);
            },
            icon: const Icon(Icons.calendar_month_rounded, size: 18),
            label: Text(
              date == null ? label : '$label ${practitionerDateOnly(date!)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (clearable && date != null)
          IconButton(
            tooltip: 'clear'.tr,
            icon: const Icon(Icons.close_rounded),
            onPressed: () => onChanged(null),
          ),
      ],
    );
  }
}

class _AvailabilitySheet extends StatefulWidget {
  const _AvailabilitySheet({
    required this.practitionerId,
    required this.facilities,
    required this.live,
    this.existing,
  });

  final String practitionerId;
  final List<Facility> facilities;
  final bool live;
  final PractitionerAvailability? existing;

  @override
  State<_AvailabilitySheet> createState() => _AvailabilitySheetState();
}

class _AvailabilitySheetState extends State<_AvailabilitySheet> {
  late String _facilityId =
      widget.existing?.facilityId ?? widget.facilities.first.id;
  late int _day = widget.existing?.dayOfWeek ?? 6;
  late TimeOfDay _starts = _parseTime(widget.existing?.startsAt ?? '10:00');
  late TimeOfDay _ends = _parseTime(widget.existing?.endsAt ?? '13:00');
  late final _slot = TextEditingController(
    text: '${widget.existing?.slotMinutes ?? 15}',
  );
  late final _max = TextEditingController(
    text: widget.existing?.maxPatients?.toString() ?? '',
  );
  String? _error;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _slot.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final slot = int.tryParse(_slot.text.trim());
    final maxText = _max.text.trim();
    final max = maxText.isEmpty ? null : int.tryParse(maxText);
    if (_formatTime(_ends).compareTo(_formatTime(_starts)) <= 0) {
      setState(() => _error = 'end_after_start'.tr);
      return;
    }
    if (slot == null ||
        slot < 5 ||
        slot > 240 ||
        (maxText.isNotEmpty && (max == null || max < 1))) {
      setState(() => _error = 'number_invalid'.tr);
      return;
    }
    setState(() => _error = null);
    await _saveSheet(
      context,
      (v) => setState(() => _saving = v),
      () async {
        if (widget.live) {
          final repos = Get.find<ClinicData>().repositories;
          if (_isEdit) {
            await repos.updatePractitionerAvailability(
              widget.practitionerId,
              widget.existing!.id,
              startsAt: _formatTime(_starts),
              endsAt: _formatTime(_ends),
              slotMinutes: slot,
              maxPatients: max,
            );
          } else {
            await repos.addPractitionerAvailability(
              widget.practitionerId,
              facilityId: _facilityId,
              dayOfWeek: _day,
              startsAt: _formatTime(_starts),
              endsAt: _formatTime(_ends),
              slotMinutes: slot,
              maxPatients: max,
            );
          }
        } else if (_isEdit) {
          DemoPractitioners.instance.updateAvailability(
            widget.practitionerId,
            widget.existing!.id,
            startsAt: _formatTime(_starts),
            endsAt: _formatTime(_ends),
            slotMinutes: slot,
            maxPatients: max,
          );
        } else {
          DemoPractitioners.instance.addAvailability(
            widget.practitionerId,
            facilityId: _facilityId,
            dayOfWeek: _day,
            startsAt: _formatTime(_starts),
            endsAt: _formatTime(_ends),
            slotMinutes: slot,
            maxPatients: max,
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: _isEdit ? 'edit_availability'.tr : 'add_availability'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        if (_isEdit) ...[
          Text(
            'availability_fixed_note'.tr,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: Space.md),
        ],
        DropdownButtonFormField<String>(
          initialValue: _facilityId,
          decoration: InputDecoration(labelText: 'facility'.tr),
          items: [
            for (final f in widget.facilities)
              DropdownMenuItem(value: f.id, child: Text(f.name)),
          ],
          onChanged: _isEdit
              ? null
              : (v) => setState(() => _facilityId = v ?? _facilityId),
        ),
        const SizedBox(height: Space.md),
        DropdownButtonFormField<int>(
          initialValue: _day,
          decoration: InputDecoration(labelText: 'day'.tr),
          items: [
            for (final day in practitionerWeekOrder)
              DropdownMenuItem(
                value: day,
                child: Text(practitionerDayKey(day).tr),
              ),
          ],
          onChanged: _isEdit ? null : (v) => setState(() => _day = v ?? _day),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: _TimeField(
                label: 'starts'.tr,
                time: _starts,
                onChanged: (t) => setState(() => _starts = t),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: _TimeField(
                label: 'ends'.tr,
                time: _ends,
                onChanged: (t) => setState(() => _ends = t),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _slot,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: 'slot_minutes'.tr),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: TextField(
                controller: _max,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: 'max_patients'.tr),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            _error!,
            style: const TextStyle(
              color: ClinicColors.red,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

class _ExceptionSheet extends StatefulWidget {
  const _ExceptionSheet({
    required this.practitionerId,
    required this.facilities,
    required this.live,
  });

  final String practitionerId;
  final List<Facility> facilities;
  final bool live;

  @override
  State<_ExceptionSheet> createState() => _ExceptionSheetState();
}

class _ExceptionSheetState extends State<_ExceptionSheet> {
  String _kind = 'leave';
  String? _facilityId;
  DateTime _startsOn = DateTime.now();
  DateTime _endsOn = DateTime.now();
  bool _wholeDay = true;
  TimeOfDay _starts = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay _ends = const TimeOfDay(hour: 13, minute: 0);
  final _reason = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_endsOn.isBefore(_startsOn)) {
      setState(() => _error = 'end_date_after_start'.tr);
      return;
    }
    if (!_wholeDay && _formatTime(_ends).compareTo(_formatTime(_starts)) <= 0) {
      setState(() => _error = 'end_after_start'.tr);
      return;
    }
    setState(() => _error = null);
    await _saveSheet(
      context,
      (v) => setState(() => _saving = v),
      () async {
        if (widget.live) {
          await Get.find<ClinicData>().repositories.addPractitionerException(
                widget.practitionerId,
                facilityId: _facilityId,
                kind: _kind,
                startsOn: practitionerDateOnly(_startsOn),
                endsOn: practitionerDateOnly(_endsOn),
                startsAt: _wholeDay ? null : _formatTime(_starts),
                endsAt: _wholeDay ? null : _formatTime(_ends),
                reason: _reason.text,
              );
        } else {
          DemoPractitioners.instance.addException(
            widget.practitionerId,
            facilityId: _facilityId,
            kind: _kind,
            startsOn: practitionerDateOnly(_startsOn),
            endsOn: practitionerDateOnly(_endsOn),
            startsAt: _wholeDay ? null : _formatTime(_starts),
            endsAt: _wholeDay ? null : _formatTime(_ends),
            reason: _reason.text,
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'add_exception'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _kind,
          decoration: InputDecoration(labelText: 'exception_kind'.tr),
          items: [
            for (final kind in [
              'leave',
              'holiday',
              'exception',
              'extra_session',
            ])
              DropdownMenuItem(value: kind, child: Text('kind_$kind'.tr)),
          ],
          onChanged: (v) => setState(() => _kind = v ?? _kind),
        ),
        const SizedBox(height: Space.md),
        DropdownButtonFormField<String?>(
          initialValue: _facilityId,
          decoration: InputDecoration(labelText: 'facility'.tr),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text('all_facilities'.tr),
            ),
            for (final f in widget.facilities)
              DropdownMenuItem<String?>(value: f.id, child: Text(f.name)),
          ],
          onChanged: (v) => setState(() => _facilityId = v),
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: _DateField(
                label: 'from_date'.tr,
                date: _startsOn,
                onChanged: (d) => setState(() {
                  if (d != null) _startsOn = d;
                  if (_endsOn.isBefore(_startsOn)) _endsOn = _startsOn;
                }),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: _DateField(
                label: 'to_date'.tr,
                date: _endsOn,
                onChanged: (d) => setState(() {
                  if (d != null) _endsOn = d;
                }),
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('whole_day'.tr),
          value: _wholeDay,
          onChanged: (v) => setState(() => _wholeDay = v),
        ),
        if (!_wholeDay) ...[
          Row(
            children: [
              Expanded(
                child: _TimeField(
                  label: 'starts'.tr,
                  time: _starts,
                  onChanged: (t) => setState(() => _starts = t),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: _TimeField(
                  label: 'ends'.tr,
                  time: _ends,
                  onChanged: (t) => setState(() => _ends = t),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
        ],
        TextField(
          controller: _reason,
          decoration: InputDecoration(labelText: 'reason_optional'.tr),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            _error!,
            style: const TextStyle(
              color: ClinicColors.red,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}

class _CapacitySheet extends StatefulWidget {
  const _CapacitySheet({
    required this.practitionerId,
    required this.facilities,
    required this.live,
  });

  final String practitionerId;
  final List<Facility> facilities;
  final bool live;

  @override
  State<_CapacitySheet> createState() => _CapacitySheetState();
}

class _CapacitySheetState extends State<_CapacitySheet> {
  String? _facilityId;
  final _perSession = TextEditingController();
  final _perDay = TextEditingController();
  DateTime? _from;
  DateTime? _to;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _perSession.dispose();
    _perDay.dispose();
    super.dispose();
  }

  int? _parse(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : int.tryParse(text);
  }

  Future<void> _save() async {
    final perSession = _parse(_perSession);
    final perDay = _parse(_perDay);
    final invalid = (_perSession.text.trim().isNotEmpty &&
            (perSession == null || perSession < 1)) ||
        (_perDay.text.trim().isNotEmpty && (perDay == null || perDay < 1));
    if (invalid) {
      setState(() => _error = 'number_invalid'.tr);
      return;
    }
    if (_from != null && _to != null && _to!.isBefore(_from!)) {
      setState(() => _error = 'end_date_after_start'.tr);
      return;
    }
    setState(() => _error = null);
    await _saveSheet(
      context,
      (v) => setState(() => _saving = v),
      () async {
        if (widget.live) {
          await Get.find<ClinicData>().repositories.setPractitionerCapacityRule(
                widget.practitionerId,
                facilityId: _facilityId,
                maxPerSession: perSession,
                maxPerDay: perDay,
                effectiveFrom:
                    _from == null ? null : practitionerDateOnly(_from!),
                effectiveTo: _to == null ? null : practitionerDateOnly(_to!),
              );
        } else {
          DemoPractitioners.instance.setCapacityRule(
            widget.practitionerId,
            facilityId: _facilityId,
            maxPerSession: perSession,
            maxPerDay: perDay,
            effectiveFrom: _from == null ? null : practitionerDateOnly(_from!),
            effectiveTo: _to == null ? null : practitionerDateOnly(_to!),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'set_capacity'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        DropdownButtonFormField<String?>(
          initialValue: _facilityId,
          decoration: InputDecoration(labelText: 'facility'.tr),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text('all_facilities'.tr),
            ),
            for (final f in widget.facilities)
              DropdownMenuItem<String?>(value: f.id, child: Text(f.name)),
          ],
          onChanged: (v) => setState(() => _facilityId = v),
        ),
        const SizedBox(height: Space.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _perSession,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: 'max_per_session'.tr),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: TextField(
                controller: _perDay,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: 'max_per_day'.tr),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        _DateField(
          label: 'effective_from'.tr,
          date: _from,
          clearable: true,
          onChanged: (d) => setState(() => _from = d),
        ),
        const SizedBox(height: Space.sm),
        _DateField(
          label: 'effective_to'.tr,
          date: _to,
          clearable: true,
          onChanged: (d) => setState(() => _to = d),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            _error!,
            style: const TextStyle(
              color: ClinicColors.red,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}
