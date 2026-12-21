import '../api/clinicflow_api_client.dart';
import '../models/staff_models.dart';
import '../session/session.dart' show Facility;
import 'api_repositories.dart';

/// Staff management API (services/api users.controller).
///
/// Permission shape, mirrored by the UI: every route carries no
/// facility id, so only an organization-wide grant satisfies it —
/// a facility-scoped `users.manage`/`roles.manage` does not.
/// - List, invite, suspend, reactivate, revoke: `users.manage`.
/// - Replace role assignments (`PUT /users/:id/roles`): `roles.manage`.
/// The backend also refuses suspend/revoke of your own membership
/// (409); the UI hides those actions for yourself.
extension StaffRepositories on ApiRepositories {
  Future<List<StaffMember>> staffList() async => [
        for (final member in asMapList(await client.getJson(ApiPaths.users)))
          staffMemberFromJson(member),
      ];

  /// [facilityId] null = organization-wide access (all facilities);
  /// a facility id limits the invited role to that branch. The
  /// backend validates the facility belongs to the organization.
  Future<void> inviteStaff({
    required String email,
    required String displayName,
    required String role,
    String? facilityId,
  }) async {
    await client.postJson(
      '${ApiPaths.users}/invite',
      body: {
        'email': email.trim(),
        'displayName': displayName.trim(),
        'role': role,
        'facilityId': facilityId,
      },
    );
  }

  /// Replaces every role assignment of the membership. The caller
  /// must include preserved (locked) assignments it wants to keep.
  Future<List<StaffRoleAssignment>> assignStaffRoles(
    String membershipId,
    List<StaffRoleAssignment> assignments,
  ) async {
    final json = await client.putJson(
      '${ApiPaths.users}/$membershipId/roles',
      body: {
        'assignments': [for (final a in assignments) a.toJson()],
      },
    );
    return [
      for (final role in asMapList(json)) staffRoleFromJson(role),
    ];
  }

  Future<String> suspendStaff(String membershipId) =>
      _setStaffStatus(membershipId, 'suspend');

  Future<String> reactivateStaff(String membershipId) =>
      _setStaffStatus(membershipId, 'reactivate');

  Future<String> revokeStaff(String membershipId) =>
      _setStaffStatus(membershipId, 'revoke');

  /// Returns the membership status the backend settled on.
  Future<String> _setStaffStatus(String membershipId, String action) async {
    final json = asMap(
      await client.postJson('${ApiPaths.users}/$membershipId/$action'),
    );
    return '${json['status'] ?? ''}';
  }
}

StaffRoleAssignment staffRoleFromJson(Map<String, dynamic> json) =>
    StaffRoleAssignment(
      role: '${json['role'] ?? ''}',
      facilityId: json['facilityId']?.toString(),
    );

StaffMember staffMemberFromJson(Map<String, dynamic> json) => StaffMember(
      membershipId: '${json['membershipId'] ?? json['id'] ?? ''}',
      userId: '${json['userId'] ?? ''}',
      displayName: '${json['displayName'] ?? 'Staff'}',
      email: '${json['email'] ?? ''}',
      status: '${json['status'] ?? 'active'}',
      roles: [
        for (final role in asMapList(json['roles'])) staffRoleFromJson(role),
      ],
    );

/// Demo staff: clearly labelled demo data, local mutations only,
/// nothing leaves the device. Mirrors the live shapes and rules
/// (self suspend/revoke refused, re-invite replaces the role) so
/// the same screen renders both paths.
class DemoStaff {
  DemoStaff._();
  static final instance = DemoStaff._();

  /// The demo administrator viewing the list; self actions are
  /// blocked for this membership, exactly like live mode.
  static const selfMembershipId = 'demo-staff-self';

  static const facilities = [
    Facility(id: 'demo-fac-main', name: 'Main Chamber'),
    Facility(id: 'demo-fac-north', name: 'North Branch'),
  ];

  List<StaffMember> _items = _seed();
  var _nextId = 100;

