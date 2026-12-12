part of 'donor_state.dart';

/// NGO organisation profile, verification, collection refusal, issue
/// reports and NGO dashboard queries (SRS FR-20 – FR-25, FR-49, FR-53,
/// FR-60). Lives in a `part` of [DonorState] so it shares the same
/// repositories, history, notifications and private guards; there is
/// still exactly one state object for Donor, NGO and Admin.
///
/// The workflow rules are enforced here and mirrored in
/// `firestore.rules`; verification submission/decision writes are
/// durable Firestore writes (see [AuthRepository.persistNgoVerification]).
extension NgoWorkflow on DonorState {
  // ------------------------------------------------------------------
  // Organisation profile — SRS FR-20
  // ------------------------------------------------------------------

  /// The eight organisation-profile fields with whether each is filled.
  List<(String, bool)> ngoProfileChecklist(UserModel ngo) => [
    ('Organisation name', ngo.name.trim().isNotEmpty),
    ('Contact person', ngo.contactPerson.trim().isNotEmpty),
    ('Official email', ngo.officialEmail.trim().isNotEmpty),
    ('Phone number', ngo.phone.trim().isNotEmpty),
    ('Organisation address', ngo.organizationAddress.trim().isNotEmpty),
    ('General area', ngo.workingArea.trim().isNotEmpty),
    ('Service area', ngo.serviceArea.trim().isNotEmpty),
    ('Organisation description', ngo.ngoDescription.trim().isNotEmpty),
  ];

  /// Share of the organisation profile that is filled in, 0 – 1.
  double ngoProfileCompletion(UserModel ngo) {
    final items = ngoProfileChecklist(ngo);
    return items.where((i) => i.$2).length / items.length;
  }

  /// Whether every field verification needs is present (FR-20, FR-21).
  bool isNgoProfileComplete(UserModel ngo) =>
      ngoProfileChecklist(ngo).every((i) => i.$2);

  /// Saves the signed-in NGO's organisation profile (SRS FR-20). Every
  /// field is required and validated here, not only in the form.
  UserModel updateNgoOrganizationProfile({
    required String name,
    required String contactPerson,
    required String officialEmail,
    required String phone,
    required String address,
    required String generalArea,
    required String serviceArea,
    required String description,
    String communitiesServed = '',
  }) {
    final ngo = _requireNgo();
    String need(String value, String label, {int max = 120}) {
      final v = value.trim();
      if (v.isEmpty) throw ArgumentError('Please enter the $label.');
      if (v.length > max) {
        throw ArgumentError('The $label must be $max characters or fewer.');
      }
      return v;
    }

    final cleanName = need(name, 'organisation name', max: 80);
    final cleanPerson = need(contactPerson, 'contact person', max: 80);
    final cleanEmail = need(officialEmail, 'official email');
    if (!AuthRepository.isValidEmail(cleanEmail)) {
      throw ArgumentError('Please enter a valid official email.');
    }
    final phoneError = Validators.validatePhoneNumber(phone);
    if (phoneError != null) throw ArgumentError(phoneError);
    final updated = ngo.copyWith(
      name: cleanName,
      contactPerson: cleanPerson,
      officialEmail: cleanEmail,
      phone: phone.trim(),
      organizationAddress: need(address, 'organisation address', max: 200),
      workingArea: need(generalArea, 'general area', max: 80),
      serviceArea: need(serviceArea, 'service area', max: 200),
      ngoDescription: need(description, 'organisation description', max: 300),
      communitiesServed: communitiesServed.trim(),
    );
    // FR-04 / FR-22: copyWith above touches profile fields only, so the
    // role, account status, verification status and sample flag are
    // kept exactly as stored. Editing can never verify an NGO.
    auth.updateUser(updated);
    // Names of the changed fields only: the phone number, emails and
    // address values are not copied into history or the audit log.
    final changed = <String>[
      if (ngo.name != updated.name) 'organisation name',
      if (ngo.contactPerson != updated.contactPerson) 'contact person',
      if (ngo.officialEmail != updated.officialEmail) 'official email',
      if (ngo.phone != updated.phone) 'phone',
      if (ngo.organizationAddress != updated.organizationAddress) 'address',
      if (ngo.workingArea != updated.workingArea) 'general area',
      if (ngo.serviceArea != updated.serviceArea) 'service area',
      if (ngo.ngoDescription != updated.ngoDescription) 'description',
      if (ngo.communitiesServed != updated.communitiesServed)
        'communities served',
    ];
    _addHistory(
      donationId: '',
      donationName: updated.name,
      eventType: 'profileUpdated',
      description: changed.isEmpty
          ? 'NGO organisation profile saved without changes.'
          : 'NGO organisation profile updated: ${changed.join(', ')}.',
      actorId: updated.id,
      accountId: updated.id,
      auditTarget: AuditTargetType.account,
    );
    // Details an administrator relied on when verifying (or is about to
    // review) changed: the status stays as decided, but administrators
    // are told so they can re-check the organisation (FR-23, FR-65).
    final identityChanged =
        ngo.name != updated.name ||
        ngo.officialEmail != updated.officialEmail ||
        ngo.organizationAddress != updated.organizationAddress;
    if (identityChanged &&
        (ngo.verificationStatus == NgoVerificationStatus.verified ||
            ngo.verificationStatus == NgoVerificationStatus.pending)) {
      _notifyAdmins(
        type: 'ngoProfileChanged',
        title: 'NGO details changed',
        body:
            '${updated.name} (${ngo.verificationStatus.label.toLowerCase()}) '
            'changed its organisation details. Review them in the '
            'verification record.',
      );
    }
    _changed();
    return updated;
  }

