import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/staff_models.dart';
import '../../core/repositories/staff_repository.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart' show Facility;
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Staff management — the one owner place is More > Staff & roles.
/// Invite, edit roles + facility access, suspend, reactivate and
/// revoke live here only.
///
/// Permissions mirror the backend (users.controller): the routes
/// carry no facility id, so only organization-wide grants count —
/// list/invite/suspend/reactivate/revoke need `users.manage`,
/// editing roles needs `roles.manage`. Demo: the administrator
/// manages labelled local demo staff; other demo roles get the
/// same clean permission state as a live user without the grant.
/// You can never suspend or revoke yourself (backend 409); those
/// actions are hidden on your own row.
class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  List<StaffMember> _items = const [];
  final _busyIds = <String>{};
  bool _loading = true;
  bool _failed = false;
  bool _permissionDenied = false;

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  bool get _canManageUsers => _live
      ? (_data.session.user?.hasPermission('users.manage') ?? false)
      : _shell.role.value == ClinicRole.administrator;

  bool get _canEditRoles => _live
      ? (_data.session.user?.hasPermission('roles.manage') ?? false)
      : _shell.role.value == ClinicRole.administrator;

  List<Facility> get _facilities =>
      _live ? _data.session.facilities : DemoStaff.facilities;

  bool _isSelf(StaffMember member) => _live
      ? member.membershipId == _data.session.user?.membershipId ||
          member.userId == _data.session.user?.userId
      : member.membershipId == DemoStaff.selfMembershipId;

  String _facilityName(String? id) {
    if (id == null) return 'invite_all_facilities'.tr;
    for (final facility in _facilities) {
      if (facility.id == id) return facility.name;
    }
    return 'facility'.tr;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!_canManageUsers) {
      setState(() {
        _loading = false;
        _permissionDenied = true;
      });
      return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _failed = false;
        _permissionDenied = false;
      });
    }
    try {
      final items = _live
          ? await _data.repositories.staffList()
          : DemoStaff.instance.list();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _failed = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 403) {
        setState(() {
          _loading = false;
          _permissionDenied = true;
        });
      } else if (silent) {
        showClinicSnack('could_not_load_staff'.tr);
      } else {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    } catch (_) {
      if (!mounted) return;
      if (silent) {
        showClinicSnack('could_not_load_staff'.tr);
      } else {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _invite() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _InviteSheet(facilities: _facilities, live: _live),
    );
    if (saved == true && mounted) {
      showClinicSnack(
        _live ? 'invitation_sent'.tr : 'demo_invitation_added'.tr,
      );
      await _load(silent: true);
    }
  }

  Future<void> _editRoles(StaffMember member) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditRolesSheet(
        member: member,
        facilities: _facilities,
        live: _live,
      ),
    );
    if (saved == true && mounted) {
      showClinicSnack('roles_saved'.tr);
      await _load(silent: true);
    }
  }

  Future<bool> _confirm({
    required String titleKey,
    required String bodyKey,
    required String actionKey,
    required StaffMember member,
    required bool destructive,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titleKey.trParams({'name': member.displayName})),
        content: Text(bodyKey.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: ClinicColors.red,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(actionKey.tr),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _setStatus(StaffMember member, String action) async {
    final (titleKey, bodyKey, actionKey, status, snackKey, destructive) =
        switch (action) {
      'suspend' => (
          'suspend_title',
          'suspend_body',
          'suspend',
          'suspended',
          'staff_suspended',
          true,
        ),
      'revoke' => (
          'revoke_title',
          'revoke_body',
          'revoke',
          'revoked',
          'staff_revoked',
          true,
        ),
      _ => (
          'reactivate_title',
          'reactivate_body',
          'reactivate',
          'active',
          'staff_reactivated',
          false,
        ),
    };
    final confirmed = await _confirm(
      titleKey: titleKey,
      bodyKey: bodyKey,
      actionKey: actionKey,
      member: member,
      destructive: destructive,
    );
    if (!confirmed || !mounted || _busyIds.contains(member.membershipId)) {
      return;
    }
    setState(() => _busyIds.add(member.membershipId));
    try {
      if (_live) {
        final repositories = _data.repositories;
        await switch (action) {
          'suspend' => repositories.suspendStaff(member.membershipId),
          'revoke' => repositories.revokeStaff(member.membershipId),
          _ => repositories.reactivateStaff(member.membershipId),
        };
      } else {
        DemoStaff.instance.setStatus(member.membershipId, status);
      }
      if (!mounted) return;
      showClinicSnack(snackKey.tr);
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 403) {
        setState(() => _permissionDenied = true);
      } else {
        showClinicSnack(e.message);
      }
    } on StateError catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busyIds.remove(member.membershipId));
    }
  }

  void _onAction(StaffMember member, String action) {
    switch (action) {
      case 'edit_roles':
        _editRoles(member);
      case 'suspend' || 'reactivate' || 'revoke':
        _setStatus(member, action);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClinicPage(
      title: 'staff_roles'.tr,
      subtitle: _live ? 'staff_sub'.tr : 'demo_staff_sub'.tr,
      children: [
        if (_permissionDenied)
          StateView(
            icon: Icons.lock_rounded,
            title: 'staff_roles'.tr,
            message: 'staff_no_access'.tr,
          )
        else ...[
          if (!_live) ...[
            const _DemoChip(),
            const SizedBox(height: Space.md),
          ],
          if (_canManageUsers && !_canEditRoles) ...[
            const _LockNote(),
            const SizedBox(height: Space.md),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            StateView(
              icon: Icons.cloud_off_rounded,
              title: 'could_not_load_staff'.tr,
              message: 'offline'.tr,
              actionLabel: 'retry'.tr,
              onAction: _load,
            )
          else if (_items.isEmpty)
            StateView(
              icon: Icons.groups_rounded,
              title: 'no_staff'.tr,
              message: 'no_staff_sub'.tr,
            )
          else ...[
            Text(
              '${_items.length} ${'team_members'.tr}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ClinicColors.slate,
              ),
            ),
            const SizedBox(height: Space.sm),
            _FlatBox(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < _items.length; i++) ...[
                    _StaffRow(
                      member: _items[i],
                      isSelf: _isSelf(_items[i]),
                      canEditRoles: _canEditRoles,
                      busy: _busyIds.contains(_items[i].membershipId),
                      facilityName: _facilityName,
                      onAction: (action) => _onAction(_items[i], action),
                    ),
                    if (i < _items.length - 1) const Divider(indent: 78),
                  ],
                ],
              ),
            ),
          ],
          if (!_loading && !_failed) ...[
            const SizedBox(height: Space.lg),
            PrimaryButton(
              label: 'invite_staff'.tr,
              icon: Icons.person_add_rounded,
              onPressed: _invite,
            ),
          ],
        ],
      ],
    );
  }
}

