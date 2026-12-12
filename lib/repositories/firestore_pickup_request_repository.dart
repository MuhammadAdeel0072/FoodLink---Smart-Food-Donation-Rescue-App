import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/donation_history_model.dart';
import '../models/donation_model.dart';
import '../models/notification_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import 'firestore_donation_repository.dart';
import 'pickup_request_repository.dart';

/// Pickup requests persisted in Cloud Firestore (Phase 6).
///
/// Collections (schema contract):
/// - `pickupRequests/{id}` — the request; never pickup instructions
///   or the pickup code.
/// - `activePickupRequests/{donationId}_{ngoUid}` — deterministic
///   duplicate-request lock (`active` / `released`).
/// - `allocations/{requestId}` — approved quantity reservation.
/// - `donationPrivate/{donationId}` (+ `approvedNgos/{ngoUid}`
///   markers) — exact address/instructions/contact for the donor,
///   admins and NGOs holding an active marker.
/// - `pickupRequestPrivate/{requestId}` — pickup code and
///   instructions; donor/admin only. An NGO never reads or writes
///   it (the rules deny both): load merges instructions from
///   `donationPrivate`, never merges the code for an NGO, and the
///   collect rule compares the pre-recorded attempt against the
///   private code server-side. Failed attempts are derived from
///   `pickupCodeAttempts` on donor/admin load.
/// - `pickupCodeAttempts/{requestId}` — entered-code attempts,
///   recorded in their own transaction before collection is
///   validated, so a wrong code still counts.
/// - `pickupEvents/{id}`, `notifications/{id}`,
///   `distributionRecords/{requestId}`.
///
/// [applyChanges] validates the whole batch with
/// [PickupWorkflowPlanner] against the documents read inside one
/// Firestore transaction and writes every touched record in that
/// transaction, so request/donation/lock/allocation/private/event/
/// notification/distribution writes are atomic. The only write
/// outside it is the pickup-code attempt pre-record.
///
/// The [FirebaseFirestore] instance is injectable so tests pass a
/// `FakeFirebaseFirestore`: no test touches a live project.
class FirestorePickupRequestRepository implements PickupRequestStore {
  FirestorePickupRequestRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  static const String requestsCollection = 'pickupRequests';
  static const String locksCollection = 'activePickupRequests';
  static const String allocationsCollection = 'allocations';
  static const String donationPrivateCollection = 'donationPrivate';
  static const String approvedNgosSubcollection = 'approvedNgos';
  static const String requestPrivateCollection = 'pickupRequestPrivate';
  static const String codeAttemptsCollection = 'pickupCodeAttempts';
  static const String eventsCollection = 'pickupEvents';
  static const String notificationsCollection = 'notifications';
  static const String distributionsCollection = 'distributionRecords';
  static const String donationsCollection = 'donations';

  CollectionReference<Map<String, dynamic>> _collection(String name) =>
      _firestore.collection(name);

  DocumentReference<Map<String, dynamic>> _requestRef(String id) =>
      _collection(requestsCollection).doc(id);

  DocumentReference<Map<String, dynamic>> _donationRef(String id) =>
      _collection(donationsCollection).doc(id);

  DocumentReference<Map<String, dynamic>> _lockRef(
    String donationId,
    String ngoUid,
  ) => _collection(locksCollection).doc(pickupLockKey(donationId, ngoUid));

  DocumentReference<Map<String, dynamic>> _markerRef(
    String donationId,
    String ngoUid,
  ) =>
      _collection(donationPrivateCollection)
          .doc(donationId)
          .collection(approvedNgosSubcollection)
          .doc(ngoUid);