  // ------------------------------------------------------------------
  // Verification — SRS FR-21 – FR-25, BR-04
  // ------------------------------------------------------------------

  /// Why [ngo] may not make live pickup requests, or null when it may
  /// (SRS FR-24, BR-04): the account must be active and verified.
  String? ngoRequestBlockedReason(UserModel ngo) {
    if (ngo.status != AccountStatus.active) {
      return 'Your account is suspended.';
    }
    // Phase 3 (FR-03, approved decision): a pickup request needs a
    // verified email. This is separate from NGO verification — it
    // never changes the verification status, and a verified NGO still
    // needs a verified email to request. Checked before the NGO
    // verification states so the NGO gets the one thing it can fix
    // immediately (resend from the verification screen).
    if (!ngo.emailVerified) {
      return 'Please verify your email address before requesting '
          'donations. Use "Resend verification email" on your '
          'dashboard to get a new verification email.';
    }
    switch (ngo.verificationStatus) {
      case NgoVerificationStatus.verified:
        return null;
      case NgoVerificationStatus.notSubmitted:
        return 'Only verified NGOs can request donations. Submit your '
            'verification information first.';
      case NgoVerificationStatus.pending:
        return 'Only verified NGOs can request donations. Your '
            'verification is waiting for administrator review.';
      case NgoVerificationStatus.rejected:
        return 'Only verified NGOs can request donations. Your '
            'verification was not approved; you can correct it and '
            'resubmit.';
      case NgoVerificationStatus.suspended:
        return 'Your NGO verification is suspended, so you cannot request '
            'donations.';
    }
  }

  /// The signed-in NGO's request block, or null when it may request.
  String? get myNgoRequestBlockedReason {
    final user = currentDonor;
    if (user == null || user.role != 'NGO') return null;
    return ngoRequestBlockedReason(user);
  }

  /// An NGO's verification record (private, NFR-03): only that NGO and
  /// administrators may read it. Anyone else gets null.
  NgoVerificationRecord? verificationFor(String ngoId) {
    final user = currentDonor;
    if (user == null) return null;
    if (user.role != 'Admin' && user.id != ngoId) return null;
    return _verifications[ngoId];
  }

  NgoVerificationRecord? get myVerification {
    final user = currentDonor;
    return user == null ? null : _verifications[user.id];
  }

