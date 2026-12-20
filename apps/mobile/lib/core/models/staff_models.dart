/// Staff management models mirroring the backend shapes in
/// services/api/src/users/users.controller.ts and
/// AuthService.listMembers: one row per organization membership,
/// with its role assignments (role + optional facility scope).
library;

/// Roles this UI may grant. `organization_owner` is deliberately
/// absent: ownership is not a staff edit, and the backend would
/// otherwise let any roles.manage holder mint a new owner.
/// `patient` is not staff. Existing assignments with those (or
/// unknown) roles are shown locked and preserved verbatim on save.
const staffAssignableRoles = [
  'clinic_administrator',
  'medical_director',
  'doctor',
  'nurse',
  'receptionist',
  'billing_officer',
  'diagnostic_technician',
  'lab_reviewer',
  'auditor',
];

/// Translation key for a backend role code; unknown codes fall back
/// to a humanised label in the UI.
String staffRoleKey(String role) => 'role_$role';

class StaffRoleAssignment {
  const StaffRoleAssignment({required this.role, this.facilityId});

  final String role;

  /// Null = organization-wide (all facilities).
  final String? facilityId;

  bool get isAssignable => staffAssignableRoles.contains(role);

  Map<String, dynamic> toJson() => {
        'role': role,
        'facilityId': facilityId,
      };

  @override
  bool operator ==(Object other) =>
      other is StaffRoleAssignment &&
      other.role == role &&
      other.facilityId == facilityId;

  @override
  int get hashCode => Object.hash(role, facilityId);
}

class StaffMember {
  const StaffMember({
    required this.membershipId,
    required this.userId,
    required this.displayName,
    required this.email,
    required this.status,
    this.roles = const [],
  });

  final String membershipId;
  final String userId;
  final String displayName;
  final String email;

  /// invited | active | suspended | revoked
  final String status;
  final List<StaffRoleAssignment> roles;

  bool get isActive => status == 'active';
  bool get isInvited => status == 'invited';
  bool get isSuspended => status == 'suspended';
  bool get isRevoked => status == 'revoked';

  String get initials {
    final parts = displayName
        .replaceAll(RegExp(r'^(Dr\.?|Prof\.?)\s+', caseSensitive: false), '')
        .trim()
        .split(RegExp(r'\s+'))
      ..removeWhere((e) => e.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  StaffMember copyWith({
    String? status,
    List<StaffRoleAssignment>? roles,
  }) {
    return StaffMember(
      membershipId: membershipId,
      userId: userId,
      displayName: displayName,
      email: email,
      status: status ?? this.status,
      roles: roles ?? this.roles,
    );
  }
}
