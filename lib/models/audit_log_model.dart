/// Audit log entry (SRS FR-39, FR-68, BR-16, NFR-10).
///
/// Phase 1 prototype: entries live in memory inside the shared state and
/// are only appended, never edited or removed by app code. They are NOT
/// tamper-proof and NOT server-enforced. In the Firebase phase they
/// become `auditLogs` documents written only by Cloud Functions, with
/// server timestamps, readable by administrators only.
library;

/// What kind of record an audit entry is about.
enum AuditTargetType { account, verification, donation, request, issue }

extension AuditTargetTypeLabel on AuditTargetType {
  String get label {
    switch (this) {
      case AuditTargetType.account:
        return 'Account';
      case AuditTargetType.verification:
        return 'NGO verification';
      case AuditTargetType.donation:
        return 'Donation';
      case AuditTargetType.request:
        return 'Pickup request';
      case AuditTargetType.issue:
        return 'Issue report';
    }
  }
}

class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.timestamp,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.action,
    required this.targetType,
    required this.targetId,
    required this.targetLabel,
    this.fromState = '',
    this.toState = '',
    this.reason = '',
  });

  final String id;
  final DateTime timestamp;
  final String actorId;
  final String actorName;

  /// 'Donor', 'NGO', 'Admin' or 'System' (automatic expiry).
  final String actorRole;

  /// Machine-readable action, e.g. `accountSuspended`, `requestApproved`.
  final String action;
  final AuditTargetType targetType;
  final String targetId;

  /// Human label of the target (user name or food name).
  final String targetLabel;
  final String fromState;
  final String toState;
  final String reason;

  /// True for actions taken by an administrator (FR-68 "sensitive
  /// administrator actions"); the rest are transaction changes.
  bool get isAdminAction => actorRole == 'Admin';

  Map<String, dynamic> toMap() => {
    'id': id,
    'timestamp': timestamp.millisecondsSinceEpoch,
    'actorUid': actorId,
    'actorRole': actorRole,
    'action': action,
    'targetType': targetType.name,
    'targetId': targetId,
    'fromState': fromState,
    'toState': toState,
    'reason': reason,
  };
}