  /// Saves verification information without submitting it (Draft), so
  /// the NGO does not lose its input. Allowed only while the NGO may
  /// submit (Draft or Rejected).
  NgoVerificationRecord saveVerificationDraft({
    String registrationNumber = '',
    String registeringAuthority = '',
    String yearEstablished = '',
    String notes = '',
    List<VerificationDocument> documents = const <VerificationDocument>[],
  }) {
    final ngo = _requireNgo();
    if (!ngo.verificationStatus.canSubmit) {
      throw StateError(
        'Verification information cannot be changed while it is '
        '${ngo.verificationStatus.label.toLowerCase()}.',
      );
    }
    final record =
        (_verifications[ngo.id] ?? NgoVerificationRecord(ngoId: ngo.id))
            .copyWith(
              registrationNumber: registrationNumber.trim(),
              registeringAuthority: registeringAuthority.trim(),
              yearEstablished: yearEstablished.trim(),
              notes: notes.trim(),
              documents: List<VerificationDocument>.unmodifiable(documents),
            );
    _verifications[ngo.id] = record;
    _changed();
    return record;
  }

  /// Submits verification information for administrator review (SRS
  /// FR-21). Draft or Rejected → Pending review. The NGO can never set
  /// itself Verified (FR-04, TC-02): only [reviewNgoVerification] can.
  NgoVerificationRecord submitVerification({
    required String registrationNumber,
    required String registeringAuthority,
    String yearEstablished = '',
    String notes = '',
    required List<VerificationDocument> documents,
  }) {
    final ngo = _requireNgo();
    if (!ngo.verificationStatus.canSubmit) {
      throw StateError(
        ngo.verificationStatus == NgoVerificationStatus.pending
            ? 'Your verification is already waiting for review.'
            : 'Verification cannot be submitted while it is '
                  '${ngo.verificationStatus.label.toLowerCase()}.',
      );
    }
    if (!isNgoProfileComplete(ngo)) {
      throw StateError(
        'Complete your organisation profile before submitting verification.',
      );
    }
    final reg = registrationNumber.trim();
    if (reg.length < 3 || reg.length > 40) {
      throw ArgumentError(
        'Enter the registration number (3 to 40 characters).',
      );
    }
    final authority = registeringAuthority.trim();
    if (authority.isEmpty || authority.length > 120) {
      throw ArgumentError('Enter the authority the NGO is registered with.');
    }
    final year = yearEstablished.trim();
    if (year.isNotEmpty) {
      final value = int.tryParse(year);
      if (value == null || value < 1900 || value > DateTime.now().year) {
        throw ArgumentError('Enter a valid year established.');
      }
    }
    final note = notes.trim();
    if (note.length > 500) {
      throw ArgumentError('Notes must be 500 characters or fewer.');
    }
    if (!documents.any(
      (d) => d.type == VerificationDocumentType.registrationCertificate,
    )) {
      throw ArgumentError('Attach the registration certificate.');
    }
    // DEC-19: real files only (PDF/JPEG/PNG, ≤ 10 MB, ≤ 5). A file name
    // without a validated file is never accepted as a document.
    validateAttachmentCount(
      AttachmentPurpose.verificationDocument,
      documents.length,
    );
    for (final d in documents) {
      final file = d.file;
      if (file == null) {
        throw ArgumentError(
          '${d.fileName} has no file attached. Choose the file again.',
        );
      }
      if (!AttachmentPurpose.verificationDocument.allowedTypes.contains(
            file.type,
          ) ||
          file.sizeBytes <= 0 ||
          file.sizeBytes > AttachmentPurpose.verificationDocument.maxBytes) {
        throw ArgumentError('${d.fileName} is not an accepted document.');
      }
    }
    final previous = _verifications[ngo.id];
    final record = NgoVerificationRecord(
      ngoId: ngo.id,
      registrationNumber: reg,
      registeringAuthority: authority,
      yearEstablished: year,
      notes: note,
      documents: List<VerificationDocument>.unmodifiable(documents),
      submittedAt: DateTime.now(),
      submissionCount: (previous?.submissionCount ?? 0) + 1,
      // The last decision stays visible until the next review.
      reviewedAt: previous?.reviewedAt,
      reviewerName: previous?.reviewerName ?? '',
      decisionReason: previous?.decisionReason ?? '',
    );
    _verifications[ngo.id] = record;
    final from = ngo.verificationStatus;
    // Submitting verification moves the verification status — it
    // goes through updateTrustedFields, never updateUser (which
    // refuses it), and persists durably: the NGO owner may move
    // its own `verificationStatus` to pending (rules-enforced).
    final updated = ngo.copyWith(
      verificationStatus: NgoVerificationStatus.pending,
      verificationIsDemo: false,
    );
    auth.updateTrustedFields(updated);
    _persistTrusted(
      () => auth.persistNgoVerification(
        updated,
        reason: '',
        adminDecision: false,
      ),
    );
    _addHistory(
      donationId: '',
      donationName: ngo.name,
      eventType: 'verificationSubmitted',
      description: record.submissionCount > 1
          ? 'Verification resubmitted for review.'
          : 'Verification submitted for review.',
      fromStatus: from.label,
      toStatus: NgoVerificationStatus.pending.label,
      accountId: ngo.id,
      auditTarget: AuditTargetType.verification,
    );
    // FR-59: no document names or registration data in the text.
    _notifyAdmins(
      type: 'verificationSubmitted',
      title: 'NGO verification to review',
      body: '${ngo.name} submitted verification information.',
    );
    _changed();
    return record;
  }