  @override
  Future<void> applyChanges(PickupSyncBatch batch) async {
    // 1. Record entered pickup-code attempts first, each in its
    //    own transaction, so a wrong code counts even though the
    //    collection below is then refused.
    final preRecorded = <String>{};
    for (final change in batch.requestChanges) {
      final entered = batch.enteredPickupCodeByRequestId[change.after.id];
      if (entered == null ||
          !PickupWorkflowPlanner.isPickupCodeAttemptChange(change)) {
        continue;
      }
      await _recordCodeAttempt(batch, change.after.id, entered);
      preRecorded.add(change.after.id);
    }

    // 2. One transaction for everything else.
    await _firestore.runTransaction((transaction) async {
      final state = PickupWorkflowState();
      // Which documents already exist, so encoders write a server
      // timestamp only for genuinely new documents and preserve
      // the stored createdAt on updates (a full-document set
      // would otherwise change it and fail the rules).
      final existingRequests = <String>{};
      final existingLocks = <String>{};
      final existingAllocations = <String>{};
      final existingDonationPrivate = <String>{};
      final existingMarkers = <String>{};
      final existingRequestPrivate = <String>{};
      final existingDistributions = <String>{};
      // Legacy Phase 5 donations with no Phase 6 counter keys:
      // a request creation must write the workflow fields in the
      // same transaction so the donation gains counters.
      final legacyDonations = <String>{};

      Future<void> readDonation(String id) async {
        if (state.donations.containsKey(id)) return;
        final snapshot = await transaction.get(_donationRef(id));
        final data = snapshot.data();
        if (data != null) {
          state.donations[id] = donationModelFromFirestoreDocument(id, data);
          if (!data.containsKey('remainingQuantity') ||
              !data.containsKey('allocatedQuantity') ||
              !data.containsKey('reservedQuantity') ||
              !data.containsKey('collectedQuantity')) {
            legacyDonations.add(id);
          }
        }
      }

      Future<void> readRequest(String id) async {
        if (state.requests.containsKey(id)) return;
        final snapshot = await transaction.get(_requestRef(id));
        final data = snapshot.data();
        if (data != null) {
          existingRequests.add(id);
          state.requests[id] = _requestFromDocument(id, data);
        }
      }

      // Donations and requests named by the batch, plus the ones
      // events/notifications refer to (for scope derivation).
      for (final change in batch.requestChanges) {
        await readDonation(change.after.donationId);
        await readRequest(change.after.id);
      }
      for (final change in batch.donationChanges) {
        await readDonation(change.after.id);
      }
      for (final event in batch.events) {
        await readDonation(event.donationId);
        if (event.requestId.isNotEmpty) await readRequest(event.requestId);
      }
      for (final notification in batch.notifications) {
        if (notification.relatedDonationId.isNotEmpty) {
          await readDonation(notification.relatedDonationId);
        }
        if (notification.relatedRequestId.isNotEmpty) {
          await readRequest(notification.relatedRequestId);
        }
      }

      // Side records for every changing request, read only where
      // the transition needs them. An NGO actor never reads
      // pickupRequestPrivate or donationPrivate here: the rules
      // deny the code document to the NGO outright, and the
      // collect rule compares the pre-recorded attempt against
      // the private code server-side.
      for (final change in batch.requestChanges) {
        final after = change.after;
        final before = change.before;
        final isCreate = before == null;
        final toStatus = after.status;
        final fromStatus = before?.status;
        final needsLock =
            isCreate ||
            toStatus == PickupRequestStatus.approved ||
            toStatus == PickupRequestStatus.rejected ||
            toStatus == PickupRequestStatus.cancelled ||
            toStatus == PickupRequestStatus.expired ||
            toStatus == PickupRequestStatus.delivered;
        if (needsLock) {
          final lockSnapshot = await transaction.get(
            _lockRef(after.donationId, after.ngoId),
          );
          final lockData = lockSnapshot.data();
          if (lockData != null) {
            existingLocks.add(pickupLockKey(after.donationId, after.ngoId));
            state.locks[pickupLockKey(after.donationId, after.ngoId)] =
                _lockFromDocument(after.donationId, after.ngoId, lockData);
          }
        }
        final needsAllocation =
            toStatus == PickupRequestStatus.approved ||
            (fromStatus?.holdsAllocation ?? false);
        if (needsAllocation) {
          final allocationSnapshot = await transaction.get(
            _collection(allocationsCollection).doc(after.id),
          );
          final allocationData = allocationSnapshot.data();
          if (allocationData != null) {
            existingAllocations.add(after.id);
            state.allocations[after.id] = _allocationFromDocument(
              after.id,
              allocationData,
            );
          }
        }
        final needsMarker =
            toStatus == PickupRequestStatus.approved ||
            toStatus == PickupRequestStatus.scheduled ||
            toStatus == PickupRequestStatus.cancelled ||
            toStatus == PickupRequestStatus.expired ||
            toStatus == PickupRequestStatus.delivered ||
            toStatus == PickupRequestStatus.rejected;
        if (needsMarker) {
          final markerSnapshot = await transaction.get(
            _markerRef(after.donationId, after.ngoId),
          );
          final markerData = markerSnapshot.data();
          if (markerData != null) {
            existingMarkers.add(pickupLockKey(after.donationId, after.ngoId));
            state.markers[pickupLockKey(after.donationId, after.ngoId)] =
                _markerFromDocument(after.donationId, after.ngoId, markerData);
          }
        }
        final isDonorConfirm =
            batch.actor.role == 'Donor' &&
            toStatus == PickupRequestStatus.scheduled &&
            fromStatus != PickupRequestStatus.collected;
        if (isDonorConfirm &&
            !state.donationPrivate.containsKey(after.donationId)) {
          final privateSnapshot = await transaction.get(
            _collection(donationPrivateCollection).doc(after.donationId),
          );
          final privateData = privateSnapshot.data();
          if (privateData != null) {
            existingDonationPrivate.add(after.donationId);
            state.donationPrivate[after.donationId] =
                _donationPrivateFromDocument(after.donationId, privateData);
          }
        }
        final isCodeAttempt =
            PickupWorkflowPlanner.isPickupCodeAttemptChange(change) &&
            batch.enteredPickupCodeByRequestId.containsKey(after.id);
        final isCodeFail =
            fromStatus == PickupRequestStatus.scheduled &&
            toStatus == PickupRequestStatus.scheduled &&
            before != null &&
            after.failedCodeAttempts > before.failedCodeAttempts;
        // Only a donor confirmation reads the private code
        // document. An NGO collect / wrong-code batch reads the
        // attempt record only; the rules compare the code.
        if (isDonorConfirm) {
          final requestPrivateSnapshot = await transaction.get(
            _collection(requestPrivateCollection).doc(after.id),
          );
          final requestPrivateData = requestPrivateSnapshot.data();
          if (requestPrivateData != null) {
            existingRequestPrivate.add(after.id);
            state.requestPrivate[after.id] = _requestPrivateFromDocument(
              after.id,
              requestPrivateData,
            );
          }
        }
        if (isCodeAttempt || isCodeFail || isDonorConfirm) {
          final attemptSnapshot = await transaction.get(
            _collection(codeAttemptsCollection).doc(after.id),
          );
          final attemptData = attemptSnapshot.data();
          if (attemptData != null) {
            state.attempts[after.id] = _attemptFromDocument(
              after.id,
              attemptData,
            );
          }
        }
        if (toStatus == PickupRequestStatus.delivered) {
          final distributionSnapshot = await transaction.get(
            _collection(distributionsCollection).doc(after.id),
          );
          final distributionData = distributionSnapshot.data();
          if (distributionData != null) {
            existingDistributions.add(after.id);
            state.distributions[after.id] = _distributionFromDocument(
              after.id,
              distributionData,
            );
          }
        }
      }

      // Existing event/notification IDs, for duplicate refusal.
      for (final event in batch.events) {
        final snapshot = await transaction.get(
          _collection(eventsCollection).doc(event.id),
        );
        final data = snapshot.data();
        if (data != null) {
          state.events[event.id] = _eventFromDocument(event.id, data);
        }
      }
      for (final notification in batch.notifications) {
        final snapshot = await transaction.get(
          _collection(notificationsCollection).doc(notification.id),
        );
        final data = snapshot.data();
        if (data != null) {
          state.notifications[notification.id] = _notificationFromDocument(
            notification.id,
            data,
          );
        }
      }

      final planned = PickupWorkflowPlanner.apply(
        state,
        batch,
        preRecordedCodeRequestIds: preRecorded,
        // An NGO actor's code is compared by the collect rule
        // against the private document it may never read.
        pickupCodeCheckedByRules: batch.actor.role == 'NGO',
      );

      // ---- Writes (touched records only). ----
      for (final id in planned.touchedRequestIds) {
        transaction.set(
          _requestRef(id),
          _requestToDocument(
            planned.requests[id]!,
            isNew: !existingRequests.contains(id),
          ),
        );
      }
      final donationWrites = <String>{...planned.touchedDonationIds};
      // A legacy donation (no counter keys) gains its counters in
      // the request-creation transaction, so the request-create
      // rule can check the after-state remaining quantity. An
      // explicit persistWorkflow: false change still wins.
      for (final change in batch.requestChanges) {
        if (change.before != null) continue;
        final donationId = change.after.donationId;
        final suppressed = batch.donationChanges.any(
          (c) => c.after.id == donationId && !c.persistWorkflow,
        );
        if (legacyDonations.contains(donationId) && !suppressed) {
          donationWrites.add(donationId);
        }
      }
      for (final id in donationWrites) {
        // Workflow fields only: a pickup batch never rewrites
        // listing content. Phase 8: name the single causing
        // request so rules can verify the exact counter delta;
        // moderation fields are written only when they change.
        final beforeDonation = state.donations[id];
        final afterDonation = planned.donations[id]!;
        final moderationTouched =
            beforeDonation == null ||
            beforeDonation.moderationReason != afterDonation.moderationReason ||
            beforeDonation.statusBeforeReview !=
                afterDonation.statusBeforeReview ||
            beforeDonation.cancelledByAdmin != afterDonation.cancelledByAdmin;
        final causing = batch.requestChanges
            .where((c) => c.after.donationId == id)
            .toList();
        transaction.update(
          _donationRef(id),
          _donationWorkflowToDocument(
            afterDonation,
            includeModeration: moderationTouched,
            lastWorkflowRequestId: causing.length == 1
                ? causing.single.after.id
                : null,
            // Phase 7: only a cancel clears image references in a
            // workflow write; every other workflow update leaves
            // imageRefs to the owner's content writes, so it can
            // never resurrect removed refs or drop uploaded ones.
            clearImageRefs:
                planned.donations[id]!.status == DonationStatus.cancelled &&
                planned.donations[id]!.imageRefs.isEmpty &&
                (state.donations[id]?.imageRefs.isNotEmpty ?? false),
          ),
        );
      }
      for (final key in planned.touchedLockKeys) {
        final record = planned.locks[key]!;
        transaction.set(
          _collection(locksCollection).doc(key),
          _lockToDocument(record, isNew: !existingLocks.contains(key)),
        );
      }
      for (final id in planned.touchedAllocationIds) {
        transaction.set(
          _collection(allocationsCollection).doc(id),
          _allocationToDocument(
            planned.allocations[id]!,
            isNew: !existingAllocations.contains(id),
          ),
        );
      }
      for (final id in planned.touchedDonationPrivateIds) {
        transaction.set(
          _collection(donationPrivateCollection).doc(id),
          _donationPrivateToDocument(
            planned.donationPrivate[id]!,
            isNew: !existingDonationPrivate.contains(id),
          ),
        );
      }
      for (final key in planned.touchedMarkerKeys) {
        final record = planned.markers[key]!;
        transaction.set(
          _markerRef(record.donationId, record.ngoUid),
          _markerToDocument(record),
        );
      }
      for (final id in planned.touchedRequestPrivateIds) {
        transaction.set(
          _collection(requestPrivateCollection).doc(id),
          _requestPrivateToDocument(
            planned.requestPrivate[id]!,
            isNew: !existingRequestPrivate.contains(id),
          ),
        );
      }
      for (final id in planned.touchedAttemptIds) {
        transaction.set(
          _collection(codeAttemptsCollection).doc(id),
          _attemptToDocument(planned.attempts[id]!),
        );
      }
      for (final id in planned.touchedDistributionIds) {
        transaction.set(
          _collection(distributionsCollection).doc(id),
          _distributionToDocument(
            planned.distributions[id]!,
            isNew: !existingDistributions.contains(id),
          ),
        );
      }
      for (final id in planned.touchedEventIds) {
        transaction.set(
          _collection(eventsCollection).doc(id),
          _eventToDocument(planned.events[id]!),
        );
      }
      for (final id in planned.touchedNotificationIds) {
        transaction.set(
          _collection(notificationsCollection).doc(id),
          _notificationToDocument(planned.notifications[id]!),
        );
      }
    });
  }

