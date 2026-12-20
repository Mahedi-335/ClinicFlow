import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../../core/api/clinicflow_api_client.dart';
import '../../core/models/facility_models.dart';
import '../../core/repositories/facility_repository.dart';
import '../../core/session/clinic_data.dart';
import '../../core/session/session.dart' show Facility;
import '../../core/widgets/widgets.dart';
import '../shell/shell_controller.dart';

/// Departments & rooms — the one owner place is
/// More > Departments & rooms. Add, edit and delete live here only.
///
/// Permissions mirror the backend (facilities.controller,
/// `facility.manage`): reads need only an active membership, so
/// everyone sees the structure read-only; creating needs the grant
/// for the selected facility (facility-scoped is enough), while
/// editing/deleting carry no facility id and need an
/// organization-wide grant. Demo: the administrator manages
/// labelled local demo structure; other demo roles are read-only.
class DepartmentsRoomsScreen extends StatefulWidget {
  const DepartmentsRoomsScreen({super.key});

  @override
  State<DepartmentsRoomsScreen> createState() => _DepartmentsRoomsScreenState();
}

class _DepartmentsRoomsScreenState extends State<DepartmentsRoomsScreen> {
  List<ClinicDepartment> _departments = const [];
  List<ClinicRoom> _rooms = const [];
  final _busyIds = <String>{};
  String? _facilityId;
  bool _loading = true;
  bool _failed = false;

  ClinicData get _data => Get.find<ClinicData>();
  ShellController get _shell => Get.find<ShellController>();
  bool get _live => _data.isLive;

  List<Facility> get _facilities =>
      _live ? _data.session.facilities : DemoFacilityStructure.facilities;

  Facility? get _facility {
    for (final facility in _facilities) {
      if (facility.id == _facilityId) return facility;
    }
    return _facilities.isEmpty ? null : _facilities.first;
  }

  bool get _demoAdmin =>
      !_live && _shell.role.value == ClinicRole.administrator;

  /// Create: facility-scoped grant for the selected facility counts.
  bool get _canCreate => _live
      ? (_data.session.user?.hasPermission(
            'facility.manage',
            facilityId: _facility?.id,
          ) ??
          false)
      : _demoAdmin;

  /// Edit/delete: only an organization-wide grant counts.
  bool get _canEditDelete => _live
      ? (_data.session.user?.hasPermission('facility.manage') ?? false)
      : _demoAdmin;

  bool get _hasAnyManage => _live
      ? (_data.session.user?.roles
              .any((r) => r.permissions.contains('facility.manage')) ??
          false)
      : _demoAdmin;

  /// The one permission note for the current state, if any.
  String? get _noteKey {
    if (_canEditDelete) return null;
    if (!_hasAnyManage) return 'dept_read_only';
    return _canCreate ? 'dept_add_only_note' : 'dept_other_facility_note';
  }

  List<ClinicRoom> _roomsOf(String departmentId) => [
        for (final room in _rooms)
          if (room.departmentId == departmentId) room,
      ];

  /// Rooms with no department, plus rooms whose department was
  /// deleted (the backend keeps the room, see facility_models).
  List<ClinicRoom> get _otherRooms {
    final known = {for (final d in _departments) d.id};
    return [
      for (final room in _rooms)
        if (room.departmentId == null || !known.contains(room.departmentId))
          room,
    ];
  }