  /// Administrator decision on an NGO's verification (SRS FR-23). Used
  /// by tests now and by the Admin verification queue in the Admin
  /// phase. Pending → Verified / Rejected; Verified → Suspended;
  /// Suspended → Verified. Rejection and suspension need a reason; the
  /// reviewer and time are recorded (BR-16).
  void reviewNgoVerification(
    String ngoId, {
    required NgoVerificationStatus decision,
    String reason = '',
  }) {
    _requireAdmin();
    _requireNotSuspended();
    final ngo = userById(ngoId);
    if (ngo == null || ngo.role != 'NGO') {
      throw StateError('NGO not found.');
    }
    final from = ngo.verificationStatus;
    final allowed = switch ((from, decision)) {
      (NgoVerificationStatus.pending, NgoVerificationStatus.verified) => true,
      (NgoVerificationStatus.pending, NgoVerificationStatus.rejected) => true,
      (NgoVerificationStatus.verified, NgoVerificationStatus.suspended) => true,
      (NgoVerificationStatus.suspended, NgoVerificationStatus.verified) => true,
      _ => false,
    };
    if (!allowed) {
      throw StateError(
        'A ${from.label.toLowerCase()} verification cannot be changed to '
        '${decision.label.toLowerCase()}.',
      );
    }
    final why = reason.trim();
    if ((decision == NgoVerificationStatus.rejected ||
            decision == NgoVerificationStatus.suspended) &&
        why.isEmpty) {
      throw ArgumentError('Please give a reason for this decision.');
    }
    if (why.length > DonorState.maxReasonLength) {
      throw ArgumentError(
        'The reason must be ${DonorState.maxReasonLength} characters or fewer.',
      );
    }
    final admin = currentDonor!;
    _verifications[ngoId] =
        (_verifications[ngoId] ?? NgoVerificationRecord(ngoId: ngoId)).copyWith(
          reviewedAt: DateTime.now(),
          reviewerName: admin.name,
          decisionReason: why,
        );
    // An admin verification decision: session record first, then
    // the durable Firestore write with its audit entry (rules:
    // active Admin only). See submitVerification above.
    final updated = ngo.copyWith(
      verificationStatus: decision,
      verificationIsDemo: false,
    );
    auth.updateTrustedFields(updated);
    _persistTrusted(
      () => auth.persistNgoVerification(
        updated,
        reason: why,
        adminDecision: true,
      ),
    );
    _addHistory(
      donationId: '',
      donationName: ngo.name,
      eventType: 'verificationReviewed',
      description:
          'Verification ${decision.label.toLowerCase()} by ${admin.name}.',
      fromStatus: from.label,
      toStatus: decision.label,
      reason: why,
      accountId: ngoId,
      auditTarget: AuditTargetType.verification,
    );
    final (title, body) = switch (decision) {
      NgoVerificationStatus.verified => (
        'Verification approved',
        'Your organisation is verified. You can now request donations.',
      ),
      NgoVerificationStatus.rejected => (
        'Verification not approved',
        'Open Verification to see the reason and resubmit.',
      ),
      _ => ('Verification suspended', 'Open Verification to see the reason.'),
    };
    _notify(
      recipientId: ngoId,
      type: 'verificationDecision',
      title: title,
      body: body,
    );
    _changed();
  }

  // ------------------------------------------------------------------
  // Food refused at collection — SRS FR-49
  // ------------------------------------------------------------------

