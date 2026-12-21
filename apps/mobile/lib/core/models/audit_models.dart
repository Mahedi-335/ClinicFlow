/// Audit log models mirroring `GET /audit`
/// (services/api/src/clinic/reports.service.ts `searchAudit`):
/// `{items, total, page, pageSize}`, newest first. Each item is
/// `{id, facilityId, actorUserId, action, entityType, entityId,
/// after, createdAt}` — no actor name is returned by the backend,
/// and `after` metadata arrives with secret keys already stripped.
library;

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.action,
    required this.entityType,
    this.facilityId,
    this.actorUserId,
    this.actorName,
    this.entityId,
    this.after,
    this.createdAt,
  });

  final String id;
  final String? facilityId;
  final String? actorUserId;

  /// Locally resolved display name (demo seed, the signed-in user,
  /// or the staff list when the role may read it). The backend
  /// audit response itself carries only [actorUserId].
  final String? actorName;
  final String action;
  final String entityType;
  final String? entityId;

  /// Change metadata with secret keys stripped (backend strips;
  /// the repository strips again before this is built).
  final Map<String, dynamic>? after;
  final DateTime? createdAt;

  AuditEntry withActorName(String? name) => AuditEntry(
        id: id,
        facilityId: facilityId,
        actorUserId: actorUserId,
        actorName: name ?? actorName,
        action: action,
        entityType: entityType,
        entityId: entityId,
        after: after,
        createdAt: createdAt,
      );
}

class AuditPage {
  const AuditPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<AuditEntry> items;
  final int total;
  final int page;
  final int pageSize;

  bool get hasMore => page * pageSize < total;
}

/// One audit search. [action] is a substring match on the backend
/// (`ILIKE '%action%'`); [fromUtc] is inclusive and [toUtc]
/// exclusive (`created_at >= from AND created_at < to`).
class AuditQuery {
  const AuditQuery({
    this.actorUserId,
    this.action,
    this.entityType,
    this.facilityId,
    this.fromUtc,
    this.toUtc,
    this.page = 1,
    this.pageSize = 20,
  });

  final String? actorUserId;
  final String? action;
  final String? entityType;
  final String? facilityId;
  final DateTime? fromUtc;
  final DateTime? toUtc;
  final int page;
  final int pageSize;

  AuditQuery copyWithPage(int page) => AuditQuery(
        actorUserId: actorUserId,
        action: action,
        entityType: entityType,
        facilityId: facilityId,
        fromUtc: fromUtc,
        toUtc: toUtc,
        page: page,
        pageSize: pageSize,
      );
}
