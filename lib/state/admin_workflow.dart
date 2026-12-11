part of 'donor_state.dart';

/// Administrator workflows (SRS FR-07, FR-23, FR-54, FR-61 – FR-62,
/// FR-64 – FR-69, BR-16): audit log, verification queue, listing
/// moderation, issue review, platform reports and admin alerts.
///
/// Lives in a `part` of [DonorState] so it shares the same repositories,
/// history, notifications and guards; there is still exactly one state
/// object for every role.
///
/// Phase 1 only: every check here runs in memory on the device. It is
/// NOT server-side authorization. In the Firebase phase these operations
/// move into Cloud Functions (`reviewNGOVerification`, `moderateComplaint`,
/// moderation and account callables) guarded by custom claims (DEC-10),
/// and the audit log becomes server-written `auditLogs` documents.
extension AdminWorkflow on DonorState {
  // ------------------------------------------------------------------
  // Audit log — SRS FR-39, FR-68, BR-16, NFR-10
  // ------------------------------------------------------------------

  /// Appends one audit entry. Never edits or removes earlier entries.
  /// The actor defaults to the signed-in user; automatic events use
  /// "FoodLink" (System); seeded sample events are matched by name.
  void _audit({
    required String action,
    required AuditTargetType targetType,
    required String targetId,
    required String targetLabel,
    String fromState = '',
    String toState = '',
    String reason = '',
    DateTime? timestamp,
    String? actorName,
    String? actorId,
  }) {
    // The actor is identified by stable user ID, never by matching a
    // display name (names are not unique and can change). Rules:
    // - actorId given: that account (seeded or replayed events);
    // - only actorName given: a system actor label such as "FoodLink";
    // - neither: the signed-in user, or the system when signed out.
    final current = currentDonor;
    String id;
    String name;
    String role;
    if (actorId != null) {
      final user = auth.users.where((u) => u.id == actorId).firstOrNull;
      id = actorId;
      name = user?.name ?? actorName ?? 'Unknown account';
      role = user?.role ?? 'System';
    } else if (actorName != null) {
      id = '';
      name = actorName.isEmpty ? 'FoodLink' : actorName;
      role = 'System';
    } else {
      id = current?.id ?? '';
      name = current?.name ?? 'FoodLink';
      role = current?.role ?? 'System';
    }
    _auditLog.add(
      AuditLogEntry(
        id: _nextId('audit'),
        timestamp: timestamp ?? DateTime.now(),
        actorId: id,
        actorName: name,
        actorRole: role,
        action: action,
        targetType: targetType,
        targetId: targetId,
        targetLabel: targetLabel,
        fromState: fromState,
        toState: toState,
        reason: reason,
      ),
    );
  }

  /// The audit log, newest first. Administrators only (SRS §3.1).
  List<AuditLogEntry> auditLog({
    AuditTargetType? targetType,
    bool adminActionsOnly = false,
    String query = '',
    DateTime? since,
  }) {
    _requireAdmin();
    final q = query.trim().toLowerCase();
    final list = _auditLog.where((e) {
      if (targetType != null && e.targetType != targetType) return false;
      if (adminActionsOnly && !e.isAdminAction) return false;
      if (since != null && e.timestamp.isBefore(since)) return false;
      if (q.isEmpty) return true;
      return e.actorName.toLowerCase().contains(q) ||
          e.targetLabel.toLowerCase().contains(q) ||
          e.action.toLowerCase().contains(q) ||
          e.reason.toLowerCase().contains(q);
    }).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return List<AuditLogEntry>.unmodifiable(list);
  }

  /// Audit entries where [userId] acted or was the target, newest first.
  List<AuditLogEntry> userActivity(String userId, {int limit = 20}) {
    _requireAdmin();
    final list =
        _auditLog
            .where((e) => e.actorId == userId || e.targetId == userId)
            .toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list.take(limit).toList();
  }