class _StaffRow extends StatelessWidget {
  const _StaffRow({
    required this.member,
    required this.isSelf,
    required this.canEditRoles,
    required this.busy,
    required this.facilityName,
    required this.onAction,
  });

  final StaffMember member;
  final bool isSelf;
  final bool canEditRoles;
  final bool busy;
  final String Function(String?) facilityName;
  final ValueChanged<String> onAction;

  /// Actions for this row. Self suspend/revoke never appear (the
  /// backend refuses them); a revoked member can only come back
  /// through reactivate, an invited one has nothing to suspend.
  List<(String, String, IconData)> get _actions => [
        if (canEditRoles && !member.isRevoked)
          ('edit_roles', 'edit_roles'.tr, Icons.admin_panel_settings_rounded),
        if (!isSelf && member.isActive)
          ('suspend', 'suspend'.tr, Icons.pause_circle_rounded),
        if (!isSelf && (member.isSuspended || member.isRevoked))
          ('reactivate', 'reactivate'.tr, Icons.play_circle_rounded),
        if (!isSelf && !member.isRevoked)
          ('revoke', 'revoke'.tr, Icons.block_rounded),
      ];

  @override
  Widget build(BuildContext context) {
    final actions = _actions;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.lg,
        vertical: Space.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AvatarBadge(initials: member.initials, size: 46),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: ClinicColors.ink,
                        ),
                      ),
                    ),
                    if (isSelf) ...[
                      const SizedBox(width: Space.sm),
                      StatusChip(
                        label: 'you'.tr,
                        icon: Icons.person_rounded,
                        color: ClinicColors.blue,
                        soft: ClinicColors.blueSoft,
                      ),
                    ],
                  ],
                ),
                if (member.email.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    member.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  member.roles.isEmpty
                      ? 'none'.tr
                      : member.roles
                          .map(
                            (r) =>
                                '${staffRoleLabel(r.role)} · ${facilityName(r.facilityId)}',
                          )
                          .join('\n'),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Space.sm),
                _StatusChip(status: member.status),
                if (isSelf) ...[
                  const SizedBox(height: Space.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.lock_rounded,
                        size: 15,
                        color: ClinicColors.slate,
                      ),
                      const SizedBox(width: Space.xs),
                      Expanded(
                        child: Text(
                          'self_blocked'.tr,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: ClinicColors.slate,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(Space.md),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (actions.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: member.displayName,
              icon: const Icon(
                Icons.more_vert_rounded,
                color: ClinicColors.slate,
              ),
              onSelected: onAction,
              itemBuilder: (context) => [
                for (final (value, label, icon) in actions)
                  PopupMenuItem<String>(
                    value: value,
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          size: 20,
                          color: value == 'revoke'
                              ? ClinicColors.red
                              : ClinicColors.tealDark,
                        ),
                        const SizedBox(width: Space.md),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: value == 'revoke'
                                  ? ClinicColors.red
                                  : ClinicColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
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
      'invited' => (
          'status_invited'.tr,
          Icons.mail_rounded,
          ClinicColors.blue,
          ClinicColors.blueSoft,
        ),
      'suspended' => (
          'status_suspended'.tr,
          Icons.pause_circle_rounded,
          ClinicColors.amber,
          ClinicColors.amberSoft,
        ),
      'revoked' => (
          'status_revoked'.tr,
          Icons.block_rounded,
          ClinicColors.red,
          ClinicColors.redSoft,
        ),
      _ => (
          'status_active'.tr,
          Icons.check_circle_rounded,
          ClinicColors.green,
          ClinicColors.greenSoft,
        ),
    };
    return StatusChip(label: label, icon: icon, color: color, soft: soft);
  }
}

/// Translated role label; unknown backend codes stay readable.
String staffRoleLabel(String role) {
  final key = staffRoleKey(role);
  final label = key.tr;
  if (label != key) return label;
  return role
      .split('_')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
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
  const _LockNote();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_rounded, size: 18, color: ClinicColors.slate),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            'staff_roles_locked'.tr,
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

/// The one facility-access dropdown, shared by invite and edit
/// roles so both always offer the same choices in the same order:
/// all facilities first, then each branch. Null = all facilities.
class _FacilityDropdown extends StatelessWidget {
  const _FacilityDropdown({
    required this.facilities,
    required this.value,
    required this.onChanged,
  });

  final List<Facility> facilities;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final known = value == null || facilities.any((f) => f.id == value);
    return DropdownButtonFormField<String?>(
      key: ValueKey('facility-$value'),
      initialValue: known ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: 'invite_facility'.tr),
      items: [
        DropdownMenuItem<String?>(
          value: null,
          child: Text(
            'invite_all_facilities'.tr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        for (final facility in facilities)
          DropdownMenuItem<String?>(
            value: facility.id,
            child: Text(
              facility.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

class _RoleDropdown extends StatelessWidget {
  const _RoleDropdown({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      key: ValueKey('role-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: 'role_label'.tr),
      items: [
        for (final role in staffAssignableRoles)
          DropdownMenuItem<String>(
            value: role,
            child: Text(
              staffRoleLabel(role),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    );
  }
}

/// Shared bottom-sheet shell: title, fields, one save button.
/// Returns true when saved.
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.title,
    required this.saveLabel,
    required this.children,
    required this.onSave,
    required this.saving,
  });

  final String title;
  final String saveLabel;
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
              maxLines: 2,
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
              label: saving ? 'checking'.tr : saveLabel,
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
  } on StateError catch (e) {
    final label = e.message.tr;
    showClinicSnack(label == e.message ? e.message : label);
  } finally {
    if (context.mounted) setSaving(false);
  }
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.facilities, required this.live});

  final List<Facility> facilities;
  final bool live;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  String _role = 'receptionist';
  String? _facilityId;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _saving) return;
    await _saveSheet(
      context,
      (value) => setState(() => _saving = value),
      () async {
        if (widget.live) {
          await Get.find<ClinicData>().repositories.inviteStaff(
                email: _email.text,
                displayName: _name.text,
                role: _role,
                facilityId: _facilityId,
              );
        } else {
          DemoStaff.instance.invite(
            email: _email.text,
            displayName: _name.text,
            role: _role,
            facilityId: _facilityId,
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'invite_staff'.tr,
      saveLabel: 'send_invitation'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        if (!widget.live) ...[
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
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: 'email'.tr),
                validator: (v) {
                  final text = (v ?? '').trim();
                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)
                      ? null
                      : 'email_invalid'.tr;
                },
              ),
              const SizedBox(height: Space.md),
              _RoleDropdown(
                value: _role,
                onChanged: (value) => setState(() => _role = value),
              ),
              const SizedBox(height: Space.md),
              _FacilityDropdown(
                facilities: widget.facilities,
                value: _facilityId,
                onChanged: (value) => setState(() => _facilityId = value),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'invite_facility_hint'.tr,
                style: const TextStyle(
                  color: ClinicColors.slate,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Edit one member's role assignments. Locked assignments (owner,
/// patient, unknown codes) are shown read-only and sent back
/// unchanged, so saving can never silently drop them.
class _EditRolesSheet extends StatefulWidget {
  const _EditRolesSheet({
    required this.member,
    required this.facilities,
    required this.live,
  });

  final StaffMember member;
  final List<Facility> facilities;
  final bool live;

  @override
  State<_EditRolesSheet> createState() => _EditRolesSheetState();
}

class _EditRolesSheetState extends State<_EditRolesSheet> {
  late final List<StaffRoleAssignment> _locked = [
    for (final role in widget.member.roles)
      if (!role.isAssignable) role,
  ];
  late List<StaffRoleAssignment> _editable = [
    for (final role in widget.member.roles)
      if (role.isAssignable) role,
  ];
  bool _saving = false;

  String _facilityName(String? id) {
    if (id == null) return 'invite_all_facilities'.tr;
    for (final facility in widget.facilities) {
      if (facility.id == id) return facility.name;
    }
    return 'facility'.tr;
  }

  Future<void> _save() async {
    if (_saving) return;
    final assignments = [..._locked, ..._editable];
    if (assignments.isEmpty) {
      showClinicSnack('roles_empty'.tr);
      return;
    }
    if (assignments.toSet().length != assignments.length) {
      showClinicSnack('roles_duplicate'.tr);
      return;
    }
    await _saveSheet(
      context,
      (value) => setState(() => _saving = value),
      () async {
        if (widget.live) {
          await Get.find<ClinicData>()
              .repositories
              .assignStaffRoles(widget.member.membershipId, assignments);
        } else {
          DemoStaff.instance
              .assignRoles(widget.member.membershipId, assignments);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: 'edit_roles'.tr,
      saveLabel: 'save'.tr,
      saving: _saving,
      onSave: _save,
      children: [
        Text(
          widget.member.displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: ClinicColors.ink,
          ),
        ),
        if (widget.member.email.isNotEmpty)
          Text(
            widget.member.email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: Space.md),
        for (final role in _locked) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.lock_rounded,
                size: 18,
                color: ClinicColors.slate,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  '${staffRoleLabel(role.role)} · '
                  '${_facilityName(role.facilityId)}\n'
                  '${'role_locked_note'.tr}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ClinicColors.slate,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
        ],
        for (var i = 0; i < _editable.length; i++) ...[
          _FlatBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${'role_label'.tr} ${i + 1}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: ClinicColors.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'remove_role'.tr,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: ClinicColors.red,
                      ),
                      onPressed: _saving
                          ? null
                          : () => setState(
                                () => _editable = [..._editable]..removeAt(i),
                              ),
                    ),
                  ],
                ),
                _RoleDropdown(
                  value: _editable[i].role,
                  onChanged: (value) => setState(
                    () => _editable = [..._editable]..[i] = StaffRoleAssignment(
                        role: value,
                        facilityId: _editable[i].facilityId,
                      ),
                  ),
                ),
                const SizedBox(height: Space.md),
                _FacilityDropdown(
                  facilities: widget.facilities,
                  value: _editable[i].facilityId,
                  onChanged: (value) => setState(
                    () => _editable = [..._editable]..[i] = StaffRoleAssignment(
                        role: _editable[i].role,
                        facilityId: value,
                      ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
        ],
        OutlinedButton.icon(
          onPressed: _saving
              ? null
              : () => setState(
                    () => _editable = [
                      ..._editable,
                      const StaffRoleAssignment(role: 'receptionist'),
                    ],
                  ),
          icon: const Icon(Icons.add_rounded),
          label: Text(
            'add_role'.tr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: Space.sm),
        Text(
          'invite_facility_hint'.tr,
          style: const TextStyle(
            color: ClinicColors.slate,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}