  /// The approved NGO records that it did not accept the food at
  /// collection, with a reason. The allocation is closed (nothing
  /// collected, nothing distributed) and the donor is notified. When
  /// every approved NGO refused, the listing closes (interim, DEC-12).
  void refuseAtCollection(
    String requestId, {
    required CollectionRejectionReason reason,
    String note = '',
  }) => _withPickupSync(
    () => _refuseAtCollectionImpl(requestId, reason: reason, note: note),
  );

  void _refuseAtCollectionImpl(
    String requestId, {
    required CollectionRejectionReason reason,
    String note = '',
  }) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    _requireCoordinatable(request, donation);
    // Refusal happens at the handover, so the pickup must be scheduled.
    if (request.status != PickupRequestStatus.scheduled) {
      throw StateError(
        'Food can be refused only at a scheduled pickup. This request is '
        '${request.status.label}.',
      );
    }
    final text = note.trim();
    if (reason == CollectionRejectionReason.other && text.isEmpty) {
      throw ArgumentError('Please describe the issue.');
    }
    if (text.length > DonorState.maxReasonLength) {
      throw ArgumentError(
        'The note must be ${DonorState.maxReasonLength} characters or fewer.',
      );
    }
    final refusal = text.isEmpty ? reason.label : '${reason.label}: $text';
    // §6.2 has no "Refused" status: the request is Cancelled with the
    // refusal recorded (FR-49); nothing was collected (quantity 0) and
    // the refused quantity is not offered again.
    _moveRequest(
      request,
      PickupRequestStatus.cancelled,
      (r) => r.copyWith(
        collectionRejection: CollectionRejection(
          reason: reason,
          recordedAt: DateTime.now(),
          note: text,
        ),
        collectedQuantity: 0,
        decisionReason: 'Not accepted at collection: $refusal',
        clearRescheduleProposal: true,
      ),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'collectionRefused',
      // FR-39/FR-49: the refusal outcome closes the allocation; the
      // request moves Scheduled → Cancelled. from/to record the listing
      // status before and after.
      description:
          '${ngo.name} did not accept the food at collection. Outcome '
          'recorded: nothing collected; the allocation is closed.',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      requestFrom: PickupRequestStatus.scheduled,
      requestTo: PickupRequestStatus.cancelled,
      reason: refusal,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'collectionRefused',
      title: 'Food not accepted at collection',
      body:
          '${ngo.name} did not accept “${donation.foodName}” at collection '
          '(${reason.label}).',
      donationId: donation.id,
      requestId: request.id,
    );
    _notifyAdmins(
      type: 'collectionRefused',
      title: 'Food refused at collection',
      body:
          '${ngo.name} did not accept “${donation.foodName}” at collection '
          '(${reason.label}).',
      donationId: donation.id,
      requestId: request.id,
    );
    _changed();
  }

  // ------------------------------------------------------------------
  // Issue reports — SRS FR-60
  // ------------------------------------------------------------------

  /// Reports an issue (donor or NGO). Donation and transaction issues
  /// must name a donation / request the reporter took part in.
  IssueReportModel submitIssueReport({
    required IssueCategory category,
    required String description,
    String donationId = '',
    String requestId = '',
  }) => _withPickupSync(
    () => _submitIssueReportImpl(
      category: category,
      description: description,
      donationId: donationId,
      requestId: requestId,
    ),
  );

  IssueReportModel _submitIssueReportImpl({
    required IssueCategory category,
    required String description,
    String donationId = '',
    String requestId = '',
  }) {
    _requireNotSuspended();
    final user = currentDonor;
    if (user == null || (user.role != 'NGO' && user.role != 'Donor')) {
      throw StateError('Please sign in as a donor or NGO to report an issue.');
    }
    final text = description.trim();
    if (text.length < 10) {
      throw ArgumentError(
        'Please describe the issue (at least 10 characters).',
      );
    }
    if (text.length > 1000) {
      throw ArgumentError('The description must be 1000 characters or fewer.');
    }
    // An account issue is about the reporter's own account: any related
    // donation or pickup passed by mistake is dropped.
    final isAccount = category == IssueCategory.account;
    var relatedDonation = isAccount ? '' : donationId.trim();
    final relatedRequest = isAccount ? '' : requestId.trim();
    if (category == IssueCategory.transaction && relatedRequest.isEmpty) {
      throw ArgumentError('Choose the pickup this issue is about.');
    }
    if (category == IssueCategory.donation &&
        relatedDonation.isEmpty &&
        relatedRequest.isEmpty) {
      throw ArgumentError('Choose the donation this issue is about.');
    }
    if (relatedRequest.isNotEmpty) {
      final r = requestRepository.getById(relatedRequest);
      final d = r == null ? null : donationRepository.getById(r.donationId);
      final mine =
          r != null &&
          (r.ngoId == user.id || (d != null && d.donorId == user.id));
      if (!mine) {
        throw StateError('You can only report pickups you took part in.');
      }
      relatedDonation = r.donationId;
    }
    final donation = relatedDonation.isEmpty
        ? null
        : donationRepository.getById(relatedDonation);
    if (relatedDonation.isNotEmpty && donation == null) {
      throw StateError('Donation not found.');
    }
    // A donor reports only their own donations; an NGO only listings it
    // can currently browse or has requested (FR-60, no access to other
    // users' private records).
    if (donation != null && relatedRequest.isEmpty) {
      final allowed = user.role == 'Donor'
          ? donation.donorId == user.id
          : requestRepository.getAll().any(
                  (r) => r.donationId == donation.id && r.ngoId == user.id,
                ) ||
                ngoAvailableDonations.any((x) => x.id == donation.id);
      if (!allowed) {
        throw StateError(
          'You can only report donations you listed or can see.',
        );
      }
    }
    // A double tap or a resend must not create a second report (TC-21).
    final duplicate = _issueReports.any(
      (r) =>
          r.reporterId == user.id &&
          r.status.isOpen &&
          r.category == category &&
          r.relatedDonationId == relatedDonation &&
          r.relatedRequestId == relatedRequest &&
          r.description == text,
    );
    if (duplicate) {
      throw StateError(
        'You have already sent this report. It is waiting for '
        'administrator review.',
      );
    }
    var report = IssueReportModel(
      id: _nextId('issue'),
      reporterId: user.id,
      reporterName: user.name,
      reporterRole: user.role,
      category: category,
      description: text,
      createdAt: DateTime.now(),
      relatedDonationId: relatedDonation,
      relatedRequestId: relatedRequest,
      relatedLabel: donation?.foodName ?? '',
    );
    _issueReports.add(report);
    _openDisputeFor(report);
    // Link the report to the dispute it opened or joined (§6.2).
    if (relatedRequest.isNotEmpty &&
        requestRepository.getById(relatedRequest)?.status ==
            PickupRequestStatus.disputed) {
      report = IssueReportModel(
        id: report.id,
        reporterId: report.reporterId,
        reporterName: report.reporterName,
        reporterRole: report.reporterRole,
        category: report.category,
        description: report.description,
        createdAt: report.createdAt,
        relatedDonationId: report.relatedDonationId,
        relatedRequestId: report.relatedRequestId,
        relatedLabel: report.relatedLabel,
        opensDispute: category == IssueCategory.transaction,
      );
      _issueReports[_issueReports.length - 1] = report;
    }
    _audit(
      action: 'issueReported',
      targetType: AuditTargetType.issue,
      targetId: report.id,
      targetLabel: report.relatedLabel.isEmpty
          ? category.label
          : report.relatedLabel,
      toState: IssueStatus.open.label,
    );
    _notifyAdmins(
      type: 'issueReported',
      title: 'New issue report',
      body: '${user.name} reported a ${category.label.toLowerCase()}.',
      donationId: relatedDonation,
      requestId: relatedRequest,
    );
    _changed();
    return report;
  }

  /// The signed-in user's own reports, newest first.
  List<IssueReportModel> get myIssueReports {
    final user = currentDonor;
    if (user == null) return const <IssueReportModel>[];
    return _issueReports.where((r) => r.reporterId == user.id).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// All reports, newest first. Administrators only.
  List<IssueReportModel> get allIssueReports => adminIssues();

  // ------------------------------------------------------------------
  // NGO dashboard, pickups and history queries
  // ------------------------------------------------------------------

  /// Approved, not yet collected pickups of the signed-in NGO, soonest
  /// first (confirmed time, else the proposed time).
  List<PickupRequestModel> get ngoUpcomingPickups {
    final list = myNgoRequests
        .where(
          (r) =>
              requestStage(r) == NgoRequestStage.approved ||
              requestStage(r) == NgoRequestStage.scheduled ||
              requestStage(r) == NgoRequestStage.noShow,
        )
        .toList();
    DateTime at(PickupRequestModel r) =>
        r.confirmedPickupTime ?? r.proposedPickupTime;
    list.sort((a, b) => at(a).compareTo(at(b)));
    return list;
  }

  /// Collected allocations still waiting for a distribution record.
  List<PickupRequestModel> get ngoAwaitingDistribution => myNgoRequests
      .where((r) => requestStage(r) == NgoRequestStage.collected)
      .toList();

  /// Donor proposals for a new pickup time waiting for this NGO.
  List<PickupRequestModel> get ngoRescheduleProposalsToAnswer => myNgoRequests
      .where(
        (r) =>
            canCoordinatePickup(r) &&
            r.rescheduleProposal?.proposedByRole == 'Donor',
      )
      .toList();

  int get ngoExpiredCount => myNgoRequests
      .where((r) => requestStage(r) == NgoRequestStage.expired)
      .length;

  int get ngoNotCollectedCount => myNgoRequests
      .where((r) => requestStage(r) == NgoRequestStage.notCollected)
      .length;

  /// Aggregate impact of the signed-in NGO (SRS FR-52, BR-18): number of
  /// completed collections and distributions, approximate people served
  /// and distributed quantity per unit.
  NgoImpact get ngoImpact {
    var collections = 0;
    var distributions = 0;
    var people = 0;
    final byUnit = <String, double>{};
    for (final r in myNgoRequests) {
      if (!r.status.holdsAllocation) continue;
      final d = donationRepository.getById(r.donationId);
      if (d == null) continue;
      if (isAllocationCollected(r, d)) collections++;
      if (isAllocationDelivered(r, d)) {
        distributions++;
        people += r.beneficiaryCount ?? 0;
        // Only recorded distributed quantities count (FR-50, FR-34).
        final qty = r.distributedQuantity;
        if (qty != null) byUnit[r.unit] = (byUnit[r.unit] ?? 0) + qty;
      }
    }
    return NgoImpact(
      collections: collections,
      distributions: distributions,
      peopleServed: people,
      distributedByUnit: byUnit,
    );
  }

  /// Events on one request, oldest first (SRS FR-39, FR-53).
  List<DonationHistoryModel> requestTimeline(String requestId) {
    final list = _history.where((h) => h.requestId == requestId).toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  /// Recent events on the signed-in NGO's requests, newest first.
  List<DonationHistoryModel> ngoRecentActivity({int limit = 5}) {
    final ids = myNgoRequests.map((r) => r.id).toSet();
    final list = _history.where((h) => ids.contains(h.requestId)).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list.take(limit).toList();
  }

  /// The signed-in NGO's requests in a final state (FR-53), optionally
  /// limited to [stage] and to activity within [since].
  List<PickupRequestModel> ngoHistory({
    NgoRequestStage? stage,
    Duration? since,
    DateTime? now,
  }) {
    final cutoff = since == null
        ? null
        : (now ?? DateTime.now()).subtract(since);
    return ngoPastRequests.where((r) {
      if (stage != null && requestStage(r) != stage) return false;
      if (cutoff != null && lastActivityAt(r).isBefore(cutoff)) return false;
      return true;
    }).toList();
  }

  /// Latest recorded time on a request.
  DateTime lastActivityAt(PickupRequestModel r) {
    final times = <DateTime>[
      r.createdAt,
      ?r.collectedAt,
      ?r.deliveredAt,
      ?r.expiredAt,
      ?r.collectionRejection?.recordedAt,
      for (final h in requestTimeline(r.id)) h.timestamp,
    ];
    return times.reduce((a, b) => a.isAfter(b) ? a : b);
  }
}

/// Aggregate NGO impact figures (SRS FR-52, BR-18). No beneficiary
/// identities are stored, only counts.
class NgoImpact {
  const NgoImpact({
    required this.collections,
    required this.distributions,
    required this.peopleServed,
    required this.distributedByUnit,
  });

  final int collections;
  final int distributions;
  final int peopleServed;
  final Map<String, double> distributedByUnit;
}