  /// Audit entries about one record (donation, request, issue or NGO).
  List<AuditLogEntry> auditFor(String targetId) {
    _requireAdmin();
    final list = _auditLog.where((e) => e.targetId == targetId).toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  // ------------------------------------------------------------------
  // Admin notifications — SRS FR-55, FR-57
  // ------------------------------------------------------------------

  /// Sends the same in-app alert to every active administrator. Text
  /// must stay free of addresses, phones and documents (FR-59).
  void _notifyAdmins({
    required String type,
    required String title,
    required String body,
    String donationId = '',
    String requestId = '',
  }) {
    // Phase 6: with a durable store, administrators are addressed
    // by role (recipientUid null, recipientRole Admin) because a
    // donor/NGO client does not know admin UIDs.
    if (requestStore != null) {
      _notify(
        recipientId: 'role:Admin',
        type: type,
        title: title,
        body: body,
        donationId: donationId,
        requestId: requestId,
      );
      return;
    }
    for (final admin in auth.users.where(
      (u) => u.role == 'Admin' && u.status == AccountStatus.active,
    )) {
      _notify(
        recipientId: admin.id,
        type: type,
        title: title,
        body: body,
        donationId: donationId,
        requestId: requestId,
      );
    }
  }

  // ------------------------------------------------------------------
  // Accounts — SRS FR-07, FR-66
  // ------------------------------------------------------------------

  void _recordAccountStatusChange(
    UserModel target, {
    required String action,
    required AccountStatus from,
    required AccountStatus to,
    required String reason,
  }) {
    _addHistory(
      donationId: '',
      donationName: target.name,
      eventType: action,
      description: to == AccountStatus.suspended
          ? 'Account suspended by ${currentDonor!.name}.'
          : 'Account reactivated by ${currentDonor!.name}.',
      fromStatus: from.label,
      toStatus: to.label,
      reason: reason,
      accountId: target.id,
    );
    _notify(
      recipientId: target.id,
      type: action,
      title: to == AccountStatus.suspended
          ? 'Account suspended'
          : 'Account reactivated',
      body: to == AccountStatus.suspended
          ? 'An administrator suspended your account. Reason: $reason'
          : 'An administrator reactivated your account.',
    );
  }

  /// Users matching a role filter and a name/email search (FR-64).
  List<UserModel> searchUsersForAdmin({String query = '', String? role}) {
    _requireAdmin();
    final q = query.trim().toLowerCase();
    return auth.users.where((u) {
      if (role != null && u.role != role) return false;
      if (q.isEmpty) return true;
      return u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q);
    }).toList();
  }

  // ------------------------------------------------------------------
  // NGO verification queue — SRS FR-23, FR-64, FR-65
  // ------------------------------------------------------------------

  /// NGOs waiting for review, oldest submission first.
  List<UserModel> get verificationQueue {
    _requireAdmin();
    final list = auth.users
        .where(
          (u) =>
              u.role == 'NGO' &&
              u.verificationStatus == NgoVerificationStatus.pending,
        )
        .toList();
    DateTime at(UserModel u) =>
        _verifications[u.id]?.submittedAt ??
        DateTime.fromMillisecondsSinceEpoch(0);
    list.sort((a, b) => at(a).compareTo(at(b)));
    return list;
  }

  /// NGOs in one verification state (or all NGOs when [status] is null).
  List<UserModel> ngosByVerification([NgoVerificationStatus? status]) {
    _requireAdmin();
    return auth.users
        .where(
          (u) =>
              u.role == 'NGO' &&
              (status == null || u.verificationStatus == status),
        )
        .toList();
  }

  /// Verification queue filtered by status and searched by NGO name
  /// (SRS FR-64). Both filters apply together. Pending keeps the queue
  /// order (oldest submission first). Administrators only.
  List<UserModel> searchVerifications({
    NgoVerificationStatus? status,
    String query = '',
  }) {
    final base = status == NgoVerificationStatus.pending
        ? verificationQueue
        : ngosByVerification(status);
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return base;
    return base.where((u) => u.name.toLowerCase().contains(q)).toList();
  }

  int get pendingVerificationCount => auth.users
      .where(
        (u) =>
            u.role == 'NGO' &&
            u.verificationStatus == NgoVerificationStatus.pending,
      )
      .length;

  int get verifiedNgoCount => auth.users
      .where(
        (u) =>
            u.role == 'NGO' &&
            u.verificationStatus == NgoVerificationStatus.verified,
      )
      .length;

  /// NGOs whose verification or account is suspended.
  int get suspendedNgoCount => auth.users
      .where(
        (u) =>
            u.role == 'NGO' &&
            (u.verificationStatus == NgoVerificationStatus.suspended ||
                u.status == AccountStatus.suspended),
      )
      .length;

