/// Issue report raised by a donor or NGO (SRS FR-60) and reviewed by an
/// administrator (FR-61, FR-67).
///
/// Phase 1 keeps reports in memory in the shared state. Status changes
/// are made only through the administrator methods in the state layer;
/// every change is kept in [events] and in the audit log (BR-16).
enum IssueCategory { donation, account, transaction }

extension IssueCategoryLabel on IssueCategory {
  String get label {
    switch (this) {
      case IssueCategory.donation:
        return 'Donation issue';
      case IssueCategory.account:
        return 'Account issue';
      case IssueCategory.transaction:
        return 'Pickup or transaction issue';
    }
  }
}

/// Report lifecycle: Open → In review → Resolved / Dismissed.
enum IssueStatus { open, inReview, resolved, dismissed }

extension IssueStatusLabel on IssueStatus {
  String get label {
    switch (this) {
      case IssueStatus.open:
        return 'Submitted';
      case IssueStatus.inReview:
        return 'In review';
      case IssueStatus.resolved:
        return 'Resolved';
      case IssueStatus.dismissed:
        return 'Dismissed';
    }
  }

  /// Still waiting for an administrator outcome.
  bool get isOpen => this == IssueStatus.open || this == IssueStatus.inReview;
}

/// One administrator note or status change on a report.
class IssueEvent {
  const IssueEvent({
    required this.at,
    required this.actorName,
    required this.text,
    this.fromStatus,
    this.toStatus,
  });

  final DateTime at;
  final String actorName;
  final String text;
  final IssueStatus? fromStatus;
  final IssueStatus? toStatus;

  bool get isStatusChange => toStatus != null && toStatus != fromStatus;
}

class IssueReportModel {
  const IssueReportModel({
    required this.id,
    required this.reporterId,
    required this.reporterName,
    required this.reporterRole,
    required this.category,
    required this.description,
    required this.createdAt,
    this.relatedDonationId = '',
    this.relatedRequestId = '',
    this.relatedLabel = '',
    this.status = IssueStatus.open,
    this.resolution = '',
    this.decidedAt,
    this.decidedBy = '',
    this.events = const <IssueEvent>[],
  });

  final String id;
  final String reporterId;
  final String reporterName;

  /// 'Donor' or 'NGO'.
  final String reporterRole;
  final IssueCategory category;
  final String description;
  final DateTime createdAt;
  final String relatedDonationId;
  final String relatedRequestId;

  /// Food name of the related donation, for display.
  final String relatedLabel;

  final IssueStatus status;

  /// Resolution text or dismissal reason recorded by the administrator.
  final String resolution;
  final DateTime? decidedAt;
  final String decidedBy;

  /// Administrator notes and status changes, oldest first.
  final List<IssueEvent> events;

  /// What the reporter sees.
  String get statusLabel {
    switch (status) {
      case IssueStatus.open:
        return 'Submitted — awaiting admin review';
      case IssueStatus.inReview:
        return 'In review by an administrator';
      case IssueStatus.resolved:
        return 'Resolved';
      case IssueStatus.dismissed:
        return 'Dismissed';
    }
  }

  IssueReportModel copyWith({
    IssueStatus? status,
    String? resolution,
    DateTime? decidedAt,
    String? decidedBy,
    List<IssueEvent>? events,
  }) {
    return IssueReportModel(
      id: id,
      reporterId: reporterId,
      reporterName: reporterName,
      reporterRole: reporterRole,
      category: category,
      description: description,
      createdAt: createdAt,
      relatedDonationId: relatedDonationId,
      relatedRequestId: relatedRequestId,
      relatedLabel: relatedLabel,
      status: status ?? this.status,
      resolution: resolution ?? this.resolution,
      decidedAt: decidedAt ?? this.decidedAt,
      decidedBy: decidedBy ?? this.decidedBy,
      events: events ?? this.events,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'reporterId': reporterId,
      'reporterRole': reporterRole,
      'category': category.name,
      'description': description,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'relatedDonationId': relatedDonationId,
      'relatedRequestId': relatedRequestId,
      'status': status.name,
      'resolution': resolution,
      'decidedAt': decidedAt?.millisecondsSinceEpoch,
    };
  }
}
