/// Department / room models mirroring the backend shapes in
/// services/api/src/facilities/facilities.controller.ts
/// (DepartmentRecord / RoomRecord in auth/store.ts).
///
/// A department belongs to one facility. A room belongs to one
/// facility and optionally to a department in it; deleting a
/// department does not delete its rooms (backend soft-deletes the
/// department only), so a room can also point at a department that
/// no longer lists — the UI groups those under "Other rooms".
library;

class ClinicDepartment {
  const ClinicDepartment({
    required this.id,
    required this.facilityId,
    required this.name,
    required this.code,
  });

  final String id;
  final String facilityId;
  final String name;

  /// Short code, unique per facility (backend unique constraint).
  final String code;

  ClinicDepartment copyWith({String? name, String? code}) => ClinicDepartment(
        id: id,
        facilityId: facilityId,
        name: name ?? this.name,
        code: code ?? this.code,
      );

  @override
  bool operator ==(Object other) =>
      other is ClinicDepartment &&
      other.id == id &&
      other.facilityId == facilityId &&
      other.name == name &&
      other.code == code;

  @override
  int get hashCode => Object.hash(id, facilityId, name, code);
}

class ClinicRoom {
  const ClinicRoom({
    required this.id,
    required this.facilityId,
    required this.name,
    required this.code,
    this.departmentId,
  });

  final String id;
  final String facilityId;
  final String name;

  /// Short code, unique per facility (backend unique constraint).
  final String code;

  /// Null = not in any department.
  final String? departmentId;

  ClinicRoom copyWith({
    String? name,
    String? code,
    String? departmentId,
    bool clearDepartment = false,
  }) =>
      ClinicRoom(
        id: id,
        facilityId: facilityId,
        name: name ?? this.name,
        code: code ?? this.code,
        departmentId:
            clearDepartment ? null : (departmentId ?? this.departmentId),
      );

  @override
  bool operator ==(Object other) =>
      other is ClinicRoom &&
      other.id == id &&
      other.facilityId == facilityId &&
      other.name == name &&
      other.code == code &&
      other.departmentId == departmentId;

  @override
  int get hashCode => Object.hash(id, facilityId, name, code, departmentId);
}