  /// Transactionally increments `pickupCodeAttempts/{requestId}`,
  /// refusing before the increment when the code is locked. The
  /// attempt remains recorded when the main transaction then
  /// refuses a wrong code. The NGO never reads the private code
  /// document here; the attempt record alone carries the count.
  Future<void> _recordCodeAttempt(
    PickupSyncBatch batch,
    String requestId,
    String enteredCode,
  ) async {
    await _firestore.runTransaction((transaction) async {
      final state = PickupWorkflowState();
      final requestSnapshot = await transaction.get(_requestRef(requestId));
      final requestData = requestSnapshot.data();
      if (requestData != null) {
        state.requests[requestId] = _requestFromDocument(
          requestId,
          requestData,
        );
      }
      final attemptSnapshot = await transaction.get(
        _collection(codeAttemptsCollection).doc(requestId),
      );
      final attemptData = attemptSnapshot.data();
      if (attemptData != null) {
        state.attempts[requestId] = _attemptFromDocument(
          requestId,
          attemptData,
        );
      }
      final record = PickupWorkflowPlanner.recordCodeAttempt(
        state,
        batch,
        requestId,
        enteredCode,
        pickupCodeCheckedByRules: true,
      );
      transaction.set(
        _collection(codeAttemptsCollection).doc(requestId),
        _attemptToDocument(record),
      );
    });
  }

