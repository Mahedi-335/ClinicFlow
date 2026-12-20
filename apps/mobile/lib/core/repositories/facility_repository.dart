import '../api/clinicflow_api_client.dart';
import '../models/facility_models.dart';
import '../session/session.dart' show Facility;
import 'api_repositories.dart';

/// Departments & rooms API (services/api facilities.controller).
///
/// Permission shape, mirrored by the UI (`facility.manage`):
/// - Reads (`GET /departments`, `GET /rooms`) need only an active
///   membership, optionally filtered with `?facilityId=`.
/// - Create carries `facilityId` in the body, so a facility-scoped
///   grant works for its own facility (org-wide works everywhere).
/// - Edit/delete (`PATCH`/`DELETE /departments/:id`, `/rooms/:id`)
///   carry no facility id, so only an organization-wide grant
///   satisfies them — a facility-scoped grant cannot edit/delete.
/// Codes are unique per facility; a duplicate surfaces from the
/// backend as a conflict/database error, mapped cleanly in the UI.
/// The older untyped `departments()`/`rooms()` on [ApiRepositories]
/// stay for the practitioner assignment editor.
extension FacilityRepositories on ApiRepositories {
  Future<List<ClinicDepartment>> departmentList({String? facilityId}) async => [
        for (final department in asMapList(
          await client.getJson(
            ApiPaths.departments,
            query: facilityId == null ? null : {'facilityId': facilityId},
          ),
        ))
          departmentFromJson(department),
      ];

  Future<ClinicDepartment> createDepartment({
    required String facilityId,
    required String name,
    required String code,
  }) async =>
      departmentFromJson(
        asMap(
          await client.postJson(
            ApiPaths.departments,
            body: {
              'facilityId': facilityId,
              'name': name.trim(),
              'code': code.trim(),
            },
          ),
        ),
      );

  /// Name/code only: the backend patch has no facilityId, so a
  /// department cannot move to another facility.
  Future<ClinicDepartment> updateDepartment(
    String id, {
    required String name,
    required String code,
  }) async =>
      departmentFromJson(
        asMap(
          await client.patchJson(
            '${ApiPaths.departments}/$id',
            body: {'name': name.trim(), 'code': code.trim()},
          ),
        ),
      );

  Future<void> deleteDepartment(String id) async {
    await client.deleteJson('${ApiPaths.departments}/$id');
  }

  Future<List<ClinicRoom>> roomList({String? facilityId}) async => [
        for (final room in asMapList(
          await client.getJson(
            ApiPaths.rooms,
            query: facilityId == null ? null : {'facilityId': facilityId},
          ),
        ))
          roomFromJson(room),
      ];

  Future<ClinicRoom> createRoom({
    required String facilityId,
    required String name,
    required String code,
    String? departmentId,
  }) async =>
      roomFromJson(
        asMap(
          await client.postJson(
            ApiPaths.rooms,
            body: {
              'facilityId': facilityId,
              'departmentId': departmentId,
              'name': name.trim(),
              'code': code.trim(),
            },
          ),
        ),
      );

  /// Name/code/department only (no facility move). Note: the live
  /// backend cannot clear a room's department back to null
  /// (COALESCE in pg-store updateRoom), so the UI only offers
  /// "No department" for rooms that do not have one yet.
  Future<ClinicRoom> updateRoom(
    String id, {
    required String name,
    required String code,
    String? departmentId,
  }) async =>
      roomFromJson(
        asMap(
          await client.patchJson(
            '${ApiPaths.rooms}/$id',
            body: {
              'name': name.trim(),
              'code': code.trim(),
              'departmentId': departmentId,
            },
          ),
        ),
      );

  Future<void> deleteRoom(String id) async {
    await client.deleteJson('${ApiPaths.rooms}/$id');
  }
}

ClinicDepartment departmentFromJson(Map<String, dynamic> json) =>
    ClinicDepartment(
      id: '${json['id'] ?? ''}',
      facilityId: '${json['facilityId'] ?? ''}',
      name: '${json['name'] ?? 'Department'}',
      code: '${json['code'] ?? ''}',
    );

ClinicRoom roomFromJson(Map<String, dynamic> json) => ClinicRoom(
      id: '${json['id'] ?? ''}',
      facilityId: '${json['facilityId'] ?? ''}',
      name: '${json['name'] ?? 'Room'}',
      code: '${json['code'] ?? ''}',
      departmentId: json['departmentId']?.toString(),
    );

/// Demo departments & rooms: clearly labelled demo data, local
/// mutations only, nothing leaves the device. Mirrors the live
/// shapes and rules (code unique per facility, deleting a
/// department keeps its rooms) so the same screen renders both
/// paths. Facility/department/room ids match the practitioner
/// demo seed, so demo assignments point at real demo units.
class DemoFacilityStructure {
  DemoFacilityStructure._();
  static final instance = DemoFacilityStructure._();

  static const facilities = [
    Facility(id: 'demo-fac-main', name: 'Main Chamber'),
    Facility(id: 'demo-fac-north', name: 'North Branch'),
  ];

  List<ClinicDepartment> _departments = _seedDepartments();
  List<ClinicRoom> _rooms = _seedRooms();
  var _nextId = 100;