  /// Verification decisions and submissions for one NGO, oldest first.
  List<AuditLogEntry> verificationHistory(String ngoId) {
    _requireAdmin();
    return _auditLog
        .where(
          (e) =>
              e.targetId == ngoId &&
              e.targetType == AuditTargetType.verification,
        )
        .toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  // ------------------------------------------------------------------
  // Listing moderation — SRS FR-62, FR-67, §6.3 "Under Review"
  // ------------------------------------------------------------------

  /// Temporarily hides a listing from NGOs while it is reviewed. Pending
  /// requests stay pending (they hold no quantity, BR-09) but cannot be
  /// approved until the hold is lifted. Approved pickups are unaffected.
  void hideDonation(String donationId, {required String reason}) =>
      _withPickupSync(() => _hideDonationImpl(donationId, reason: reason));

  void _hideDonationImpl(String donationId, {required String reason}) {
    _requireAdmin();
    _requireNotSuspended();
    final donation = donationRepository.getById(donationId);
    if (donation == null) throw StateError('Donation not found.');
    if (donation.underReview) {
      throw StateError('This listing is already under review.');
    }
    if (!donation.status.isOpen) {
      throw StateError(
        'Only an open listing can be hidden. This listing is '
        '${donation.status.label}.',
      );
    }
    final why = DonorState._requireReason(reason);
    // §6.3 Under Review; the status to return to is kept (DEC-12).
    _setDonationStatus(
      donation,
      DonationStatus.underReview,
      (d) => d.copyWith(
        moderationReason: why,
        statusBeforeReview: donation.status,
      ),
    );
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationHidden',
      description: 'Listing hidden for review by ${currentDonor!.name}.',
      fromStatus: donation.status.label,
      toStatus: DonationStatus.underReview.label,
      reason: why,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationHidden',
      title: 'Listing under review',
      body:
          '“${donation.foodName}” is hidden from NGOs while an '
          'administrator reviews it.',
      donationId: donation.id,
    );
    _changed();
  }

  /// Lifts a moderation hold; the listing returns to its real state.
  void restoreDonation(String donationId, {required String reason}) =>
      _withPickupSync(() => _restoreDonationImpl(donationId, reason: reason));

  void _restoreDonationImpl(String donationId, {required String reason}) {
    _requireAdmin();
    _requireNotSuspended();
    final donation = donationRepository.getById(donationId);
    if (donation == null) throw StateError('Donation not found.');
    if (!donation.underReview) {
      throw StateError('This listing is not under review.');
    }
    final why = DonorState._requireReason(reason);
    // Back to the status it had, then recomputed from its allocations
    // (a pickup may have been cancelled while it was hidden).
    final back = donation.statusBeforeReview ?? DonationStatus.available;
    _setDonationStatus(
      donation,
      back,
      (d) => d.copyWith(moderationReason: why, clearStatusBeforeReview: true),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationRestored',
      description: 'Listing restored by ${currentDonor!.name}.',
      fromStatus: DonationStatus.underReview.label,
      toStatus: after.status.label,
      reason: why,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationRestored',
      title: 'Listing restored',
      body: '“${donation.foodName}” is visible to NGOs again.',
      donationId: donation.id,
    );
    _changed();
  }

  /// Open issue reports about a donation (for the moderation view).
  List<IssueReportModel> issuesForDonation(String donationId) {
    _requireAdmin();
    return _issueReports
        .where((r) => r.relatedDonationId == donationId)
        .toList();
  }

  // ------------------------------------------------------------------
  // Issue reports and disputes — SRS FR-61, FR-67, §6.2 "Disputed"
  // ------------------------------------------------------------------