  @override
  Future<PickupDataSnapshot> loadForUser(UserModel actor) async {
    if (actor.role != 'Donor' && actor.role != 'NGO' && actor.role != 'Admin') {
      throw StateError('A signed-in donor, NGO or admin is required.');
    }
    final state = PickupWorkflowState();

    // Phase 4 (performance): the independent collection queries
    // run concurrently instead of as a serial chain, events and
    // notifications are capped to the newest window (see
    // maxLoadedPickupEvents / maxLoadedNotifications), and the
    // per-document gets below are batched with Future.wait
    // instead of one round trip per document.
    //
    // Index note: the donor/NGO event and notification queries
    // combine an equality filter with orderBy on a second field,
    // which needs the composite indexes declared in
    // firestore.indexes.json (pickupEvents donorUid/ngoUid +
    // eventAt desc; notifications recipientUid/recipientRole +
    // createdAt desc). The admin event query is orderBy-only
    // (single-field, no composite). Requests stay uncapped:
    // counts and allocation accounting read the full set.
    final requestQuery = switch (actor.role) {
      'Donor' => _collection(
        requestsCollection,
      ).where('donorUid', isEqualTo: actor.id),
      'NGO' => _collection(
        requestsCollection,
      ).where('ngoUid', isEqualTo: actor.id),
      _ => _collection(requestsCollection),
    };
    final eventQuery = switch (actor.role) {
      'Donor' =>
        _collection(eventsCollection)
            .where('donorUid', isEqualTo: actor.id)
            .orderBy('eventAt', descending: true)
            .limit(maxLoadedPickupEvents),
      'NGO' =>
        _collection(eventsCollection)
            .where('ngoUid', isEqualTo: actor.id)
            .orderBy('eventAt', descending: true)
            .limit(maxLoadedPickupEvents),
      _ => _collection(
        eventsCollection,
      ).orderBy('eventAt', descending: true).limit(maxLoadedPickupEvents),
    };
    // Failed attempts derive from the attempt records (the
    // NGO-writable count), not the donor-written private field.
    // Donor/admin only; an NGO never reads them.
    final attemptQuery = switch (actor.role) {
      'Admin' => _collection(codeAttemptsCollection),
      'Donor' => _collection(
        codeAttemptsCollection,
      ).where('donorUid', isEqualTo: actor.id),
      _ => null,
    };

    final results = await Future.wait([
      requestQuery.get(),
      eventQuery.get(),
      _collection(notificationsCollection)
          .where('recipientUid', isEqualTo: actor.id)
          .orderBy('createdAt', descending: true)
          .limit(maxLoadedNotifications)
          .get(),
      if (actor.role == 'Admin')
        _collection(notificationsCollection)
            .where('recipientRole', isEqualTo: 'Admin')
            .orderBy('createdAt', descending: true)
            .limit(maxLoadedNotifications)
            .get(),
      if (attemptQuery != null) attemptQuery.get(),
    ]);
    var resultIndex = 0;
    for (final doc in results[resultIndex++].docs) {
      state.requests[doc.id] = _requestFromDocument(doc.id, doc.data());
    }
    for (final doc in results[resultIndex++].docs) {
      state.events[doc.id] = _eventFromDocument(doc.id, doc.data());
    }
    // Own notifications, plus role-addressed ones for an admin.
    // Each query is capped; the planner snapshot caps the merged
    // set to the same newest window.
    final notificationSnapshots = actor.role == 'Admin' ? 2 : 1;
    for (var i = 0; i < notificationSnapshots; i++) {
      for (final doc in results[resultIndex++].docs) {
        state.notifications[doc.id] = _notificationFromDocument(
          doc.id,
          doc.data(),
        );
      }
    }
    if (attemptQuery != null) {
      for (final doc in results[resultIndex++].docs) {
        state.attempts[doc.id] = _attemptFromDocument(doc.id, doc.data());
      }
    }

    // Referenced donations (requests + events), fetched in one
    // batch. These duplicate donations loadDonations may already
    // have cached, but the pickup snapshot must carry the
    // current workflow counters/status (a referenced donation
    // may no longer be in the browse/own list loadDonations
    // reads), so they are re-read rather than served stale.
    final donationIds = <String>{
      for (final r in state.requests.values) r.donationId,
      for (final e in state.events.values) e.event.donationId,
    }.toList();
    final donationSnapshots = await Future.wait([
      for (final id in donationIds) _donationRef(id).get(),
    ]);
    for (var i = 0; i < donationIds.length; i++) {
      final data = donationSnapshots[i].data();
      if (data != null) {
        state.donations[donationIds[i]] = donationModelFromFirestoreDocument(
          donationIds[i],
          data,
        );
      }
    }
    // Event donation names come from the donation document (the
    // event document itself does not store the name).
    for (final entry in state.events.entries.toList()) {
      final record = entry.value;
      final donation = state.donations[record.event.donationId];
      if (donation != null && record.event.donationName.isEmpty) {
        state.events[entry.key] = PickupEventRecord(
          event: record.event.copyWith(donationName: donation.foodName),
          donorUid: record.donorUid,
          ngoUid: record.ngoUid,
          quantity: record.quantity,
        );
      }
    }

    // Private details, merged by the planner snapshot only where
    // the actor may see them.
    if (actor.role == 'NGO') {
      // Instructions from donationPrivate, only for requests that
      // hold an allocation; the code document is never read.
      final eligibleDonationIds = <String>{
        for (final r in state.requests.values)
          if (r.status.holdsAllocation) r.donationId,
      }.toList();
      final privateSnapshots = await Future.wait([
        for (final id in eligibleDonationIds)
          _collection(donationPrivateCollection)
              .doc(id)
              .get()
              .then<DocumentSnapshot<Map<String, dynamic>>?>(
                (snapshot) => snapshot,
                onError: (Object e) {
                  // No active marker (or not yet confirmed):
                  // instructions simply stay empty for this
                  // donation. Non-Firebase errors still surface.
                  if (e is FirebaseException) return null;
                  throw e;
                },
              ),
      ]);
      for (var i = 0; i < eligibleDonationIds.length; i++) {
        final data = privateSnapshots[i]?.data();
        if (data != null) {
          state.donationPrivate[eligibleDonationIds[i]] =
              _donationPrivateFromDocument(eligibleDonationIds[i], data);
        }
      }
    } else {
      final requestIds = state.requests.keys.toList();
      final privateDonationIds = <String>{
        for (final r in state.requests.values) r.donationId,
      }.toList();
      // Request-private (code/instructions) and donation-private
      // gets are independent: one batch for both sets.
      final privateResults = await Future.wait([
        Future.wait([
          for (final id in requestIds)
            _collection(requestPrivateCollection).doc(id).get(),
        ]),
        Future.wait([
          for (final id in privateDonationIds)
            _collection(donationPrivateCollection).doc(id).get(),
        ]),
      ]);
      final requestPrivateSnapshots = privateResults[0];
      for (var i = 0; i < requestIds.length; i++) {
        final data = requestPrivateSnapshots[i].data();
        if (data != null) {
          state.requestPrivate[requestIds[i]] = _requestPrivateFromDocument(
            requestIds[i],
            data,
          );
        }
      }
      final donationPrivateSnapshots = privateResults[1];
      for (var i = 0; i < privateDonationIds.length; i++) {
        final data = donationPrivateSnapshots[i].data();
        if (data != null) {
          state.donationPrivate[privateDonationIds[i]] =
              _donationPrivateFromDocument(privateDonationIds[i], data);
        }
      }
    }

    return PickupWorkflowPlanner.snapshotForUser(state, actor);
  }