  static List<ClinicDepartment> _seedDepartments() => [
        const ClinicDepartment(
          id: 'demo-dept-medicine',
          facilityId: 'demo-fac-main',
          name: 'Medicine',
          code: 'MED',
        ),
        const ClinicDepartment(
          id: 'demo-dept-paeds',
          facilityId: 'demo-fac-main',
          name: 'Paediatrics',
          code: 'PAED',
        ),
        const ClinicDepartment(
          id: 'demo-dept-diagnostics',
          facilityId: 'demo-fac-main',
          name: 'Diagnostics',
          code: 'LAB',
        ),
        const ClinicDepartment(
          id: 'demo-dept-reception',
          facilityId: 'demo-fac-main',
          name: 'Reception',
          code: 'REC',
        ),
        const ClinicDepartment(
          id: 'demo-dept-cardio',
          facilityId: 'demo-fac-north',
          name: 'Cardiology',
          code: 'CARD',
        ),
      ];

  static List<ClinicRoom> _seedRooms() => [
        const ClinicRoom(
          id: 'demo-room-3',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-medicine',
          name: 'Room 3',
          code: 'R3',
        ),
        const ClinicRoom(
          id: 'demo-room-4',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-medicine',
          name: 'Room 4',
          code: 'R4',
        ),
        const ClinicRoom(
          id: 'demo-room-5',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-paeds',
          name: 'Room 5',
          code: 'R5',
        ),
        const ClinicRoom(
          id: 'demo-room-lab1',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-diagnostics',
          name: 'Lab 1',
          code: 'LAB1',
        ),
        const ClinicRoom(
          id: 'demo-room-front',
          facilityId: 'demo-fac-main',
          departmentId: 'demo-dept-reception',
          name: 'Front desk',
          code: 'FD',
        ),
        const ClinicRoom(
          id: 'demo-room-waiting',
          facilityId: 'demo-fac-main',
          name: 'Waiting area',
          code: 'WAIT',
        ),
        const ClinicRoom(
          id: 'demo-room-n1',
          facilityId: 'demo-fac-north',
          departmentId: 'demo-dept-cardio',
          name: 'Room N1',
          code: 'N1',
        ),
      ];

  /// Test/screenshot isolation: back to the seeded structure.
  void reset() {
    _departments = _seedDepartments();
    _rooms = _seedRooms();
    _nextId = 100;
  }

  List<ClinicDepartment> departments(String facilityId) => [
        for (final d in _departments)
          if (d.facilityId == facilityId) d,
      ];

  List<ClinicRoom> rooms(String facilityId) => [
        for (final r in _rooms)
          if (r.facilityId == facilityId) r,
      ];

  void _checkCode(
    String facilityId,
    String code, {
    required bool department,
    String? exceptId,
  }) {
    final normalized = code.trim().toLowerCase();
    final taken = department
        ? _departments.any(
            (d) =>
                d.facilityId == facilityId &&
                d.id != exceptId &&
                d.code.toLowerCase() == normalized,
          )
        : _rooms.any(
            (r) =>
                r.facilityId == facilityId &&
                r.id != exceptId &&
                r.code.toLowerCase() == normalized,
          );
    if (taken) throw StateError('code_already_used');
  }

  ClinicDepartment createDepartment({
    required String facilityId,
    required String name,
    required String code,
  }) {
    _checkCode(facilityId, code, department: true);
    final department = ClinicDepartment(
      id: 'demo-dept-${_nextId++}',
      facilityId: facilityId,
      name: name.trim(),
      code: code.trim(),
    );
    _departments = [..._departments, department];
    return department;
  }

  ClinicDepartment updateDepartment(
    String id, {
    required String name,
    required String code,
  }) {
    final index = _departments.indexWhere((d) => d.id == id);
    if (index < 0) throw StateError('department not found');
    _checkCode(
      _departments[index].facilityId,
      code,
      department: true,
      exceptId: id,
    );
    _departments = [..._departments]..[index] = _departments[index].copyWith(
        name: name.trim(),
        code: code.trim(),
      );
    return _departments[index];
  }

  /// Mirrors the backend: rooms keep their (now dangling)
  /// departmentId and show under "Other rooms".
  void deleteDepartment(String id) {
    if (!_departments.any((d) => d.id == id)) {
      throw StateError('department not found');
    }
    _departments = [
      for (final d in _departments)
        if (d.id != id) d,
    ];
  }

  ClinicRoom createRoom({
    required String facilityId,
    required String name,
    required String code,
    String? departmentId,
  }) {
    _checkCode(facilityId, code, department: false);
    final room = ClinicRoom(
      id: 'demo-room-${_nextId++}',
      facilityId: facilityId,
      name: name.trim(),
      code: code.trim(),
      departmentId: departmentId,
    );
    _rooms = [..._rooms, room];
    return room;
  }

  ClinicRoom updateRoom(
    String id, {
    required String name,
    required String code,
    String? departmentId,
  }) {
    final index = _rooms.indexWhere((r) => r.id == id);
    if (index < 0) throw StateError('room not found');
    _checkCode(
      _rooms[index].facilityId,
      code,
      department: false,
      exceptId: id,
    );
    _rooms = [..._rooms]..[index] = _rooms[index].copyWith(
        name: name.trim(),
        code: code.trim(),
        departmentId: departmentId,
        clearDepartment: departmentId == null,
      );
    return _rooms[index];
  }

  void deleteRoom(String id) {
    if (!_rooms.any((r) => r.id == id)) {
      throw StateError('room not found');
    }
    _rooms = [
      for (final r in _rooms)
        if (r.id != id) r,
    ];
  }
}