  static List<StaffMember> _seed() => [
        const StaffMember(
          membershipId: selfMembershipId,
          userId: 'demo-user-self',
          displayName: 'Demo Administrator',
          email: 'admin@demo.clinic',
          status: 'active',
          roles: [
            StaffRoleAssignment(role: 'clinic_administrator'),
          ],
        ),
        const StaffMember(
          membershipId: 'demo-staff-doctor',
          userId: 'demo-user-doctor',
          displayName: 'Dr. Farhana Rahman Chowdhury',
          email: 'farhana@demo.clinic',
          status: 'active',
          roles: [
            StaffRoleAssignment(
              role: 'doctor',
              facilityId: 'demo-fac-main',
            ),
          ],
        ),
        const StaffMember(
          membershipId: 'demo-staff-reception',
          userId: 'demo-user-reception',
          displayName: 'Arif Hossain',
          email: 'arif@demo.clinic',
          status: 'active',
          roles: [
            StaffRoleAssignment(
              role: 'receptionist',
              facilityId: 'demo-fac-main',
            ),
          ],
        ),
        const StaffMember(
          membershipId: 'demo-staff-nurse',
          userId: 'demo-user-nurse',
          displayName: 'Sharmin Akter',
          email: 'sharmin@demo.clinic',
          status: 'suspended',
          roles: [
            StaffRoleAssignment(
              role: 'nurse',
              facilityId: 'demo-fac-north',
            ),
          ],
        ),
        const StaffMember(
          membershipId: 'demo-staff-billing',
          userId: 'demo-user-billing',
          displayName: 'Imran Sheikh',
          email: 'imran@demo.clinic',
          status: 'active',
          roles: [
            StaffRoleAssignment(role: 'billing_officer'),
          ],
        ),
        const StaffMember(
          membershipId: 'demo-staff-lab',
          userId: 'demo-user-lab',
          displayName: 'Rina Das',
          email: 'rina@demo.clinic',
          status: 'invited',
          roles: [
            StaffRoleAssignment(
              role: 'diagnostic_technician',
              facilityId: 'demo-fac-main',
            ),
          ],
        ),
      ];

  /// Test/screenshot isolation: back to the seeded demo team.
  void reset() {
    _items = _seed();
    _nextId = 100;
  }

  List<StaffMember> list() => List.unmodifiable(_items);

  /// Mirrors the backend invite: an existing non-active member is
  /// re-invited with the new role; a new email joins as invited.
  StaffMember invite({
    required String email,
    required String displayName,
    required String role,
    String? facilityId,
  }) {
    final normalized = email.trim().toLowerCase();
    final index = _items.indexWhere((m) => m.email.toLowerCase() == normalized);
    final assignment = StaffRoleAssignment(role: role, facilityId: facilityId);
    if (index >= 0) {
      if (_items[index].isActive) {
        throw StateError('already_active_member');
      }
      _items[index] = _items[index].copyWith(
        status: 'invited',
        roles: [assignment],
      );
      return _items[index];
    }
    final member = StaffMember(
      membershipId: 'demo-staff-${_nextId++}',
      userId: 'demo-user-${_nextId++}',
      displayName: displayName.trim(),
      email: normalized,
      status: 'invited',
      roles: [assignment],
    );
    _items = [..._items, member];
    return member;
  }

  void assignRoles(
    String membershipId,
    List<StaffRoleAssignment> assignments,
  ) {
    _replace(membershipId, (m) => m.copyWith(roles: assignments));
  }

  /// Mirrors the backend self-block: suspending or revoking your
  /// own membership is refused, reactivating is harmless.
  void setStatus(String membershipId, String status) {
    if (membershipId == selfMembershipId && status != 'active') {
      throw StateError('you cannot suspend or revoke your own membership');
    }
    _replace(membershipId, (m) => m.copyWith(status: status));
  }

  void _replace(
    String membershipId,
    StaffMember Function(StaffMember) update,
  ) {
    final index = _items.indexWhere((m) => m.membershipId == membershipId);
    if (index < 0) throw StateError('membership not found');
    _items = [..._items]..[index] = update(_items[index]);
  }
}