  @override
  void initState() {
    super.initState();
    final facilities = _facilities;
    final preferred = _live ? _data.session.facilityId : null;
    _facilityId = facilities.any((f) => f.id == preferred)
        ? preferred
        : (facilities.isEmpty ? null : facilities.first.id);
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    final facility = _facility;
    if (facility == null) {
      setState(() {
        _loading = false;
        _failed = false;
      });
      return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final List<ClinicDepartment> departments;
      final List<ClinicRoom> rooms;
      if (_live) {
        final repositories = _data.repositories;
        final results = await Future.wait([
          repositories.departmentList(facilityId: facility.id),
          repositories.roomList(facilityId: facility.id),
        ]);
        departments = results[0] as List<ClinicDepartment>;
        rooms = results[1] as List<ClinicRoom>;
      } else {
        departments = DemoFacilityStructure.instance.departments(facility.id);
        rooms = DemoFacilityStructure.instance.rooms(facility.id);
      }
      if (!mounted || _facility?.id != facility.id) return;
      setState(() {
        _departments = departments;
        _rooms = rooms;
        _loading = false;
        _failed = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (silent) {
        showClinicSnack(facilityErrorMessage(e));
      } else {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    } catch (_) {
      if (!mounted) return;
      if (silent) {
        showClinicSnack('could_not_load_departments'.tr);
      } else {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _selectFacility(String? id) {
    if (id == null || id == _facilityId) return;
    // Local to this screen: the app-wide facility (queue, booking)
    // does not change because someone browsed another branch here.
    setState(() {
      _facilityId = id;
      _departments = const [];
      _rooms = const [];
    });
    _load();
  }

  Future<void> _departmentSheet([ClinicDepartment? existing]) async {
    final facility = _facility;
    if (facility == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DepartmentSheet(
        facility: facility,
        existing: existing,
        existingCodes: {
          for (final d in _departments)
            if (d.id != existing?.id) d.code.toLowerCase(),
        },
        live: _live,
      ),
    );
    if (saved == true && mounted) {
      showClinicSnack(
        (_live
                ? (existing == null ? 'department_added' : 'department_saved')
                : (existing == null
                    ? 'demo_department_added'
                    : 'demo_department_saved'))
            .tr,
      );
      await _load(silent: true);
    }
  }

  Future<void> _roomSheet({
    ClinicRoom? existing,
    String? presetDepartmentId,
  }) async {
    final facility = _facility;
    if (facility == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RoomSheet(
        facility: facility,
        departments: _departments,
        existing: existing,
        presetDepartmentId: presetDepartmentId,
        existingCodes: {
          for (final r in _rooms)
            if (r.id != existing?.id) r.code.toLowerCase(),
        },
        live: _live,
      ),
    );
    if (saved == true && mounted) {
      showClinicSnack(
        (_live
                ? (existing == null ? 'room_added' : 'room_saved')
                : (existing == null ? 'demo_room_added' : 'demo_room_saved'))
            .tr,
      );
      await _load(silent: true);
    }
  }

  Future<bool> _confirmDelete({
    required String titleKey,
    required String bodyKey,
    required String name,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titleKey.trParams({'name': name})),
        content: Text(bodyKey.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ClinicColors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text('delete'.tr),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _deleteDepartment(ClinicDepartment department) async {
    final confirmed = await _confirmDelete(
      titleKey: 'delete_department_title',
      bodyKey: 'delete_department_body',
      name: department.name,
    );
    if (!confirmed || !mounted || _busyIds.contains(department.id)) return;
    setState(() => _busyIds.add(department.id));
    try {
      if (_live) {
        await _data.repositories.deleteDepartment(department.id);
      } else {
        DemoFacilityStructure.instance.deleteDepartment(department.id);
      }
      if (!mounted) return;
      showClinicSnack(
        (_live ? 'department_deleted' : 'demo_department_deleted').tr,
      );
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showClinicSnack(facilityErrorMessage(e));
      if (e.statusCode == 404) await _load(silent: true);
    } on StateError catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busyIds.remove(department.id));
    }
  }

  Future<void> _deleteRoom(ClinicRoom room) async {
    final confirmed = await _confirmDelete(
      titleKey: 'delete_room_title',
      bodyKey: 'delete_room_body',
      name: room.name,
    );
    if (!confirmed || !mounted || _busyIds.contains(room.id)) return;
    setState(() => _busyIds.add(room.id));
    try {
      if (_live) {
        await _data.repositories.deleteRoom(room.id);
      } else {
        DemoFacilityStructure.instance.deleteRoom(room.id);
      }
      if (!mounted) return;
      showClinicSnack((_live ? 'room_deleted' : 'demo_room_deleted').tr);
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showClinicSnack(facilityErrorMessage(e));
      if (e.statusCode == 404) await _load(silent: true);
    } on StateError catch (e) {
      showClinicSnack(e.message);
    } finally {
      if (mounted) setState(() => _busyIds.remove(room.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final facility = _facility;
    final otherRooms = _otherRooms;
    return ClinicPage(
      title: 'departments_rooms'.tr,
      subtitle: _live ? 'dept_rooms_sub'.tr : 'demo_dept_rooms_sub'.tr,
      children: [
        if (!_live) ...[
          const _DemoChip(),
          const SizedBox(height: Space.md),
        ],
        if (facility == null)
          StateView(
            icon: Icons.apartment_rounded,
            title: 'no_facility'.tr,
            message: 'no_facility_sub'.tr,
          )
        else ...[
          DropdownButtonFormField<String>(
            key: ValueKey('facility-${facility.id}'),
            initialValue: facility.id,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'facility'.tr),
            items: [
              for (final item in _facilities)
                DropdownMenuItem<String>(
                  value: item.id,
                  child: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _facilities.length > 1 ? _selectFacility : null,
          ),
          if (_noteKey != null) ...[
            const SizedBox(height: Space.md),
            _LockNote(message: _noteKey!.tr),
          ],
          const SizedBox(height: Space.lg),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            StateView(
              icon: Icons.cloud_off_rounded,
              title: 'could_not_load_departments'.tr,
              message: 'offline'.tr,
              actionLabel: 'retry'.tr,
              onAction: _load,
            )
          else ...[
            Text(
              '${_countLabel(_departments.length, 'department')} · '
              '${_countLabel(_rooms.length, 'room')}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ClinicColors.slate,
              ),
            ),
            const SizedBox(height: Space.md),
            SectionHeader(title: 'departments'.tr),
            const SizedBox(height: Space.sm),
            if (_departments.isEmpty)
              StateView(
                icon: Icons.apartment_rounded,
                title: 'no_departments'.tr,
                message: 'no_departments_sub'.tr,
              )
            else
              for (final department in _departments) ...[
                _DepartmentBox(
                  department: department,
                  rooms: _roomsOf(department.id),
                  canCreate: _canCreate,
                  canEditDelete: _canEditDelete,
                  busyIds: _busyIds,
                  onAddRoom: () =>
                      _roomSheet(presetDepartmentId: department.id),
                  onEdit: () => _departmentSheet(department),
                  onDelete: () => _deleteDepartment(department),
                  onEditRoom: (room) => _roomSheet(existing: room),
                  onDeleteRoom: _deleteRoom,
                ),
                const SizedBox(height: Space.md),
              ],
            if (otherRooms.isNotEmpty || _departments.isEmpty) ...[
              const SizedBox(height: Space.sm),
              SectionHeader(
                title: 'other_rooms'.tr,
                actionLabel: _canCreate ? 'add_room'.tr : null,
                onAction: _canCreate ? () => _roomSheet() : null,
              ),
              const SizedBox(height: Space.sm),
              if (otherRooms.isEmpty)
                Text(
                  'no_rooms'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                _FlatBox(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < otherRooms.length; i++) ...[
                        _RoomRow(
                          room: otherRooms[i],
                          canEditDelete: _canEditDelete,
                          busy: _busyIds.contains(otherRooms[i].id),
                          onEdit: () => _roomSheet(existing: otherRooms[i]),
                          onDelete: () => _deleteRoom(otherRooms[i]),
                        ),
                        if (i < otherRooms.length - 1)
                          const Divider(indent: 62),
                      ],
                    ],
                  ),
                ),
            ],
            if (_canCreate) ...[
              const SizedBox(height: Space.lg),
              PrimaryButton(
                label: 'add_department'.tr,
                icon: Icons.add_rounded,
                onPressed: () => _departmentSheet(),
              ),
            ],
          ],
        ],
      ],
    );
  }
}

String _countLabel(int count, String kind) => count == 1
    ? '${kind}_count_one'.tr
    : '${kind}_count'.trParams({'count': '$count'});

/// Clean message for backend failures here: duplicate codes (409 or
/// the database unique error behind a 500), permission and
/// not-found get plain words; anything else keeps the server text.
String facilityErrorMessage(ApiException e) {
  final message = e.message.toLowerCase();
  if (e.statusCode == 403) return 'dept_read_only'.tr;
  if (e.statusCode == 404) return 'record_not_found_reload'.tr;
  if (e.statusCode == 409 ||
      message.contains('duplicate') ||
      message.contains('unique') ||
      message.contains('already exists') ||
      message.contains('already used')) {
    return 'code_already_used'.tr;
  }
  return e.message;
}

typedef _MenuAction = (String value, String label, IconData icon);

class _ActionMenu extends StatelessWidget {
  const _ActionMenu({
    required this.tooltip,
    required this.actions,
    required this.onSelected,
  });

  final String tooltip;
  final List<_MenuAction> actions;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: tooltip,
      icon: const Icon(Icons.more_vert_rounded, color: ClinicColors.slate),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final (value, label, icon) in actions)
          PopupMenuItem<String>(
            value: value,
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: value == 'delete'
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
                      color: value == 'delete'
                          ? ClinicColors.red
                          : ClinicColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DepartmentBox extends StatelessWidget {
  const _DepartmentBox({
    required this.department,
    required this.rooms,
    required this.canCreate,
    required this.canEditDelete,
    required this.busyIds,
    required this.onAddRoom,
    required this.onEdit,
    required this.onDelete,
    required this.onEditRoom,
    required this.onDeleteRoom,
  });

  final ClinicDepartment department;
  final List<ClinicRoom> rooms;
  final bool canCreate;
  final bool canEditDelete;
  final Set<String> busyIds;
  final VoidCallback onAddRoom;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<ClinicRoom> onEditRoom;
  final ValueChanged<ClinicRoom> onDeleteRoom;

  @override
  Widget build(BuildContext context) {
    return _FlatBox(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.md,
              Space.sm,
              Space.md,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.apartment_rounded,
                  size: 22,
                  color: ClinicColors.tealDark,
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        department.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: ClinicColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (department.code.isNotEmpty) department.code,
                          _countLabel(rooms.length, 'room'),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (busyIds.contains(department.id))
                  const Padding(
                    padding: EdgeInsets.all(Space.md),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  _ActionMenu(
                    tooltip: department.name,
                    actions: [
                      if (canCreate)
                        ('add_room', 'add_room'.tr, Icons.add_rounded),
                      if (canEditDelete)
                        ('edit', 'edit'.tr, Icons.edit_rounded),
                      if (canEditDelete)
                        ('delete', 'delete'.tr, Icons.delete_outline_rounded),
                    ],
                    onSelected: (value) => switch (value) {
                      'add_room' => onAddRoom(),
                      'edit' => onEdit(),
                      _ => onDelete(),
                    },
                  ),
              ],
            ),
          ),
          const Divider(indent: Space.lg, endIndent: Space.lg),
          if (rooms.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.md,
                Space.lg,
                Space.lg,
              ),
              child: Text(
                'no_rooms_in_department'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            for (var i = 0; i < rooms.length; i++) ...[
              _RoomRow(
                room: rooms[i],
                canEditDelete: canEditDelete,
                busy: busyIds.contains(rooms[i].id),
                onEdit: () => onEditRoom(rooms[i]),
                onDelete: () => onDeleteRoom(rooms[i]),
              ),
              if (i < rooms.length - 1) const Divider(indent: 62),
            ],
          const SizedBox(height: Space.xs),
        ],
      ),
    );
  }
}

class _RoomRow extends StatelessWidget {
  const _RoomRow({
    required this.room,
    required this.canEditDelete,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
  });

  final ClinicRoom room;
  final bool canEditDelete;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.sm,
        Space.sm,
        Space.sm,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.meeting_room_rounded,
            size: 20,
            color: ClinicColors.slate,
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: ClinicColors.ink,
                  ),
                ),
                if (room.code.isNotEmpty)
                  Text(
                    room.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
          else
            _ActionMenu(
              tooltip: room.name,
              actions: [
                if (canEditDelete) ('edit', 'edit'.tr, Icons.edit_rounded),
                if (canEditDelete)
                  ('delete', 'delete'.tr, Icons.delete_outline_rounded),
              ],
              onSelected: (value) => value == 'edit' ? onEdit() : onDelete(),
            ),
        ],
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

class _FacilityLine extends StatelessWidget {
  const _FacilityLine({required this.facility});

  final Facility facility;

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
            '${'facility'.tr}: ${facility.name}',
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

class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.controller,
    required this.existingCodes,
  });

  final TextEditingController controller;

  /// Lower-cased codes already used in this facility (self excluded).
  final Set<String> existingCodes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          textCapitalization: TextCapitalization.characters,
          maxLength: 32,
          decoration: InputDecoration(
            labelText: 'code_label'.tr,
            counterText: '',
          ),
          validator: (value) {
            final code = (value ?? '').trim();
            if (code.isEmpty) return 'code_required'.tr;
            if (existingCodes.contains(code.toLowerCase())) {
              return 'code_already_used'.tr;
            }
            return null;
          },
        ),
        const SizedBox(height: Space.xs),
        Text(
          'code_hint'.tr,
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

class _DepartmentSheet extends StatefulWidget {
  const _DepartmentSheet({
    required this.facility,
    required this.existing,
    required this.existingCodes,
    required this.live,
  });

  final Facility facility;
  final ClinicDepartment? existing;
  final Set<String> existingCodes;
  final bool live;

  @override
  State<_DepartmentSheet> createState() => _DepartmentSheetState();
}

class _DepartmentSheetState extends State<_DepartmentSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _code = TextEditingController(text: widget.existing?.code);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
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
      if (widget.live) {
        final repositories = Get.find<ClinicData>().repositories;
        if (existing == null) {
          await repositories.createDepartment(
            facilityId: widget.facility.id,
            name: _name.text,
            code: _code.text,
          );
        } else {
          await repositories.updateDepartment(
            existing.id,
            name: _name.text,
            code: _code.text,
          );
        }
      } else if (existing == null) {
        DemoFacilityStructure.instance.createDepartment(
          facilityId: widget.facility.id,
          name: _name.text,
          code: _code.text,
        );
      } else {
        DemoFacilityStructure.instance.updateDepartment(
          existing.id,
          name: _name.text,
          code: _code.text,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = facilityErrorMessage(e));
    } on StateError catch (e) {
      final label = e.message.tr;
      if (mounted) {
        setState(() => _error = label == e.message ? e.message : label);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title:
          (widget.existing == null ? 'add_department' : 'edit_department').tr,
      live: widget.live,
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        _FacilityLine(facility: widget.facility),
        const SizedBox(height: Space.md),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 160,
                decoration: InputDecoration(
                  labelText: 'department_name'.tr,
                  counterText: '',
                ),
                validator: (value) => (value ?? '').trim().length < 2
                    ? 'department_name_too_short'.tr
                    : null,
              ),
              const SizedBox(height: Space.md),
              _CodeField(
                controller: _code,
                existingCodes: widget.existingCodes,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoomSheet extends StatefulWidget {
  const _RoomSheet({
    required this.facility,
    required this.departments,
    required this.existing,
    required this.presetDepartmentId,
    required this.existingCodes,
    required this.live,
  });

  final Facility facility;
  final List<ClinicDepartment> departments;
  final ClinicRoom? existing;
  final String? presetDepartmentId;
  final Set<String> existingCodes;
  final bool live;

  @override
  State<_RoomSheet> createState() => _RoomSheetState();
}

class _RoomSheetState extends State<_RoomSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _code = TextEditingController(text: widget.existing?.code);

  /// The room's department when it is still listed; a deleted
  /// department (Other rooms) reads as no department here.
  late String? _departmentId = () {
    final wanted = widget.existing?.departmentId ?? widget.presetDepartmentId;
    return widget.departments.any((d) => d.id == wanted) ? wanted : null;
  }();

  bool _saving = false;
  String? _error;

  /// Live backend cannot clear a department back to null, so a room
  /// that has one can only move to another department (see
  /// facility_repository updateRoom).
  bool get _hasDepartment => _departmentId != null && widget.existing != null;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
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
      if (widget.live) {
        final repositories = Get.find<ClinicData>().repositories;
        if (existing == null) {
          await repositories.createRoom(
            facilityId: widget.facility.id,
            name: _name.text,
            code: _code.text,
            departmentId: _departmentId,
          );
        } else {
          await repositories.updateRoom(
            existing.id,
            name: _name.text,
            code: _code.text,
            departmentId: _departmentId,
          );
        }
      } else if (existing == null) {
        DemoFacilityStructure.instance.createRoom(
          facilityId: widget.facility.id,
          name: _name.text,
          code: _code.text,
          departmentId: _departmentId,
        );
      } else {
        DemoFacilityStructure.instance.updateRoom(
          existing.id,
          name: _name.text,
          code: _code.text,
          departmentId: _departmentId,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = facilityErrorMessage(e));
    } on StateError catch (e) {
      final label = e.message.tr;
      if (mounted) {
        setState(() => _error = label == e.message ? e.message : label);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: (widget.existing == null ? 'add_room' : 'edit_room').tr,
      live: widget.live,
      saving: _saving,
      error: _error,
      onSave: _save,
      children: [
        _FacilityLine(facility: widget.facility),
        const SizedBox(height: Space.md),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 160,
                decoration: InputDecoration(
                  labelText: 'room_name'.tr,
                  counterText: '',
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'room_name_required'.tr
                    : null,
              ),
              const SizedBox(height: Space.md),
              _CodeField(
                controller: _code,
                existingCodes: widget.existingCodes,
              ),
              const SizedBox(height: Space.md),
              DropdownButtonFormField<String?>(
                key: ValueKey('department-$_departmentId'),
                initialValue: _departmentId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'department_label'.tr,
                ),
                items: [
                  if (!_hasDepartment)
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'no_department'.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  for (final department in widget.departments)
                    DropdownMenuItem<String?>(
                      value: department.id,
                      child: Text(
                        department.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _departmentId = value),
              ),
              if (_hasDepartment) ...[
                const SizedBox(height: Space.xs),
                Text(
                  'room_department_note'.tr,
                  style: const TextStyle(
                    color: ClinicColors.slate,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