  /// Issue reports for administrators, newest first, filtered by status,
  /// category and a text search.
  List<IssueReportModel> adminIssues({
    IssueStatus? status,
    IssueCategory? category,
    String query = '',
  }) {
    _requireAdmin();
    final q = query.trim().toLowerCase();
    final list = _issueReports.where((r) {
      if (status != null && r.status != status) return false;
      if (category != null && r.category != category) return false;
      if (q.isEmpty) return true;
      return r.reporterName.toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q) ||
          r.relatedLabel.toLowerCase().contains(q);
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// One report: the reporter or an administrator only.
  IssueReportModel? issueById(String issueId) {
    final user = currentDonor;
    final found = _issueReports.where((r) => r.id == issueId);
    if (found.isEmpty || user == null) return null;
    final report = found.first;
    if (user.role != 'Admin' && report.reporterId != user.id) return null;
    return report;
  }

  int get openIssueCount => _issueReports.where((r) => r.status.isOpen).length;

  /// SRS §6.2 "Disputed", a stored request status (DEC-12). Reads the
  /// current record, so a model held by a screen is never stale.
  bool isDisputed(PickupRequestModel request) =>
      (requestRepository.getById(request.id) ?? request).status ==
      PickupRequestStatus.disputed;

  /// Statuses a dispute may interrupt (§6.2 "Allowed next outcomes").
  static const Set<PickupRequestStatus> _disputable = {
    PickupRequestStatus.approved,
    PickupRequestStatus.scheduled,
    PickupRequestStatus.collected,
    PickupRequestStatus.noShow,
  };

  /// Whether a transaction report about [requestId] would put the pickup
  /// into (or join) the §6.2 "Disputed" status. The report form uses it
  /// to tell the reporter before they send.
  bool wouldOpenDispute(String requestId) {
    final status = requestRepository.getById(requestId)?.status;
    return status != null &&
        (_disputable.contains(status) ||
            status == PickupRequestStatus.disputed);
  }

  /// A transaction report by a participant moves an active pickup to
  /// Disputed (§6.2, §6.4). Reports about pickups in other states are
  /// kept as reports only. The donor, the NGO and administrators can see
  /// the dispute until an administrator resolves it.
  void _openDisputeFor(IssueReportModel report) {
    if (report.category != IssueCategory.transaction) return;
    final request = requestRepository.getById(report.relatedRequestId);
    if (request == null || !_disputable.contains(request.status)) return;
    final donation = donationRepository.getById(request.donationId);
    _moveRequest(
      request,
      PickupRequestStatus.disputed,
      (r) => r.copyWith(statusBeforeDispute: request.status),
    );
    _addHistory(
      requestId: request.id,
      donationId: request.donationId,
      donationName: request.donationName,
      eventType: 'disputeOpened',
      description:
          '${report.reporterName} reported a transaction issue; the pickup '
          'is disputed until an administrator resolves it.',
      fromStatus: donation?.status.label ?? '',
      toStatus: donation?.status.label ?? '',
      requestFrom: request.status,
      requestTo: PickupRequestStatus.disputed,
    );
    final otherParty = report.reporterId == request.ngoId
        ? donation?.donorId
        : request.ngoId;
    if (otherParty != null) {
      _notify(
        recipientId: otherParty,
        type: 'disputeOpened',
        title: 'Pickup disputed',
        body:
            'A transaction issue was reported for “${request.donationName}”. '
            'An administrator will review it.',
        donationId: request.donationId,
        requestId: request.id,
      );
    }
  }

  /// After a transaction report closes, ends the dispute when no other
  /// open transaction report remains: the request returns to the status
  /// the dispute interrupted, or — when the administrator decided so — is
  /// cancelled and its quantity released. The original events stay in
  /// history; the decision is a new entry (§6.4).
  void _closeDisputeFor(
    IssueReportModel report,
    String decision, {
    required bool cancelPickup,
  }) {
    if (report.category != IssueCategory.transaction) return;
    final request = requestRepository.getById(report.relatedRequestId);
    if (request == null || request.status != PickupRequestStatus.disputed) {
      if (cancelPickup) {
        throw StateError(
          'This pickup is not disputed, so it cannot be '
          'cancelled from this report.',
        );
      }
      return;
    }
    final stillOpen = _issueReports.any(
      (r) =>
          r.id != report.id &&
          r.relatedRequestId == request.id &&
          r.category == IssueCategory.transaction &&
          r.status.isOpen,
    );
    if (stillOpen && !cancelPickup) return;
    final donation = donationRepository.getById(request.donationId);
    final to = cancelPickup
        ? PickupRequestStatus.cancelled
        : (request.statusBeforeDispute ?? PickupRequestStatus.approved);
    _moveRequest(
      request,
      to,
      (r) => r.copyWith(
        clearStatusBeforeDispute: true,
        decisionReason: cancelPickup
            ? 'Cancelled by an administrator after a dispute: $decision'
            : null,
      ),
    );
    if (donation != null) _syncDonationStatus(donation.id);
    final after = donation == null
        ? null
        : donationRepository.getById(donation.id);
    _addHistory(
      requestId: request.id,
      donationId: request.donationId,
      donationName: request.donationName,
      eventType: 'disputeResolved',
      description: cancelPickup
          ? 'Dispute resolved by ${currentDonor!.name}: pickup cancelled.'
          : 'Dispute resolved by ${currentDonor!.name}: pickup continues as '
                '${to.label.toLowerCase()}.',
      fromStatus: donation?.status.label ?? '',
      toStatus: after?.status.label ?? '',
      requestFrom: PickupRequestStatus.disputed,
      requestTo: to,
      reason: decision,
    );
    for (final id in [request.ngoId, ?donation?.donorId]) {
      _notify(
        recipientId: id,
        type: 'disputeResolved',
        title: 'Dispute resolved',
        body: cancelPickup
            ? 'The dispute about “${request.donationName}” was resolved and '
                  'the pickup was cancelled.'
            : 'The dispute about “${request.donationName}” was resolved.',
        donationId: request.donationId,
        requestId: request.id,
      );
    }
    // A dispute may have outlived the safe-use deadline.
    _expireDue();
  }

  IssueReportModel _requireIssue(String issueId) {
    _requireAdmin();
    _requireNotSuspended();
    final index = _issueReports.indexWhere((r) => r.id == issueId);
    if (index < 0) throw StateError('Issue report not found.');
    return _issueReports[index];
  }

  void _replaceIssue(IssueReportModel updated) {
    final index = _issueReports.indexWhere((r) => r.id == updated.id);
    _issueReports[index] = updated;
  }

  /// Open → In review, with an optional first note.
  void startIssueReview(String issueId, {String note = ''}) {
    final report = _requireIssue(issueId);
    if (report.status != IssueStatus.open) {
      throw StateError('Only a submitted report can be moved into review.');
    }
    _changeIssue(report, IssueStatus.inReview, note.trim(), 'issueInReview');
    _notify(
      recipientId: report.reporterId,
      type: 'issueUpdated',
      title: 'Report in review',
      body:
          'An administrator is reviewing your ${report.category.label.toLowerCase()}.',
      donationId: report.relatedDonationId,
      requestId: report.relatedRequestId,
    );
    _changed();
  }

  /// Adds an internal administrator note (not shown to the reporter).
  void addIssueNote(String issueId, String note) {
    final report = _requireIssue(issueId);
    final text = note.trim();
    if (text.isEmpty) throw ArgumentError('Please write a note.');
    if (text.length > 500) {
      throw ArgumentError('Notes must be 500 characters or fewer.');
    }
    _replaceIssue(
      report.copyWith(
        events: [
          ...report.events,
          IssueEvent(
            at: DateTime.now(),
            actorName: currentDonor!.name,
            text: text,
          ),
        ],
      ),
    );
    _audit(
      action: 'issueNoteAdded',
      targetType: AuditTargetType.issue,
      targetId: report.id,
      targetLabel: report.relatedLabel.isEmpty
          ? report.category.label
          : report.relatedLabel,
    );
    _changed();
  }

  /// Records the resolution and closes the report (FR-61). For a
  /// disputed pickup the administrator either lets it continue (default)
  /// or cancels it with [cancelPickup], releasing its quantity (§6.2).
  void resolveIssue(
    String issueId, {
    required String resolution,
    bool cancelPickup = false,
  }) => _withPickupSync(
    () => _resolveIssueImpl(
      issueId,
      resolution: resolution,
      cancelPickup: cancelPickup,
    ),
  );

  void _resolveIssueImpl(
    String issueId, {
    required String resolution,
    bool cancelPickup = false,
  }) {
    _closeIssue(
      issueId,
      IssueStatus.resolved,
      resolution,
      'issueResolved',
      cancelPickup: cancelPickup,
    );
  }

  /// Dismisses the report with a reason (FR-61); a dispute it opened ends
  /// and the pickup continues.
  void dismissIssue(String issueId, {required String reason}) =>
      _withPickupSync(() => _dismissIssueImpl(issueId, reason: reason));

  void _dismissIssueImpl(String issueId, {required String reason}) {
    _closeIssue(issueId, IssueStatus.dismissed, reason, 'issueDismissed');
  }

  void _closeIssue(
    String issueId,
    IssueStatus to,
    String text,
    String action, {
    bool cancelPickup = false,
  }) {
    final report = _requireIssue(issueId);
    if (!report.status.isOpen) {
      throw StateError(
        'This report is already ${report.status.label.toLowerCase()}.',
      );
    }
    final why = text.trim();
    if (why.length < 5) {
      throw ArgumentError(
        to == IssueStatus.resolved
            ? 'Please describe the resolution.'
            : 'Please give the reason for dismissing this report.',
      );
    }
    if (why.length > 500) {
      throw ArgumentError('The text must be 500 characters or fewer.');
    }
    // Only the transaction report that opened (or joined) the dispute
    // can end it. A donation or account report about the same pickup is
    // a separate complaint and never cancels a pickup.
    if (cancelPickup &&
        (report.category != IssueCategory.transaction ||
            requestRepository.getById(report.relatedRequestId)?.status !=
                PickupRequestStatus.disputed)) {
      throw StateError(
        'This report is not about a disputed pickup, so no pickup can be '
        'cancelled from it.',
      );
    }
    _changeIssue(report, to, why, action, closing: true);
    _closeDisputeFor(report, why, cancelPickup: cancelPickup);
    _notify(
      recipientId: report.reporterId,
      type: 'issueUpdated',
      title: to == IssueStatus.resolved
          ? 'Report resolved'
          : 'Report dismissed',
      body: to == IssueStatus.resolved
          ? 'An administrator resolved your report. Open it to read the outcome.'
          : 'An administrator closed your report. Open it to read the reason.',
      donationId: report.relatedDonationId,
      requestId: report.relatedRequestId,
    );
    _changed();
  }

  void _changeIssue(
    IssueReportModel report,
    IssueStatus to,
    String text,
    String action, {
    bool closing = false,
  }) {
    final admin = currentDonor!;
    final now = DateTime.now();
    _replaceIssue(
      report.copyWith(
        status: to,
        resolution: closing ? text : null,
        decidedAt: closing ? now : null,
        decidedBy: closing ? admin.name : null,
        events: [
          ...report.events,
          IssueEvent(
            at: now,
            actorName: admin.name,
            text: text.isEmpty ? 'Moved to ${to.label.toLowerCase()}.' : text,
            fromStatus: report.status,
            toStatus: to,
          ),
        ],
      ),
    );
    _audit(
      action: action,
      targetType: AuditTargetType.issue,
      targetId: report.id,
      targetLabel: report.relatedLabel.isEmpty
          ? report.category.label
          : report.relatedLabel,
      fromState: report.status.label,
      toState: to.label,
      reason: text,
    );
  }

  // ------------------------------------------------------------------
  // Dashboard and reports — SRS FR-54, FR-69, BR-18
  // ------------------------------------------------------------------

  /// Listings NGOs can currently see.
  int get activeDonationCount => donationRepository
      .getAll()
      .where((d) => d.isEligible && !d.isExpired)
      .length;

  /// Requests with a recorded distribution outcome.
  int get completedPickupCount => requestRepository.getAll().where((r) {
    final d = donationRepository.getById(r.donationId);
    return d != null &&
        r.status == PickupRequestStatus.delivered &&
        isAllocationDelivered(r, d);
  }).length;

  /// Most recent audit entries for the dashboard.
  List<AuditLogEntry> recentPlatformActivity({int limit = 6}) =>
      auditLog().take(limit).toList();

  /// Aggregate platform report, optionally limited to records created
  /// since [since]. Every figure is computed from the shared state.
  PlatformReport platformReport({DateTime? since}) {
    _requireAdmin();
    bool inRange(DateTime t) => since == null || !t.isBefore(since);
    final donations = donationRepository
        .getAll()
        .where((d) => inRange(d.createdAt))
        .toList();
    final requests = requestRepository
        .getAll()
        .where((r) => inRange(r.createdAt))
        .toList();
    final listed = <String, double>{};
    for (final d in donations) {
      listed[d.unit] = (listed[d.unit] ?? 0) + d.quantity;
    }
    final collected = <String, double>{};
    final distributed = <String, double>{};
    var people = 0;
    var collections = 0;
    var distributions = 0;
    var refused = 0;
    var noShows = 0;
    final participatingNgos = <String>{};
    for (final r in requests) {
      participatingNgos.add(r.ngoId);
      if (r.noShowReport != null) noShows++;
      if (r.isRefusedAtCollection) refused++;
      final d = donationRepository.getById(r.donationId);
      if (d == null || !r.status.holdsAllocation) continue;
      if (isAllocationCollected(r, d) && !r.isRefusedAtCollection) {
        collections++;
        // Unrecorded (null) quantities are unknown, not "all of it".
        final q = r.collectedQuantity;
        if (q != null) collected[r.unit] = (collected[r.unit] ?? 0) + q;
      }
      if (isAllocationDelivered(r, d)) {
        distributions++;
        people += r.beneficiaryCount ?? 0;
        final q = r.distributedQuantity;
        if (q != null) distributed[r.unit] = (distributed[r.unit] ?? 0) + q;
      }
    }
    final issues = _issueReports.where((i) => inRange(i.createdAt)).toList();
    final activeActors = _auditLog
        .where((e) => inRange(e.timestamp) && e.actorId.isNotEmpty)
        .map((e) => e.actorId)
        .toSet();
    return PlatformReport(
      donationsCreated: donations.length,
      expiredDonations: donations
          .where((d) => d.expiredAt != null || d.isExpired)
          .length,
      cancelledDonations: donations
          .where((d) => d.status == DonationStatus.cancelled)
          .length,
      removedDonations: donations.where((d) => d.cancelledByAdmin).length,
      completedDonations: donations
          .where((d) => d.status == DonationStatus.completed)
          .length,
      requestsMade: requests.length,
      // Approved at some point: every status that holds an allocation.
      requestsApproved: requests
          .where((r) => r.status.holdsAllocation || r.isRefusedAtCollection)
          .length,
      requestsRejected: requests
          .where((r) => r.status == PickupRequestStatus.rejected)
          .length,
      requestsCancelled: requests
          .where((r) => r.status == PickupRequestStatus.cancelled)
          .length,
      collections: collections,
      distributions: distributions,
      refusedAtCollection: refused,
      noShows: noShows,
      peopleServed: people,
      quantityListed: listed,
      quantityCollected: collected,
      quantityDistributed: distributed,
      participatingNgos: participatingNgos.length,
      verifiedNgos: verifiedNgoCount,
      activeUsers: activeActors.length,
      issuesReported: issues.length,
      issuesOpen: issues.where((i) => i.status.isOpen).length,
      issuesResolved: issues
          .where((i) => i.status == IssueStatus.resolved)
          .length,
      disputes: requests.where(isDisputed).length,
    );
  }
}

/// Aggregate platform figures for the admin reports (SRS FR-54, FR-69).
/// Counts and per-unit quantities only; no beneficiary identities
/// (BR-18).
class PlatformReport {
  const PlatformReport({
    required this.donationsCreated,
    required this.expiredDonations,
    required this.cancelledDonations,
    required this.removedDonations,
    required this.completedDonations,
    required this.requestsMade,
    required this.requestsApproved,
    required this.requestsRejected,
    required this.requestsCancelled,
    required this.collections,
    required this.distributions,
    required this.refusedAtCollection,
    required this.noShows,
    required this.peopleServed,
    required this.quantityListed,
    required this.quantityCollected,
    required this.quantityDistributed,
    required this.participatingNgos,
    required this.verifiedNgos,
    required this.activeUsers,
    required this.issuesReported,
    required this.issuesOpen,
    required this.issuesResolved,
    required this.disputes,
  });

  final int donationsCreated;
  final int expiredDonations;
  final int cancelledDonations;
  final int removedDonations;
  final int completedDonations;
  final int requestsMade;
  final int requestsApproved;
  final int requestsRejected;
  final int requestsCancelled;
  final int collections;
  final int distributions;
  final int refusedAtCollection;
  final int noShows;
  final int peopleServed;
  final Map<String, double> quantityListed;
  final Map<String, double> quantityCollected;
  final Map<String, double> quantityDistributed;
  final int participatingNgos;
  final int verifiedNgos;
  final int activeUsers;
  final int issuesReported;
  final int issuesOpen;
  final int issuesResolved;
  final int disputes;

  bool get isEmpty => donationsCreated == 0 && requestsMade == 0;
}