  @override
  Future<void> markNotificationRead({
    required UserModel actor,
    required String notificationId,
    required DateTime readAt,
  }) async {
    final ref = _collection(notificationsCollection).doc(notificationId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      final data = snapshot.data();
      if (data == null) throw StateError('Notification not found.');
      final notification = _notificationFromDocument(notificationId, data);
      final allowed =
          notification.recipientId == actor.id ||
          (actor.role == 'Admin' && notification.isRoleAddressed);
      if (!allowed) {
        throw StateError('You can only update your own notifications.');
      }
      if (notification.isRead) return;
      // Rules require readAt == request.time.
      transaction.update(ref, {'readAt': FieldValue.serverTimestamp()});
    });
  }

  @override
  Future<void> markAllNotificationsRead({
    required UserModel actor,
    required DateTime readAt,
  }) async {
    final refs = <DocumentReference<Map<String, dynamic>>>[];
    final own = await _collection(notificationsCollection)
        .where('recipientUid', isEqualTo: actor.id)
        .get();
    refs.addAll(
      own.docs.where((d) => d.data()['readAt'] == null).map((d) => d.reference),
    );
    if (actor.role == 'Admin') {
      final role = await _collection(notificationsCollection)
          .where('recipientRole', isEqualTo: 'Admin')
          .get();
      refs.addAll(
        role.docs
            .where((d) => d.data()['readAt'] == null)
            .map((d) => d.reference),
      );
    }
    // Write batches are capped at 500 operations.
    for (var start = 0; start < refs.length; start += 450) {
      final batch = _firestore.batch();
      for (final ref in refs.skip(start).take(450)) {
        batch.update(ref, {'readAt': FieldValue.serverTimestamp()});
      }
      await batch.commit();
    }
  }

  // -------------------------------------------------------------------------
  // Document encoding/decoding. Field names follow the schema
  // contract exactly.
  // -------------------------------------------------------------------------

  static DateTime? _readDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static Timestamp? _timestamp(DateTime? value) =>
      value == null ? null : Timestamp.fromDate(value);

  /// Rules require createdAt == request.time on create; on update
  /// the stored value is preserved exactly so the full-document
  /// set does not change it.
  static Object _createdAt(DateTime value, {required bool isNew}) =>
      isNew ? FieldValue.serverTimestamp() : Timestamp.fromDate(value);

  Map<String, dynamic> _requestToDocument(
    PickupRequestModel r, {
    required bool isNew,
  }) {
    // Never pickupInstructions or pickupCode here (BR-15, FR-44).
    return {
      'donationId': r.donationId,
      'donorUid': r.donorId,
      'ngoUid': r.ngoId,
      'donationName': r.donationName,
      'ngoName': r.ngoName,
      'ngoContact': r.ngoContact,
      'requestedQuantity': r.requestedQuantity,
      'unit': r.unit,
      'proposedPickupTime': Timestamp.fromDate(r.proposedPickupTime),
      'confirmedPickupTime': _timestamp(r.confirmedPickupTime),
      'status': r.status.name,
      'message': r.message,
      'reason': r.decisionReason,
      'collectedQuantity': r.collectedQuantity,
      'collectedAt': _timestamp(r.collectedAt),
      'deliveredAt': _timestamp(r.deliveredAt),
      'distributedQuantity': r.distributedQuantity,
      'beneficiaryCount': r.beneficiaryCount,
      'distributionNote': r.distributionNote,
      'rescheduleProposal': r.rescheduleProposal == null
          ? null
          : {
              'proposedTime': Timestamp.fromDate(
                r.rescheduleProposal!.proposedTime,
              ),
              'proposedByRole': r.rescheduleProposal!.proposedByRole,
              'proposedById': r.rescheduleProposal!.proposedById,
              'proposedByName': r.rescheduleProposal!.proposedByName,
              'createdAt': Timestamp.fromDate(r.rescheduleProposal!.createdAt),
              'reason': r.rescheduleProposal!.reason,
            },
      'noShowReport': r.noShowReport == null
          ? null
          : {
              'reportedByRole': r.noShowReport!.reportedByRole,
              'reportedById': r.noShowReport!.reportedById,
              'reportedAt': Timestamp.fromDate(r.noShowReport!.reportedAt),
              'notes': r.noShowReport!.notes,
            },
      'expiredAt': _timestamp(r.expiredAt),
      'collectionRejection': r.collectionRejection == null
          ? null
          : {
              'reason': r.collectionRejection!.reason.name,
              'recordedAt': Timestamp.fromDate(
                r.collectionRejection!.recordedAt,
              ),
              'note': r.collectionRejection!.note,
            },
      'remainingAfterDistribution': r.remainingAfterDistribution,
      'distributionException': r.distributionException?.name,
      'statusBeforeDispute': r.statusBeforeDispute?.name,
      'handover': r.handover == null
          ? null
          : {
              'method': r.handover!.method.name,
              'confirmedAt': Timestamp.fromDate(r.handover!.confirmedAt),
              'confirmedById': r.handover!.confirmedById,
              'reason': r.handover!.reason,
            },
      'createdAt': _createdAt(r.createdAt, isNew: isNew),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  PickupRequestModel _requestFromDocument(
    String id,
    Map<String, dynamic> data,
  ) {
    Map<String, dynamic>? nested(String key) {
      final value = data[key];
      return value is Map ? Map<String, dynamic>.from(value) : null;
    }

    final proposal = nested('rescheduleProposal');
    final noShow = nested('noShowReport');
    final rejection = nested('collectionRejection');
    final handover = nested('handover');
    return PickupRequestModel(
      id: id,
      donationId: data['donationId'] as String? ?? '',
      donorId: data['donorUid'] as String? ?? '',
      donationName: data['donationName'] as String? ?? '',
      ngoId: data['ngoUid'] as String? ?? '',
      ngoName: data['ngoName'] as String? ?? '',
      ngoContact: data['ngoContact'] as String? ?? '',
      requestedQuantity: (data['requestedQuantity'] as num?)?.toDouble() ?? 0,
      unit: data['unit'] as String? ?? 'portions',
      proposedPickupTime:
          _readDate(data['proposedPickupTime']) ?? DateTime.now(),
      status: PickupRequestStatusX.parse(data['status']),
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      message: data['message'] as String? ?? '',
      decisionReason: data['reason'] as String? ?? '',
      confirmedPickupTime: _readDate(data['confirmedPickupTime']),
      collectedQuantity: (data['collectedQuantity'] as num?)?.toDouble(),
      collectedAt: _readDate(data['collectedAt']),
      deliveredAt: _readDate(data['deliveredAt']),
      distributedQuantity: (data['distributedQuantity'] as num?)?.toDouble(),
      beneficiaryCount: (data['beneficiaryCount'] as num?)?.toInt(),
      distributionNote: data['distributionNote'] as String? ?? '',
      rescheduleProposal: proposal == null
          ? null
          : RescheduleProposal(
              proposedTime:
                  _readDate(proposal['proposedTime']) ?? DateTime.now(),
              proposedByRole: proposal['proposedByRole'] as String? ?? '',
              proposedById: proposal['proposedById'] as String? ?? '',
              proposedByName: proposal['proposedByName'] as String? ?? '',
              createdAt: _readDate(proposal['createdAt']) ?? DateTime.now(),
              reason: proposal['reason'] as String? ?? '',
            ),
      noShowReport: noShow == null
          ? null
          : NoShowReport(
              reportedByRole: noShow['reportedByRole'] as String? ?? '',
              reportedById: noShow['reportedById'] as String? ?? '',
              reportedAt: _readDate(noShow['reportedAt']) ?? DateTime.now(),
              notes: noShow['notes'] as String? ?? '',
            ),
      expiredAt: _readDate(data['expiredAt']),
      collectionRejection: rejection == null
          ? null
          : CollectionRejection(
              reason: CollectionRejectionReason.values.firstWhere(
                (r) => r.name == rejection['reason'],
                orElse: () =>
                    throw const FormatException('Unknown rejection reason.'),
              ),
              recordedAt: _readDate(rejection['recordedAt']) ?? DateTime.now(),
              note: rejection['note'] as String? ?? '',
            ),
      remainingAfterDistribution: (data['remainingAfterDistribution'] as num?)
          ?.toDouble(),
      distributionException: data['distributionException'] == null
          ? null
          : DistributionException.values.firstWhere(
              (e) => e.name == data['distributionException'],
              orElse: () => throw const FormatException(
                'Unknown distribution exception.',
              ),
            ),
      statusBeforeDispute: data['statusBeforeDispute'] == null
          ? null
          : PickupRequestStatusX.parse(data['statusBeforeDispute']),
      handover: handover == null
          ? null
          : HandoverConfirmation(
              method: HandoverMethod.values.firstWhere(
                (m) => m.name == handover['method'],
                orElse: () =>
                    throw const FormatException('Unknown handover method.'),
              ),
              confirmedAt: _readDate(handover['confirmedAt']) ?? DateTime.now(),
              confirmedById: handover['confirmedById'] as String? ?? '',
              reason: handover['reason'] as String? ?? '',
            ),
    );
  }

  Map<String, dynamic> _donationWorkflowToDocument(
    DonationModel d, {
    bool clearImageRefs = false,
    bool includeModeration = false,
    String? lastWorkflowRequestId,
  }) {
    return {
      if (clearImageRefs) 'imageRefs': <String>[],
      'status': d.status.name,
      'allocatedQuantity': d.allocatedQuantity,
      'reservedQuantity': d.reservedQuantity,
      'collectedQuantity': d.collectedQuantity,
      'remainingQuantity': d.remainingQuantity,
      'expiredAt': _timestamp(d.expiredAt),
      if (includeModeration) 'moderationReason': d.moderationReason,
      if (includeModeration) 'statusBeforeReview': d.statusBeforeReview?.name,
      if (includeModeration) 'cancelledByAdmin': d.cancelledByAdmin,
      'cancellationReason': d.cancellationReason,
      'lastWorkflowRequestId': lastWorkflowRequestId,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  Map<String, dynamic> _lockToDocument(
    PickupActiveLockRecord r, {
    required bool isNew,
  }) => {
    'donationId': r.donationId,
    'donorUid': r.donorUid,
    'ngoUid': r.ngoUid,
    'requestId': r.requestId,
    'status': r.status,
    'createdAt': _createdAt(r.createdAt, isNew: isNew),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  PickupActiveLockRecord _lockFromDocument(
    String donationId,
    String ngoUid,
    Map<String, dynamic> data,
  ) {
    return PickupActiveLockRecord(
      donationId: data['donationId'] as String? ?? donationId,
      donorUid: data['donorUid'] as String? ?? '',
      ngoUid: data['ngoUid'] as String? ?? ngoUid,
      requestId: data['requestId'] as String? ?? '',
      status: data['status'] as String? ?? 'released',
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _allocationToDocument(
    PickupAllocationRecord r, {
    required bool isNew,
  }) => {
    'donationId': r.donationId,
    'donorUid': r.donorUid,
    'ngoUid': r.ngoUid,
    'reservedQuantity': r.reservedQuantity,
    'collectedQuantity': r.collectedQuantity,
    'status': r.status,
    'createdAt': _createdAt(r.createdAt, isNew: isNew),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  PickupAllocationRecord _allocationFromDocument(
    String requestId,
    Map<String, dynamic> data,
  ) {
    return PickupAllocationRecord(
      requestId: requestId,
      donationId: data['donationId'] as String? ?? '',
      donorUid: data['donorUid'] as String? ?? '',
      ngoUid: data['ngoUid'] as String? ?? '',
      reservedQuantity: (data['reservedQuantity'] as num?)?.toDouble() ?? 0,
      collectedQuantity: (data['collectedQuantity'] as num?)?.toDouble() ?? 0,
      status: data['status'] as String? ?? 'active',
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _donationPrivateToDocument(
    DonationPrivateRecord r, {
    required bool isNew,
  }) => {
    'donorUid': r.donorUid,
    'exactAddress': r.exactAddress,
    'pickupInstructions': r.pickupInstructions,
    'donorContact': r.donorContact,
    'createdAt': _createdAt(r.createdAt, isNew: isNew),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  DonationPrivateRecord _donationPrivateFromDocument(
    String donationId,
    Map<String, dynamic> data,
  ) {
    return DonationPrivateRecord(
      donationId: donationId,
      donorUid: data['donorUid'] as String? ?? '',
      exactAddress: data['exactAddress'] as String? ?? '',
      pickupInstructions: data['pickupInstructions'] as String? ?? '',
      donorContact: data['donorContact'] as String? ?? '',
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _markerToDocument(ApprovedNgoMarkerRecord r) => {
    'requestId': r.requestId,
    'active': r.active,
    'approvedAt': Timestamp.fromDate(r.approvedAt),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  ApprovedNgoMarkerRecord _markerFromDocument(
    String donationId,
    String ngoUid,
    Map<String, dynamic> data,
  ) {
    return ApprovedNgoMarkerRecord(
      donationId: donationId,
      ngoUid: ngoUid,
      requestId: data['requestId'] as String? ?? '',
      active: data['active'] as bool? ?? false,
      approvedAt: _readDate(data['approvedAt']) ?? DateTime.now(),
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _requestPrivateToDocument(
    PickupRequestPrivateRecord r, {
    required bool isNew,
  }) => {
    'donationId': r.donationId,
    'donorUid': r.donorUid,
    'ngoUid': r.ngoUid,
    'pickupCode': r.pickupCode,
    'failedCodeAttempts': r.failedCodeAttempts,
    'pickupInstructions': r.pickupInstructions,
    'createdAt': _createdAt(r.createdAt, isNew: isNew),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  PickupRequestPrivateRecord _requestPrivateFromDocument(
    String requestId,
    Map<String, dynamic> data,
  ) {
    return PickupRequestPrivateRecord(
      requestId: requestId,
      donationId: data['donationId'] as String? ?? '',
      donorUid: data['donorUid'] as String? ?? '',
      ngoUid: data['ngoUid'] as String? ?? '',
      pickupCode: data['pickupCode'] as String? ?? '',
      failedCodeAttempts: (data['failedCodeAttempts'] as num?)?.toInt() ?? 0,
      pickupInstructions: data['pickupInstructions'] as String? ?? '',
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _attemptToDocument(PickupCodeAttemptRecord r) => {
    'donationId': r.donationId,
    'donorUid': r.donorUid,
    'ngoUid': r.ngoUid,
    'attemptedCode': r.attemptedCode,
    'attemptCount': r.attemptCount,
    'updatedAt': FieldValue.serverTimestamp(),
  };

  PickupCodeAttemptRecord _attemptFromDocument(
    String requestId,
    Map<String, dynamic> data,
  ) {
    return PickupCodeAttemptRecord(
      requestId: requestId,
      donationId: data['donationId'] as String? ?? '',
      donorUid: data['donorUid'] as String? ?? '',
      ngoUid: data['ngoUid'] as String? ?? '',
      attemptedCode: data['attemptedCode'] as String? ?? '',
      attemptCount: (data['attemptCount'] as num?)?.toInt() ?? 0,
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _distributionToDocument(
    PickupDistributionRecord r, {
    required bool isNew,
  }) => {
    'donationId': r.donationId,
    'donorUid': r.donorUid,
    'ngoUid': r.ngoUid,
    'quantityDistributed': r.quantityDistributed,
    'quantityRemaining': r.quantityRemaining,
    'beneficiaryCount': r.beneficiaryCount,
    'distributionAt': Timestamp.fromDate(r.distributionAt),
    'exceptionReason': r.exceptionReason,
    'note': r.note,
    'createdAt': _createdAt(r.createdAt, isNew: isNew),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  PickupDistributionRecord _distributionFromDocument(
    String requestId,
    Map<String, dynamic> data,
  ) {
    return PickupDistributionRecord(
      requestId: requestId,
      donationId: data['donationId'] as String? ?? '',
      donorUid: data['donorUid'] as String? ?? '',
      ngoUid: data['ngoUid'] as String? ?? '',
      quantityDistributed:
          (data['quantityDistributed'] as num?)?.toDouble() ?? 0,
      quantityRemaining: (data['quantityRemaining'] as num?)?.toDouble() ?? 0,
      beneficiaryCount: (data['beneficiaryCount'] as num?)?.toInt(),
      distributionAt: _readDate(data['distributionAt']) ?? DateTime.now(),
      exceptionReason: data['exceptionReason'] as String? ?? '',
      note: data['note'] as String? ?? '',
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      updatedAt: _readDate(data['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> _eventToDocument(PickupEventRecord r) {
    final e = r.event;
    return {
      'donationId': e.donationId,
      // Empty ids encode as null: the rules' donation-only branch
      // keys on requestId == null.
      'requestId': e.requestId.isEmpty ? null : e.requestId,
      'donorUid': r.donorUid,
      'ngoUid': r.ngoUid.isEmpty ? null : r.ngoUid,
      'actorUid': e.actorId,
      'actorRole': e.actorRole,
      'actorName': e.actorName,
      'eventType': e.eventType,
      'description': e.description,
      'fromStatus': e.fromStatus,
      'toStatus': e.toStatus,
      'requestFromStatus': e.requestFromStatus,
      'requestToStatus': e.requestToStatus,
      'reason': e.reason,
      'quantity': r.quantity,
      // Rules require eventAt == request.time (new document).
      'eventAt': FieldValue.serverTimestamp(),
    };
  }

  PickupEventRecord _eventFromDocument(String id, Map<String, dynamic> data) {
    return PickupEventRecord(
      event: DonationHistoryModel(
        id: id,
        donationId: data['donationId'] as String? ?? '',
        donationName: '',
        eventType: data['eventType'] as String? ?? '',
        description: data['description'] as String? ?? '',
        timestamp: _readDate(data['eventAt']) ?? DateTime.now(),
        actorName: data['actorName'] as String? ?? '',
        actorId: data['actorUid'] as String? ?? '',
        actorRole: data['actorRole'] as String? ?? '',
        fromStatus: data['fromStatus'] as String? ?? '',
        toStatus: data['toStatus'] as String? ?? '',
        reason: data['reason'] as String? ?? '',
        requestId: data['requestId'] as String? ?? '',
        requestFromStatus: data['requestFromStatus'] as String? ?? '',
        requestToStatus: data['requestToStatus'] as String? ?? '',
      ),
      donorUid: data['donorUid'] as String? ?? '',
      ngoUid: data['ngoUid'] as String? ?? '',
      quantity: (data['quantity'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> _notificationToDocument(NotificationModel n) => {
    'recipientUid': n.isRoleAddressed ? null : n.recipientId,
    'recipientRole': n.isRoleAddressed ? 'Admin' : null,
    'actorUid': n.actorId,
    'type': n.type,
    'title': n.title,
    'body': n.body,
    'relatedDonationId': n.relatedDonationId.isEmpty
        ? null
        : n.relatedDonationId,
    'relatedRequestId': n.relatedRequestId.isEmpty ? null : n.relatedRequestId,
    // Rules require createdAt == request.time (new document).
    'createdAt': FieldValue.serverTimestamp(),
    'readAt': _timestamp(n.readAt),
  };

  NotificationModel _notificationFromDocument(
    String id,
    Map<String, dynamic> data,
  ) {
    final role = data['recipientRole'] as String? ?? '';
    final recipientUid = data['recipientUid'] as String? ?? '';
    return NotificationModel(
      id: id,
      recipientId: role == 'Admin' && recipientUid.isEmpty
          ? 'role:Admin'
          : recipientUid,
      type: data['type'] as String? ?? '',
      title: data['title'] as String? ?? '',
      body: data['body'] as String? ?? '',
      createdAt: _readDate(data['createdAt']) ?? DateTime.now(),
      relatedDonationId: data['relatedDonationId'] as String? ?? '',
      relatedRequestId: data['relatedRequestId'] as String? ?? '',
      readAt: _readDate(data['readAt']),
      actorId: data['actorUid'] as String? ?? '',
      recipientRole: role,
    );
  }
}
