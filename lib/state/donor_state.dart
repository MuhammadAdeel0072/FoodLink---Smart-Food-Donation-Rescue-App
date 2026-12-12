import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../core/utils/donor_format.dart';
import '../core/utils/validators.dart';
import '../models/audit_log_model.dart';
import '../models/donation_history_model.dart';
import '../models/donation_model.dart';
import '../models/donor_type_config.dart';
import '../models/food_info.dart';
import '../models/issue_report_model.dart';
import '../models/local_attachment.dart';
import '../models/ngo_verification_model.dart';
import '../models/ngo_request_stage.dart';
import '../models/notification_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';
import '../repositories/donation_image_store.dart';
import '../repositories/donation_repository.dart';
import '../repositories/donor_type_config_repository.dart';
import '../repositories/firebase_auth_repository.dart';
import '../repositories/firestore_donation_image_store.dart';
import '../repositories/firestore_donation_repository.dart';
import '../repositories/firestore_pickup_request_repository.dart';
import '../repositories/pickup_request_repository.dart';

part 'account_workflow.dart';
part 'admin_workflow.dart';
part 'ngo_workflow.dart';

/// Central donor state for Phase 1.
///
/// Holds the in-memory repositories, the signed-in donor, and the
/// history log. All SRS business rules live here (not in the UI), so
/// Phase 2 can keep the same rules behind Firestore repositories.
///
/// A single shared instance is used by the app ([instance]); tests
/// create their own [DonorState] with fresh repositories.
class DonorState extends ChangeNotifier {
  DonorState({
    AuthRepository? auth,
    DonationRepository? donations,
    PickupRequestRepository? requests,
    DonationStore? donationStore,
    PickupRequestStore? requestStore,
    DonorTypeConfigRepository? donorTypeConfigRepository,
    this.imageStore,
    Future<Uint8List> Function(LocalAttachment photo)? photoBytesReader,
    bool seed = false,
  }) : auth = auth ?? FirebaseAuthRepository(),
       donationRepository = donations ?? InMemoryDonationRepository(),
       requestRepository = requests ?? InMemoryPickupRequestRepository(),
       donationStore = donationStore,
       requestStore = requestStore,
       donorTypeConfigRepository =
           donorTypeConfigRepository ?? FirestoreDonorTypeConfigRepository(),
       _photoBytesReader = photoBytesReader ?? _readPhotoBytes {
    if (seed) {
      // Sample data is debug/test only (Phase 8, DEC-18).
      assert(kDebugMode, 'Sample data must not seed a release build.');
      if (kDebugMode) _seedSampleData();
    }
    // Phases 5/6: with durable stores (production Firestore), load
    // the signed-in user's donations and pickup data whenever a
    // session appears, so the synchronous cache the screens read
    // reflects persisted data. Signing out clears the private
    // pickup cache (requests carry pickup instructions for the
    // approved NGO and the code for the donor).
    if (donationStore != null || requestStore != null) {
      _donationLoadSubscription = this.auth.authStateChanges.listen((user) {
        if (user == null) {
          _clearPickupCache();
        } else {
          if (_loadedPickupUid != null && _loadedPickupUid != user.id) {
            _clearPickupCache();
          }
          // Phase 4 (performance): an auth emission is not by
          // itself a reason to re-read Firestore. Profile edits
          // (name/phone/donor type/organisation fields) emit a new
          // session record for the same account, and the merged
          // auth stream can repeat a session; reloading donations
          // + pickups for each one was a full query set per
          // emission. Skip when this exact session scope (uid,
          // role, email/NGO verification, account status,
          // provisioning) already loaded successfully, or while
          // that load is still in flight. A change to any scoped
          // field — verification granted, email verified, role
          // provisioned, account suspended/reactivated — changes
          // the key and reloads, as does any emission after a
          // failed load (the key is only recorded on success).
          // Explicit refreshes (pull-to-refresh, dashboard retry)
          // call [loadDonations]/[loadPickupData] directly and
          // are never skipped by this guard.
          final key = _sessionLoadKey(user);
          if (_loadingSessionKey == key) return;
          if (_loadedSessionKey == key &&
              (donationStore == null || donationsLoaded) &&
              (requestStore == null || pickupsLoaded) &&
              donationSyncError == null &&
              pickupSyncError == null) {
            return;
          }
          unawaited(_loadPersistedData(key));
        }
      });
    }
  }

  /// The production instance: Firebase Auth + Firestore donations,
  /// no seeded sample data (DEC-18, Phase 5). Tests construct their
  /// own state with the in-memory fakes and explicit seeding.
  static final DonorState instance = DonorState(
    donationStore: FirestoreDonationRepository(),
    requestStore: FirestorePickupRequestRepository(),
    imageStore: FirestoreDonationImageStore(),
  );

  final AuthRepository auth;
  final DonationRepository donationRepository;
  final PickupRequestRepository requestRepository;

  /// Durable donation persistence (Phase 5), or null in tests that
  /// run purely in memory. Donor-initiated create/edit/publish
  /// content writes go through here.
  final DonationStore? donationStore;

  /// Durable pickup-request persistence (Phase 6), or null in tests
  /// that run purely in memory. Request transitions, allocation-
  /// driven donation status/counters, private coordination data,
  /// history events and in-app notifications sync through here in
  /// one atomic batch per user action. The in-memory request
  /// repository remains the synchronous cache (DEC-08) and, as
  /// [InMemoryPickupRequestRepository], the test fake for this
  /// store.
  final PickupRequestStore? requestStore;

  /// Donation photo storage, or null in tests that run purely in
  /// memory (photos then stay device-local, as before).
  /// Production is base64 slots in Firestore (Spark plan, no
  /// Storage bucket); tests use [InMemoryDonationImageStore].
  /// Notifications are in-app only on Spark (no FCM): the
  /// `notifications` records below are the delivery.
  final DonationImageStore? imageStore;

  /// Dynamic donor-type categories (`appConfig/donorTypes`,
  /// Phase 3). Production reads/writes Firestore; tests inject the
  /// in-memory fake.
  final DonorTypeConfigRepository donorTypeConfigRepository;

  DonorTypeConfig _donorTypeConfig = DonorTypeConfig.defaults();
  bool _donorTypeConfigLoaded = false;

  /// The cached donor-type config: built-in defaults until
  /// [loadDonorTypeConfig] completes, so registration chips render
  /// immediately and keep working when the document is absent or
  /// unreadable.
  DonorTypeConfig get donorTypeConfig => _donorTypeConfig;

  /// Loads (once, unless [force]) the donor-type config into the
  /// cache. A failed read keeps the defaults flagged as fallback —
  /// registration is never blocked by config. Returns the cache.
  Future<DonorTypeConfig> loadDonorTypeConfig({bool force = false}) async {
    if (_donorTypeConfigLoaded && !force) return _donorTypeConfig;
    try {
      _donorTypeConfig = await donorTypeConfigRepository.load();
      _donorTypeConfigLoaded = true;
    } catch (_) {
      _donorTypeConfig = DonorTypeConfig.fallback();
      // Not marked loaded: a later screen retries the real read.
    }
    notifyListeners();
    return _donorTypeConfig;
  }

  /// Admin save of the donor-type categories (batched with an
  /// `auditLogs` entry by the repository; rules require an active,
  /// email-verified Admin). Updates the cache on success.
  Future<DonorTypeConfig> saveDonorTypeConfig(
    List<DonorTypeCategory> categories, {
    required String action,
    required String details,
  }) async {
    final actor = currentDonor;
    if (actor == null || actor.role != 'Admin') {
      throw StateError('Only an administrator can manage donor types.');
    }
    final saved = await donorTypeConfigRepository.save(
      categories,
      actorUid: actor.id,
      action: action,
      details: details,
    );
    _donorTypeConfig = saved;
    _donorTypeConfigLoaded = true;
    notifyListeners();
    return saved;
  }

  final Future<Uint8List> Function(LocalAttachment photo) _photoBytesReader;

  static Future<Uint8List> _readPhotoBytes(LocalAttachment photo) =>
      XFile(photo.path).readAsBytes();

  /// Overall progress (0.0–1.0) of the donation photos currently
  /// uploading, or null when no upload is running. Screens show it
  /// so a slow upload is visible instead of silent.
  double? imageUploadProgress;

  StreamSubscription<UserModel?>? _donationLoadSubscription;

  /// Serialised chain of pending persistence writes (donation
  /// content and pickup batches share it), so a donation create
  /// always lands before a request/approval transaction that
  /// references it. Awaited via [flushDonationWrites] /
  /// [flushPickupWrites].
  Future<void> _persistenceWrites = Future<void>.value();

  /// The last donation persistence failure, if any. Surfaced instead
  /// of silently dropping a write the UI already confirmed.
  Object? donationSyncError;

  /// The last pickup persistence failure, if any. On failure the
  /// optimistic local state is reconciled by reloading the
  /// persisted snapshot (best effort).
  Object? pickupSyncError;

  /// Whether [loadDonations] has completed at least once.
  bool donationsLoaded = false;

  /// Whether [loadPickupData] has completed at least once for the
  /// signed-in user.
  bool pickupsLoaded = false;

  String? _loadedPickupUid;
  int _pickupCaptureDepth = 0;

  /// Session scope whose persisted load last completed without a
  /// sync error (see [_sessionLoadKey]), and the scope currently
  /// loading. Together they stop duplicate auth emissions from
  /// re-running the full donation + pickup query set.
  String? _loadedSessionKey;
  String? _loadingSessionKey;

  /// The fields that decide what persisted data a session may
  /// read: identity, role and both verification flags, plus
  /// account status and provisioning. Profile fields (name,
  /// phone, donor type, organisation details) are deliberately
  /// absent — editing them must not reload Firestore.
  static String _sessionLoadKey(UserModel user) =>
      '${user.id}|${user.role}|${user.emailVerified}|'
      '${user.verificationStatus.name}|${user.status.name}|'
      '${user.provisioningPending}';

  void _persistDonation(Future<void> Function(DonationStore store) op) {
    final store = donationStore;
    if (store == null) return;
    _persistenceWrites = _persistenceWrites.then((_) async {
      try {
        await op(store);
        donationSyncError = null;
      } catch (e) {
        donationSyncError = e;
        notifyListeners();
      }
    });
  }

  /// Completes when every queued donation write has landed (or
  /// failed into [donationSyncError]).
  Future<void> flushDonationWrites() => _persistenceWrites;

  /// Completes when every queued pickup write has landed (or
  /// failed into [pickupSyncError]).
  Future<void> flushPickupWrites() => _persistenceWrites;

  /// Queues donation photo changes on the persistence chain,
  /// after the donation write that precedes them. Photos are
  /// base64 slots in `donationImages/{donationId}` (Spark), so
  /// references name positions: this sync deletes [removedRefs]
  /// first (batch compaction — uploading first could exceed the
  /// 5 slots when a full donation swaps photos), truncates any
  /// orphan tail slots past the kept photos, persists the
  /// compacted kept references (`image1..imageK`), then appends
  /// [newPhotos] and persists the final contiguous references.
  /// A failed upload rolls its appended slots back, so the
  /// donation keeps exactly the kept photos and the failure
  /// lands in [donationSyncError]. No-op without an [imageStore]
  /// (photos stay device-local).
  void _queueImageSync({
    required DonationModel donation,
    required List<String> keptRefs,
    required List<LocalAttachment> newPhotos,
    List<String> removedRefs = const [],
  }) {
    final store = imageStore;
    if (store == null) return;
    if (newPhotos.isEmpty && removedRefs.isEmpty) return;
    _persistenceWrites = _persistenceWrites.then((_) async {
      final uploaded = <String>[];
      Future<void> deleteSlots(List<String> refs) => store.deleteDonationImages(
        actorUid: donation.donorId,
        donorUid: donation.donorId,
        donationId: donation.id,
        refs: refs,
      );
      List<String> refsUpTo(int count) =>
          donationImageRefs(donationId: donation.id, count: count);
      Future<void> persistRefs(List<String> refs) async {
        final current = donationRepository.getById(donation.id);
        if (current == null) return;
        final updated = current.copyWith(
          imageRefs: refs,
          updatedAt: DateTime.now(),
        );
        donationRepository.update(updated);
        final donations = donationStore;
        if (donations != null) {
          await donations.updateDonation(updated, actorUid: updated.donorId);
        }
      }

      try {
        final current = donationRepository.getById(donation.id);
        if (current == null || current.status == DonationStatus.cancelled) {
          // Cancelled (or gone) before the sync ran: the whole
          // image document goes, nothing references it.
          await deleteSlots(refsUpTo(maxDonationImages));
          return;
        }
        if (removedRefs.isNotEmpty) {
          await deleteSlots(removedRefs);
        }
        // Orphan tail slots (a crash between an earlier upload
        // and its reference write) must not shift where the new
        // photos land or what the final references name.
        if (keptRefs.length < maxDonationImages) {
          await deleteSlots([
            for (
              var slot = keptRefs.length + 1;
              slot <= maxDonationImages;
              slot++
            )
              donationImageRef(donationId: donation.id, slot: slot),
          ]);
        }
        // Persist the compacted kept references before uploading,
        // so a failed upload still leaves coherent references.
        final keptFinalRefs = refsUpTo(keptRefs.length);
        final before = donationRepository.getById(donation.id);
        if (before != null &&
            before.imageRefs.join(',') != keptFinalRefs.join(',')) {
          await persistRefs(keptFinalRefs);
        }
        for (var i = 0; i < newPhotos.length; i++) {
          final photo = newPhotos[i];
          final bytes = await _photoBytesReader(photo);
          uploaded.add(
            await store.uploadImage(
              actorUid: donation.donorId,
              donorUid: donation.donorId,
              donationId: donation.id,
              bytes: bytes,
              type: photo.type,
              existingCount: keptRefs.length + uploaded.length,
              onProgress: (progress) {
                imageUploadProgress = (i + progress) / newPhotos.length;
                notifyListeners();
              },
            ),
          );
        }
        final after = donationRepository.getById(donation.id);
        if (after == null || after.status == DonationStatus.cancelled) {
          await deleteSlots(refsUpTo(maxDonationImages));
          return;
        }
        await persistRefs(refsUpTo(keptRefs.length + uploaded.length));
        donationSyncError = null;
      } catch (e) {
        // Roll back appended slots so no orphan tail shifts the
        // next sync; the kept references already persisted stay
        // coherent. Rollback failure is secondary to [e].
        if (uploaded.isNotEmpty) {
          try {
            await deleteSlots(uploaded);
          } catch (_) {}
          final current = donationRepository.getById(donation.id);
          if (current != null && current.status != DonationStatus.cancelled) {
            donationRepository.update(
              current.copyWith(imageRefs: refsUpTo(keptRefs.length)),
            );
          }
        }
        donationSyncError = e;
      } finally {
        imageUploadProgress = null;
        notifyListeners();
      }
    });
  }

  /// Queues deletion of a cancelled donation's image document
  /// (orphan cleanup). The references are cleared from the
  /// donation in the same action that cancels it, so nothing
  /// points at the deleted slots. All five slot refs are named
  /// so the document is deleted even if the cancelled snapshot's
  /// references were already cleared or compacted; a missing
  /// document is a no-op in the store.
  void _queueImageCleanup(DonationModel donation) {
    final store = imageStore;
    if (store == null) return;
    _persistenceWrites = _persistenceWrites.then((_) async {
      try {
        await store.deleteDonationImages(
          actorUid: donation.donorId,
          donorUid: donation.donorId,
          donationId: donation.id,
          refs: donationImageRefs(
            donationId: donation.id,
            count: maxDonationImages,
          ),
        );
      } catch (e) {
        donationSyncError = e;
        notifyListeners();
      }
    });
  }

  Future<void> _loadPersistedData(String key) async {
    _loadingSessionKey = key;
    try {
      // Donations and pickup data are independent reads into the
      // same cache; running them concurrently removes one full
      // round-trip chain from cold start / sign-in. Each load
      // records its own failure in its sync-error field, so one
      // failing does not discard the other's result.
      await Future.wait([loadDonations(), loadPickupData()]);
      final user = currentDonor;
      if (user != null &&
          _sessionLoadKey(user) == key &&
          (donationStore == null || donationsLoaded) &&
          (requestStore == null || pickupsLoaded) &&
          donationSyncError == null &&
          pickupSyncError == null) {
        _loadedSessionKey = key;
      }
    } finally {
      if (_loadingSessionKey == key) _loadingSessionKey = null;
    }
  }

  /// Loads persisted donations into the synchronous cache, scoped
  /// to exactly what `firestore.rules` lets the signed-in role
  /// read. Rules are not filters: a query whose result set could
  /// contain a document the caller may not read is denied whole,
  /// so the query itself must be scoped per role —
  ///
  /// * Donor: only their own donations ([DonationStore.listByDonor]).
  ///   Open listings belong to other donors and are not readable
  ///   by a donor; querying them denied the whole load live and
  ///   discarded even the donor's own fetched donations.
  /// * Verified NGO: open listings ([DonationStore.listAvailable])
  ///   for browsing.
  /// * Unverified NGO (not submitted / pending / rejected /
  ///   suspended verification), guest (signed out), unknown role
  ///   and provisioning-pending accounts: no query at all. The
  ///   rules would deny it; the graceful state is an empty browse
  ///   list with no sync error (the verification / pending-setup
  ///   surfaces explain why), never a failed load.
  /// * Admin: everything ([DonationStore.listAll], monitoring).
  ///
  /// Each source merges into the cache as soon as it lands and a
  /// failure is recorded in [donationSyncError] without discarding
  /// donations already fetched or cached.
  Future<void> loadDonations() async {
    final store = donationStore;
    final user = currentDonor;
    if (store == null) return;
    if (user == null || user.provisioningPending) {
      // Guest / provisioning-pending: nothing readable yet, and
      // that is a normal state, not an error.
      donationsLoaded = true;
      donationSyncError = null;
      notifyListeners();
      return;
    }
    final queries = switch (user.role) {
      'Donor' => <Future<List<DonationModel>> Function()>[
        () => store.listByDonor(user.id),
      ],
      'NGO' when user.verificationStatus == NgoVerificationStatus.verified =>
        <Future<List<DonationModel>> Function()>[store.listAvailable],
      'NGO' => const <Future<List<DonationModel>> Function()>[],
      'Admin' => <Future<List<DonationModel>> Function()>[store.listAll],
      _ => const <Future<List<DonationModel>> Function()>[],
    };
    Object? failure;
    for (final query in queries) {
      try {
        for (final d in await query()) {
          if (donationRepository.getById(d.id) == null) {
            donationRepository.create(d);
          } else {
            donationRepository.update(d);
          }
        }
      } catch (e) {
        // Keep whatever already landed; surface the failure.
        failure ??= e;
      }
    }
    // A failed first load is not loaded: dashboards keep showing the
    // error/retry state instead of empty counts until a load lands.
    // A failed reload keeps the earlier successful load (and its
    // cached donations); the error surfaces above the content.
    donationsLoaded = donationsLoaded || failure == null;
    donationSyncError = failure;
    notifyListeners();
  }

  /// Loads persisted pickup data for the signed-in user into the
  /// synchronous cache: their requests (donor: on own donations;
  /// NGO: own requests; admin: all), referenced donations, history
  /// events and notifications. Private pickup instructions/code are
  /// merged by the store only where the user may see them; an NGO
  /// never receives the code. No-op without a store or user.
  Future<void> loadPickupData() async {
    if (requestStore == null || currentDonor == null) return;
    await _persistenceWrites;
    await _loadPickupDataNow();
  }

  Future<void> _loadPickupDataNow({bool preserveSyncError = false}) async {
    final store = requestStore;
    final user = currentDonor;
    if (store == null || user == null) return;
    if (_loadedPickupUid != null && _loadedPickupUid != user.id) {
      _clearPickupCache();
    }
    try {
      final snapshot = await store.loadForUser(user);
      final cache = requestRepository;
      if (cache is InMemoryPickupRequestRepository) {
        cache.replaceAllRequests(snapshot.requests);
      } else {
        for (final r in snapshot.requests) {
          if (cache.getById(r.id) == null) {
            cache.create(r);
          } else {
            cache.update(r);
          }
        }
      }
      for (final d in snapshot.donations) {
        if (donationRepository.getById(d.id) == null) {
          donationRepository.create(d);
        } else {
          donationRepository.update(d);
        }
      }
      // Persisted pickup events replace local donation/request
      // history; account/profile entries stay local (Phase 6 scope).
      _history.removeWhere((e) => e.donationId.isNotEmpty);
      _history.addAll(snapshot.events.reversed);
      _auditLog.removeWhere(
        (e) =>
            e.targetType == AuditTargetType.donation ||
            e.targetType == AuditTargetType.request,
      );
      for (final e in snapshot.events.reversed) {
        _auditLog.add(
          AuditLogEntry(
            id: 'audit-${e.id}',
            timestamp: e.timestamp,
            actorId: e.actorId,
            actorName: e.actorName,
            actorRole: e.actorRole,
            action: e.eventType,
            targetType: e.requestId.isNotEmpty
                ? AuditTargetType.request
                : AuditTargetType.donation,
            targetId: e.requestId.isNotEmpty ? e.requestId : e.donationId,
            targetLabel: e.donationName,
            fromState: e.requestId.isNotEmpty && e.requestToStatus.isNotEmpty
                ? e.requestFromStatus
                : e.fromStatus,
            toState: e.requestId.isNotEmpty && e.requestToStatus.isNotEmpty
                ? e.requestToStatus
                : e.toStatus,
            reason: e.reason,
          ),
        );
      }
      _notifications.removeWhere(
        (n) => n.recipientId == user.id || n.isRoleAddressed,
      );
      _notifications.addAll(snapshot.notifications);
      pickupsLoaded = true;
      _loadedPickupUid = user.id;
      if (!preserveSyncError) pickupSyncError = null;
    } catch (e) {
      pickupSyncError = e;
    }
    notifyListeners();
  }

  void _clearPickupCache() {
    // Phase 8: sign-out / user change drops every user-scoped
    // cache so a second user on the device inherits nothing.
    final cache = requestRepository;
    if (cache is InMemoryPickupRequestRepository) {
      cache.replaceAllRequests(const <PickupRequestModel>[]);
    }
    final donations = donationRepository;
    if (donations is InMemoryDonationRepository) {
      donations.clear();
    }
    _history.clear();
    _auditLog.clear();
    _notifications.clear();
    _issueReports.clear();
    _verifications.clear();
    pickupsLoaded = false;
    donationsLoaded = false;
    _loadedPickupUid = null;
    _loadedSessionKey = null;
  }

  // ------------------------------------------------------------------
  // Phase 6 pickup sync: every workflow action runs inside
  // [_withPickupSync], which diffs the synchronous caches before/
  // after and queues one atomic [PickupSyncBatch]. The business
  // rules above stay the single implementation; the store
  // re-validates the batch (repository layer) and Firestore rules
  // enforce authorization/race prevention server-side.
  // ------------------------------------------------------------------

  T _withPickupSync<T>(
    T Function() action, {
    Map<String, String> enteredPickupCodeByRequestId = const <String, String>{},
    UserModel? Function()? requester,
  }) {
    if (requestStore == null || _pickupCaptureDepth > 0) return action();
    final actor = currentDonor;
    final requestsBefore = <String, PickupRequestModel>{
      for (final r in requestRepository.getAll()) r.id: r,
    };
    final donationsBefore = <String, DonationModel>{
      for (final d in donationRepository.getAll()) d.id: d,
    };
    final historyBefore = _history.length;
    final notificationsBefore = _notifications.length;
    _pickupCaptureDepth++;
    try {
      final result = action();
      _queuePickupBatch(
        actor: actor,
        requestsBefore: requestsBefore,
        donationsBefore: donationsBefore,
        historyBefore: historyBefore,
        notificationsBefore: notificationsBefore,
        enteredPickupCodeByRequestId: enteredPickupCodeByRequestId,
        requester: requester?.call(),
      );
      return result;
    } catch (_) {
      // Expiry and wrong-code attempts mutate state before the
      // action itself is refused; those changes are real and must
      // persist. The store validates the batch, so an invalid
      // partial change is refused there and reconciled by reload.
      _queuePickupBatch(
        actor: actor,
        requestsBefore: requestsBefore,
        donationsBefore: donationsBefore,
        historyBefore: historyBefore,
        notificationsBefore: notificationsBefore,
        enteredPickupCodeByRequestId: enteredPickupCodeByRequestId,
        requester: requester?.call(),
        onlyExpiryOrCodeAttempt: enteredPickupCodeByRequestId.isEmpty,
      );
      rethrow;
    } finally {
      _pickupCaptureDepth--;
    }
  }

  void _queuePickupBatch({
    required UserModel? actor,
    required Map<String, PickupRequestModel> requestsBefore,
    required Map<String, DonationModel> donationsBefore,
    required int historyBefore,
    required int notificationsBefore,
    required Map<String, String> enteredPickupCodeByRequestId,
    required UserModel? requester,
    bool onlyExpiryOrCodeAttempt = false,
  }) {
    final store = requestStore;
    if (store == null || actor == null) return;
    bool expiryDonation(DonationModel? before, DonationModel after) =>
        before != null && before.expiredAt == null && after.expiredAt != null;
    // Client-triggered expiry persists only for the donation's
    // donor or an admin; an NGO browsing an expired listing updates
    // its local cache only (the scheduled Function is authoritative
    // once deployed, DEC-04).
    bool mayPersistExpiry(DonationModel d) =>
        actor.role == 'Admin' || d.donorId == actor.id;

    final requestChanges = <PickupRequestChange>[];
    for (final after in requestRepository.getAll()) {
      final before = requestsBefore[after.id];
      if (before != null && identical(before, after)) continue;
      final donation = donationRepository.getById(after.donationId);
      final isExpiry =
          before != null &&
          before.status != PickupRequestStatus.expired &&
          after.status == PickupRequestStatus.expired;
      if (isExpiry && donation != null && !mayPersistExpiry(donation)) {
        continue;
      }
      if (onlyExpiryOrCodeAttempt && !isExpiry) continue;
      requestChanges.add(PickupRequestChange(before: before, after: after));
    }
    final donationChanges = <DonationWorkflowChange>[];
    for (final after in donationRepository.getAll()) {
      final before = donationsBefore[after.id];
      if (before != null && identical(before, after)) continue;
      final isExpiry = expiryDonation(before, after);
      if (isExpiry && !mayPersistExpiry(after)) continue;
      if (onlyExpiryOrCodeAttempt && !isExpiry) continue;
      donationChanges.add(
        DonationWorkflowChange(
          before: before,
          after: after,
          persistWorkflow: _persistWorkflowFor(before, after),
        ),
      );
    }
    const expiryEvents = {'donationExpired', 'requestExpired', 'pickupExpired'};
    final events = <DonationHistoryModel>[
      for (final e in _history.skip(historyBefore))
        if (e.donationId.isNotEmpty &&
            (!expiryEvents.contains(e.eventType) ||
                mayPersistExpiry(
                  donationRepository.getById(e.donationId) ??
                      donationsBefore[e.donationId] ??
                      DonationModel(
                        id: e.donationId,
                        donorId: '',
                        donorName: '',
                        foodName: '',
                        category: '',
                        quantity: 1,
                        unit: 'portions',
                        safeUseDeadline: DateTime.now(),
                        pickupStart: DateTime.now(),
                        pickupEnd: DateTime.now(),
                        pickupArea: '',
                        createdAt: DateTime.now(),
                        updatedAt: DateTime.now(),
                      ),
                )) &&
            (!onlyExpiryOrCodeAttempt || expiryEvents.contains(e.eventType)))
          e,
    ];
    final notifications = <NotificationModel>[
      for (final n in _notifications.skip(notificationsBefore))
        if ((n.relatedDonationId.isNotEmpty || n.relatedRequestId.isNotEmpty) &&
            (!expiryEvents.contains(n.type) ||
                actor.role == 'Admin' ||
                donationRepository.getById(n.relatedDonationId)?.donorId ==
                    actor.id) &&
            (!onlyExpiryOrCodeAttempt || expiryEvents.contains(n.type)))
          n,
    ];
    if (requestChanges.isEmpty &&
        donationChanges.isEmpty &&
        events.isEmpty &&
        notifications.isEmpty) {
      return;
    }
    final batch = PickupSyncBatch(
      actor: actor,
      requestChanges: requestChanges,
      donationChanges: donationChanges,
      events: events,
      notifications: notifications,
      enteredPickupCodeByRequestId: enteredPickupCodeByRequestId,
      requester: requester,
    );
    _persistenceWrites = _persistenceWrites.then((_) async {
      try {
        await store.applyChanges(batch);
        pickupSyncError = null;
      } catch (e) {
        pickupSyncError = e;
        notifyListeners();
        // Reconcile optimistic local state with persisted truth
        // (for example a wrong pickup code entered on another
        // device, or a race the rules refused).
        await _loadPickupDataNow(preserveSyncError: true);
      }
    });
  }

  /// Whether a donation change's workflow fields (status/counters/
  /// moderation/expiry) are written by the pickup batch, as opposed
  /// to content create/edit/publish, which the donation store
  /// already wrote.
  static bool _persistWorkflowFor(DonationModel? before, DonationModel after) {
    if (before == null) return false;
    if (before.status == DonationStatus.draft &&
        after.status == DonationStatus.available &&
        before.allocatedQuantity == after.allocatedQuantity &&
        before.expiredAt == after.expiredAt) {
      return false;
    }
    return before.status != after.status ||
        before.allocatedQuantity != after.allocatedQuantity ||
        before.reservedQuantity != after.reservedQuantity ||
        before.collectedQuantity != after.collectedQuantity ||
        before.remainingQuantity != after.remainingQuantity ||
        before.expiredAt != after.expiredAt ||
        before.moderationReason != after.moderationReason ||
        before.statusBeforeReview != after.statusBeforeReview ||
        before.cancelledByAdmin != after.cancelledByAdmin ||
        before.cancellationReason != after.cancellationReason;
  }

  bool _disposed = false;

  /// The last durable account-status / NGO-verification persist
  /// failure, if any. The session record is rolled back by the
  /// auth repository when this is set, so the UI never keeps
  /// showing a decision that did not land in Firestore.
  Object? trustedPersistError;

  /// Runs a durable trusted-field persist (account status / NGO
  /// verification) without blocking the synchronous workflow the
  /// screens call. Success clears [trustedPersistError]; failure
  /// records it and notifies, after the repository has rolled the
  /// session record back.
  void _persistTrusted(Future<void> Function() write) {
    unawaited(
      write().then<void>(
        (_) {
          trustedPersistError = null;
          if (!_disposed) notifyListeners();
        },
        onError: (Object e) {
          trustedPersistError = e;
          if (!_disposed) notifyListeners();
        },
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_donationLoadSubscription?.cancel());
    super.dispose();
  }

  final List<DonationHistoryModel> _history = <DonationHistoryModel>[];
  final List<NotificationModel> _notifications = <NotificationModel>[];

  /// NGO verification information by NGO id (SRS FR-21 – FR-25).
  final Map<String, NgoVerificationRecord> _verifications =
      <String, NgoVerificationRecord>{};

  /// Issue reports (SRS FR-60), oldest first.
  final List<IssueReportModel> _issueReports = <IssueReportModel>[];

  /// Append-only audit trail (SRS FR-68, BR-16). In-memory prototype
  /// only: not tamper-proof and not server-enforced.
  final List<AuditLogEntry> _auditLog = <AuditLogEntry>[];

  /// Notifies listeners from the NGO workflow part (the extension cannot
  /// call the protected [notifyListeners] directly).
  void _changed() => notifyListeners();

  UserModel? get currentDonor => auth.currentUser;

  /// Signs out. Notifications are in-app only (Spark plan, no
  /// FCM), so there is no device token to clean up first.
  Future<void> signOut() => auth.logout();

  /// Re-notify listeners after a change made through a repository
  /// directly (for example a profile update in [LocalAuthRepository]).
  void refresh() => notifyListeners();

  List<DonationHistoryModel> get history =>
      List<DonationHistoryModel>.unmodifiable(_history);

  String _nextId(String prefix) {
    // Unguessable IDs (Phase 8): 128 bits from Random.secure, so
    // document IDs are not enumerable from creation time.
    final bytes = List<int>.generate(16, (_) => _codeRandom.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '$prefix-$hex';
  }

  void _addHistory({
    required String donationId,
    required String donationName,
    required String eventType,
    required String description,
    DateTime? timestamp,
    String? actorName,
    String? actorId,
    String fromStatus = '',
    String toStatus = '',
    String reason = '',
    String requestId = '',
    String accountId = '',
    AuditTargetType? auditTarget,
    PickupRequestStatus? requestFrom,
    PickupRequestStatus? requestTo,
  }) {
    final when = timestamp ?? DateTime.now();
    final reqFrom = requestFrom?.label ?? '';
    final reqTo = requestTo?.label ?? '';
    final actor =
        actorName ??
        (actorId == null
            ? null
            : auth.users.where((u) => u.id == actorId).firstOrNull?.name) ??
        currentDonor?.name ??
        '';
    // Every history event is also an audit entry (FR-39, FR-68).
    final target =
        auditTarget ??
        (requestId.isNotEmpty
            ? AuditTargetType.request
            : donationId.isNotEmpty
            ? AuditTargetType.donation
            : AuditTargetType.account);
    _audit(
      action: eventType,
      targetType: target,
      targetId: requestId.isNotEmpty
          ? requestId
          : donationId.isNotEmpty
          ? donationId
          : (accountId.isNotEmpty ? accountId : currentDonor?.id ?? ''),
      targetLabel: donationName,
      // A request event audits the request's own §6.2 transition.
      fromState: requestId.isNotEmpty && reqTo.isNotEmpty
          ? reqFrom
          : fromStatus,
      toState: requestId.isNotEmpty && reqTo.isNotEmpty ? reqTo : toStatus,
      reason: reason,
      timestamp: when,
      actorName: actorId == null ? actorName : null,
      actorId: actorId,
    );
    final isSystem = actorName == 'FoodLink' && actorId == null;
    _history.add(
      DonationHistoryModel(
        id: _nextId('hist'),
        donationId: donationId,
        donationName: donationName,
        eventType: eventType,
        description: description,
        timestamp: when,
        actorName: actor,
        // Phase 6 audit fields: system (expiry) events keep an empty
        // actor ID with role System; the store encodes the
        // triggering user's UID as actorUid.
        actorId: isSystem ? '' : (actorId ?? currentDonor?.id ?? ''),
        actorRole: isSystem
            ? 'System'
            : (actorId == null
                  ? (currentDonor?.role ?? '')
                  : (auth.users
                            .where((u) => u.id == actorId)
                            .firstOrNull
                            ?.role ??
                        '')),
        fromStatus: fromStatus,
        toStatus: toStatus,
        reason: reason,
        requestId: requestId,
        requestFromStatus: reqFrom,
        requestToStatus: reqTo,
      ),
    );
  }

  // ------------------------------------------------------------------
  // Status machinery — SRS §6.2, §6.3, FR-38, decision DEC-12. Every
  // stored status change goes through one of these two methods, which
  // refuse transitions that are not in the tables.
  // ------------------------------------------------------------------

  /// Moves [request] to [to] (after applying [change]) and stores it.
  PickupRequestModel _moveRequest(
    PickupRequestModel request,
    PickupRequestStatus to, [
    PickupRequestModel Function(PickupRequestModel r)? change,
  ]) {
    final from = request.status;
    if (from != to && !(requestTransitions[from] ?? const {}).contains(to)) {
      throw StateError(
        'A ${from.label.toLowerCase()} request cannot become '
        '${to.label.toLowerCase()}.',
      );
    }
    final next = (change == null ? request : change(request)).copyWith(
      status: to,
    );
    requestRepository.update(next);
    return next;
  }

  /// Moves [donation] to [to] (after applying [change]) and stores it.
  DonationModel _setDonationStatus(
    DonationModel donation,
    DonationStatus to, [
    DonationModel Function(DonationModel d)? change,
  ]) {
    final from = donation.status;
    if (from != to && !(donationTransitions[from] ?? const {}).contains(to)) {
      throw StateError(
        'A listing that is ${from.label.toLowerCase()} cannot become '
        '${to.label.toLowerCase()}.',
      );
    }
    final next = (change == null ? donation : change(donation)).copyWith(
      status: to,
      updatedAt: DateTime.now(),
    );
    donationRepository.update(next);
    return next;
  }

  static final Random _codeRandom = Random.secure();

  /// A fresh one-time 6-digit pickup code (SRS FR-44, DEC-03).
  static String _newPickupCode() =>
      (100000 + _codeRandom.nextInt(900000)).toString();

  /// Records an in-app notification (SRS FR-55). Called after the state
  /// change it reports, and never allowed to undo it (FR-58). Callers
  /// must keep [title] and [body] free of addresses, phone numbers and
  /// pickup instructions (FR-59).
  void _notify({
    required String recipientId,
    required String type,
    required String title,
    required String body,
    String donationId = '',
    String requestId = '',
    DateTime? createdAt,
  }) {
    if (recipientId.isEmpty) return;
    try {
      _notifications.add(
        NotificationModel(
          id: _nextId('ntf'),
          recipientId: recipientId,
          type: type,
          title: title,
          body: body,
          createdAt: createdAt ?? DateTime.now(),
          relatedDonationId: donationId,
          relatedRequestId: requestId,
          actorId: currentDonor?.id ?? '',
          recipientRole: recipientId == 'role:Admin' ? 'Admin' : '',
        ),
      );
    } catch (_) {
      // FR-58: a notification failure never reverses the transaction.
    }
  }

  // ------------------------------------------------------------------
  // Notifications — SRS FR-55, FR-57.
  // ------------------------------------------------------------------

  /// Notifications for [userId], newest first.
  List<NotificationModel> notificationsFor(String userId) {
    // Newest first; notifications created in the same instant keep the
    // order they were raised in (latest first).
    final isAdmin = auth.getUserById(userId)?.role == 'Admin';
    final indexed = <(int, NotificationModel)>[
      for (var i = 0; i < _notifications.length; i++)
        if (_notifications[i].recipientId == userId ||
            (isAdmin && _notifications[i].isRoleAddressed))
          (i, _notifications[i]),
    ];
    indexed.sort((a, b) {
      final byTime = b.$2.createdAt.compareTo(a.$2.createdAt);
      return byTime != 0 ? byTime : b.$1.compareTo(a.$1);
    });
    return [for (final (_, n) in indexed) n];
  }

  /// The signed-in user's notifications, newest first.
  List<NotificationModel> get myNotifications {
    final user = currentDonor;
    return user == null
        ? const <NotificationModel>[]
        : notificationsFor(user.id);
  }

  int get unreadNotificationCount =>
      myNotifications.where((n) => !n.isRead).length;

  /// Marks one of the signed-in user's notifications as read. A user can
  /// only change the read state of their own notifications.
  void markNotificationRead(String notificationId) {
    final user = currentDonor;
    final index = _notifications.indexWhere((n) => n.id == notificationId);
    if (index < 0) {
      throw StateError('Notification not found.');
    }
    final notification = _notifications[index];
    if (user == null ||
        (notification.recipientId != user.id &&
            !(user.role == 'Admin' && notification.isRoleAddressed))) {
      throw StateError('You can only update your own notifications.');
    }
    if (notification.isRead) return;
    final readAt = DateTime.now();
    _notifications[index] = notification.markedRead(readAt);
    _queueNotificationRead(user, notificationId, readAt);
    notifyListeners();
  }

  void markAllNotificationsRead() {
    final user = currentDonor;
    if (user == null) return;
    final now = DateTime.now();
    var changed = false;
    for (var i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      if ((n.recipientId == user.id ||
              (user.role == 'Admin' && n.isRoleAddressed)) &&
          !n.isRead) {
        _notifications[i] = n.markedRead(now);
        changed = true;
      }
    }
    if (changed) {
      final store = requestStore;
      if (store != null) {
        _persistenceWrites = _persistenceWrites.then((_) async {
          try {
            await store.markAllNotificationsRead(actor: user, readAt: now);
          } catch (e) {
            pickupSyncError = e;
            notifyListeners();
          }
        });
      }
      notifyListeners();
    }
  }

  void _queueNotificationRead(
    UserModel user,
    String notificationId,
    DateTime readAt,
  ) {
    final store = requestStore;
    if (store == null) return;
    _persistenceWrites = _persistenceWrites.then((_) async {
      try {
        await store.markNotificationRead(
          actor: user,
          notificationId: notificationId,
          readAt: readAt,
        );
      } catch (e) {
        pickupSyncError = e;
        notifyListeners();
      }
    });
  }

  // ------------------------------------------------------------------
  // Sample data (clearly labelled; in-memory only, dates relative to
  // DateTime.now() so deadlines are not already expired).
  // ------------------------------------------------------------------

  void _seedSampleData() {
    final now = DateTime.now();
    // The seeded donations belong to the sample donor, but seeding
    // never signs anyone in (Phase 2): the auth gate starts signed out
    // and only a real sign-in, registration or demo preview opens a
    // session. The sample donor record is looked up, not signed in to.
    final donor = auth.getUserById('donor-1');
    if (donor == null) {
      throw StateError('The seeded sample donor is missing.');
    }

    DateTime day(int daysFromNow, int hour, [int minute = 0]) {
      final base = now.add(Duration(days: daysFromNow));
      return DateTime(base.year, base.month, base.day, hour, minute);
    }

    final donations = <DonationModel>[
      DonationModel(
        id: 'don-1',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Cooked Rice',
        category: 'Cooked Food',
        quantity: 10,
        unit: 'portions',
        safeUseDeadline: day(1, 18),
        pickupStart: day(0, 17),
        // Open listings' windows end tomorrow so the sample data stays
        // valid (BR-01: window ends in the future) at any time of day.
        pickupEnd: day(1, 12),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: 'Freshly cooked, packed in clean containers.',
        // Pending requests hold no quantity (BR-09): still Available.
        status: DonationStatus.available,
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Cooked, still warm',
          storageMethod: 'Kept covered at room temperature',
          packagingCondition: 'Sealed food-grade containers',
          preparedOrPackedAt: now.subtract(const Duration(hours: 4)),
          ingredients: 'Rice, oil, salt',
          allergens: 'None known',
        ),
        declarationAccepted: true,
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      DonationModel(
        id: 'don-2',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Fresh Bread',
        category: 'Bakery',
        quantity: 25,
        unit: 'pieces',
        safeUseDeadline: day(2, 20),
        pickupStart: day(0, 9),
        pickupEnd: day(1, 12),
        pickupArea: 'G-9 Markaz, Islamabad',
        notes: 'Baked this morning.',
        status: DonationStatus.available,
        divisible: true,
        foodInfo: FoodInfo(
          foodTypeState: 'Baked bread loaves',
          storageMethod: 'Room temperature, dry shelf',
          packagingCondition: 'Paper bags, unopened',
          preparedOrPackedAt: now.subtract(const Duration(hours: 6)),
          ingredients: 'Wheat flour, yeast, salt',
          allergens: 'Gluten (wheat)',
        ),
        declarationAccepted: true,
        createdAt: now.subtract(const Duration(hours: 3)),
        updatedAt: now.subtract(const Duration(hours: 3)),
      ),
      DonationModel(
        id: 'don-3',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Vegetable Biryani',
        category: 'Cooked Food',
        quantity: 15,
        unit: 'portions',
        safeUseDeadline: day(3, 19),
        pickupStart: day(1, 12),
        pickupEnd: day(1, 14),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: 'Mild spices, suitable for children.',
        status: DonationStatus.reserved,
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Cooked, chilled',
          storageMethod: 'Refrigerated',
          packagingCondition: 'Sealed foil trays',
          preparedOrPackedAt: now.subtract(const Duration(days: 1)),
          ingredients: 'Rice, mixed vegetables, spices',
          allergens: 'None known',
        ),
        declarationAccepted: true,
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(hours: 6)),
      ),
      // Historical completed donation (NGO collected and delivered it;
      // the donor does not get collect/deliver buttons — SRS FR-43, FR-50).
      DonationModel(
        id: 'don-4',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Chicken Curry',
        category: 'Cooked Food',
        quantity: 8,
        unit: 'portions',
        safeUseDeadline: day(-2, 18),
        pickupStart: day(-2, 12),
        pickupEnd: day(-2, 14),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: '',
        status: DonationStatus.completed,
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Cooked, chilled',
          storageMethod: 'Refrigerated',
          packagingCondition: 'Sealed containers',
          preparedOrPackedAt: now.subtract(const Duration(days: 3)),
          ingredients: 'Chicken, onion, tomato, spices',
          allergens: 'None known',
        ),
        declarationAccepted: true,
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
      DonationModel(
        id: 'don-5',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Seasonal Fruit Box',
        category: 'Fruits',
        quantity: 5,
        unit: 'boxes',
        safeUseDeadline: day(1, 12),
        pickupStart: day(0, 10),
        pickupEnd: day(0, 13),
        pickupArea: 'I-8 Markaz, Islamabad',
        notes: 'Mixed fruit, some pieces ripening fast.',
        status: DonationStatus.cancelled,
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Fresh, uncut fruit',
          storageMethod: 'Cool, shaded room',
          packagingCondition: 'Cardboard boxes',
          preparedOrPackedAt: now.subtract(const Duration(days: 1, hours: 5)),
          ingredients: 'Mixed seasonal fruit',
          allergens: 'None known',
        ),
        declarationAccepted: true,
        cancellationReason: 'The fruit ripened faster than expected.',
        createdAt: now.subtract(const Duration(days: 1, hours: 4)),
        updatedAt: now.subtract(const Duration(hours: 8)),
      ),
    ];
    for (final d in donations) {
      donationRepository.create(d);
    }

    final requests = <PickupRequestModel>[
      PickupRequestModel(
        id: 'req-1',
        donationId: 'don-1',
        donorId: donor.id,
        donationName: 'Cooked Rice',
        ngoId: 'ngo-1',
        ngoName: 'Community Kitchen',
        ngoContact: 'community@foodlink.demo',
        requestedQuantity: 6,
        unit: 'portions',
        proposedPickupTime: day(0, 18),
        status: PickupRequestStatus.pending,
        createdAt: now.subtract(const Duration(hours: 2)),
        message: 'We can collect this evening for dinner service.',
      ),
      PickupRequestModel(
        id: 'req-2',
        donationId: 'don-1',
        donorId: donor.id,
        donationName: 'Cooked Rice',
        ngoId: 'ngo-2',
        ngoName: 'Hope Foundation',
        ngoContact: 'hope@foodlink.demo',
        requestedQuantity: 4,
        unit: 'portions',
        proposedPickupTime: day(0, 18, 30),
        status: PickupRequestStatus.pending,
        createdAt: now.subtract(const Duration(hours: 1)),
        message: 'For our shelter in F-6.',
      ),
      PickupRequestModel(
        id: 'req-3',
        donationId: 'don-3',
        donorId: donor.id,
        donationName: 'Vegetable Biryani',
        ngoId: 'ngo-3',
        ngoName: 'City Food Bank',
        ngoContact: 'cityfood@foodlink.demo',
        requestedQuantity: 10,
        unit: 'portions',
        proposedPickupTime: day(1, 12, 30),
        // Donor-confirmed pickup: §6.2 Scheduled, with a one-time code.
        status: PickupRequestStatus.scheduled,
        pickupCode: _newPickupCode(),
        createdAt: now.subtract(const Duration(hours: 6)),
        message: 'Approved for tomorrow lunch distribution.',
        confirmedPickupTime: day(1, 12, 30),
        pickupInstructions:
            'Demo only: side gate of the community hall, F-7 Markaz. '
            'Ask for the kitchen manager.',
        // Demo scenario (SRS FR-47): the NGO side has no reschedule
        // screen yet, so a proposal from City Food Bank is seeded for the
        // donor to accept or decline.
        rescheduleProposal: RescheduleProposal(
          proposedTime: day(1, 13),
          proposedByRole: 'NGO',
          proposedById: 'ngo-3',
          proposedByName: 'City Food Bank',
          createdAt: now.subtract(const Duration(minutes: 30)),
          reason: 'Our van is booked until the afternoon.',
        ),
      ),
      PickupRequestModel(
        id: 'req-4',
        donationId: 'don-2',
        donorId: donor.id,
        donationName: 'Fresh Bread',
        ngoId: 'ngo-2',
        ngoName: 'Hope Foundation',
        ngoContact: 'hope@foodlink.demo',
        requestedQuantity: 10,
        unit: 'pieces',
        proposedPickupTime: day(0, 10),
        status: PickupRequestStatus.rejected,
        createdAt: now.subtract(const Duration(hours: 4)),
        message: 'We asked for too little; will request again later.',
        decisionReason: 'The bread is already promised to a local school.',
      ),
    ];
    for (final r in requests) {
      requestRepository.create(r);
    }

    _notify(
      recipientId: donor.id,
      type: 'requestReceived',
      title: 'New pickup request',
      body: 'Community Kitchen requested 6 portions of Cooked Rice.',
      donationId: 'don-1',
      requestId: 'req-1',
      createdAt: now.subtract(const Duration(hours: 2)),
    );
    _notify(
      recipientId: donor.id,
      type: 'rescheduleProposed',
      title: 'New pickup time proposed',
      body:
          'City Food Bank proposed a new pickup time for “Vegetable '
          'Biryani”. Open the request to reply.',
      donationId: 'don-3',
      requestId: 'req-3',
      createdAt: now.subtract(const Duration(minutes: 30)),
    );
    _notify(
      recipientId: donor.id,
      type: 'requestReceived',
      title: 'New pickup request',
      body: 'Hope Foundation requested 4 portions of Cooked Rice.',
      donationId: 'don-1',
      requestId: 'req-2',
      createdAt: now.subtract(const Duration(hours: 1)),
    );

    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'created',
      description: 'Donation created.',
      timestamp: now.subtract(const Duration(days: 3)),
    );
    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'donationCollected',
      description: 'Collected by Community Kitchen.',
      timestamp: now.subtract(const Duration(days: 2, hours: 2)),
      actorId: 'ngo-1',
      fromStatus: DonationStatus.reserved.label,
      toStatus: DonationStatus.collected.label,
    );
    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'donationDelivered',
      description: 'Delivered by Community Kitchen.',
      timestamp: now.subtract(const Duration(days: 2)),
      actorId: 'ngo-1',
      fromStatus: DonationStatus.collected.label,
      toStatus: DonationStatus.completed.label,
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'created',
      description: 'Donation created.',
      timestamp: now.subtract(const Duration(hours: 5)),
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'requestReceived',
      requestId: 'req-1',
      description: 'Pickup request received from Community Kitchen.',
      timestamp: now.subtract(const Duration(hours: 2)),
      actorId: 'ngo-1',
      requestTo: PickupRequestStatus.pending,
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'requestReceived',
      requestId: 'req-2',
      description: 'Pickup request received from Hope Foundation.',
      timestamp: now.subtract(const Duration(hours: 1)),
      actorId: 'ngo-2',
      requestTo: PickupRequestStatus.pending,
    );
    _addHistory(
      donationId: 'don-3',
      donationName: 'Vegetable Biryani',
      eventType: 'requestApproved',
      requestId: 'req-3',
      description: 'Pickup request approved for City Food Bank.',
      timestamp: now.subtract(const Duration(hours: 6)),
      fromStatus: DonationStatus.available.label,
      toStatus: DonationStatus.reserved.label,
      requestFrom: PickupRequestStatus.pending,
      requestTo: PickupRequestStatus.approved,
    );
    _addHistory(
      donationId: 'don-3',
      donationName: 'Vegetable Biryani',
      eventType: 'pickupConfirmed',
      requestId: 'req-3',
      description: 'Pickup confirmed with City Food Bank.',
      timestamp: now.subtract(const Duration(hours: 5)),
      fromStatus: DonationStatus.reserved.label,
      toStatus: DonationStatus.reserved.label,
      requestFrom: PickupRequestStatus.approved,
      requestTo: PickupRequestStatus.scheduled,
    );
    _addHistory(
      donationId: 'don-2',
      donationName: 'Fresh Bread',
      eventType: 'requestRejected',
      description: 'Pickup request rejected for Hope Foundation.',
      timestamp: now.subtract(const Duration(hours: 4)),
      reason: 'The bread is already promised to a local school.',
    );
    _addHistory(
      donationId: 'don-5',
      donationName: 'Seasonal Fruit Box',
      eventType: 'donationCancelled',
      description: 'Donation cancelled by donor.',
      timestamp: now.subtract(const Duration(hours: 8)),
      fromStatus: DonationStatus.available.label,
      toStatus: DonationStatus.cancelled.label,
      reason: 'The fruit ripened faster than expected.',
    );
  }

  // ------------------------------------------------------------------
  // Donor queries
  // ------------------------------------------------------------------

  List<DonationModel> get myDonations {
    final donor = currentDonor;
    if (donor == null) return const <DonationModel>[];
    return donationRepository.getByDonor(donor.id);
  }

  /// Own donations, earliest safe-use deadline first (SRS FR-28).
  List<DonationModel> get myDonationsByDeadline {
    final list = List<DonationModel>.from(myDonations);
    list.sort((a, b) => a.safeUseDeadline.compareTo(b.safeUseDeadline));
    return list;
  }

  /// Eligible donations only (SRS BR-02): not cancelled/reserved and
  /// not expired. Expired Available/Requested donations are excluded.
  List<DonationModel> get eligibleDonations {
    return myDonationsByDeadline
        .where((d) => d.isEligible && !d.isExpired)
        .toList();
  }

  int get totalDonations => myDonations.length;

  int get availableCount =>
      myDonations.where((d) => d.status == DonationStatus.available).length;

  int get completedCount => myDonations
      .where(
        (d) =>
            d.status == DonationStatus.completed ||
            d.status == DonationStatus.collected,
      )
      .length;

  List<PickupRequestModel> get myRequests {
    final ids = myDonations.map((d) => d.id).toList();
    final list = requestRepository.getByDonorDonations(ids);
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int get pendingRequestCount =>
      myRequests.where((r) => r.status == PickupRequestStatus.pending).length;

  List<PickupRequestModel> requestsFor(String donationId) {
    final list = requestRepository.getByDonation(donationId);
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<DonationHistoryModel> get sortedHistory {
    final list = List<DonationHistoryModel>.from(_history);
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  // ------------------------------------------------------------------
  // Allocation accounting — SRS FR-34 – FR-37, BR-05 – BR-07, BR-12.
  //
  // Each approved request is one allocation. A non-divisible donation
  // takes at most one allocation, which reserves the whole lot (BR-07).
  // A divisible donation takes several, as long as their quantities fit
  // the donation quantity (BR-06). Collection and distribution are
  // recorded per allocation on the request.
  // ------------------------------------------------------------------

  /// Approved (active) allocations for a donation, oldest first.
  List<PickupRequestModel> activeAllocations(String donationId) {
    final list = requestRepository
        .getByDonation(donationId)
        .where((r) => r.isActiveApproved)
        .toList();
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  /// Whether an allocation's collection is settled: collected (§6.2),
  /// delivered, refused at collection (FR-49), or disputed after
  /// collection. Older records without per-allocation collection take it
  /// from a non-divisible donation's status.
  bool isAllocationCollected(PickupRequestModel r, DonationModel d) =>
      r.status == PickupRequestStatus.collected ||
      r.status == PickupRequestStatus.delivered ||
      r.isCollected ||
      r.isRefusedAtCollection ||
      (r.status == PickupRequestStatus.disputed &&
          r.statusBeforeDispute == PickupRequestStatus.collected) ||
      (!d.divisible &&
          r.status.holdsAllocation &&
          (d.status == DonationStatus.collected ||
              d.status == DonationStatus.completed));

  /// Whether an allocation is finished: delivered (§6.2), or refused at
  /// collection (SRS FR-49), which closes it without distribution.
  bool isAllocationDelivered(PickupRequestModel r, DonationModel d) =>
      r.status == PickupRequestStatus.delivered ||
      r.isRefusedAtCollection ||
      (!d.divisible &&
          r.status.holdsAllocation &&
          r.status != PickupRequestStatus.disputed &&
          d.status == DonationStatus.completed);

  /// Allocations refused at collection. They are closed (Cancelled with
  /// the refusal recorded) and their quantity is not offered again: the
  /// food was judged unsuitable (FR-49).
  List<PickupRequestModel> _refusedAllocations(String donationId) =>
      requestRepository
          .getByDonation(donationId)
          .where((r) => r.isRefusedAtCollection)
          .toList();

  /// Quantity committed to allocations (active ones plus refusals). A
  /// non-divisible donation with an allocation is fully committed.
  /// Allocated quantity from the local request cache only.
  double _localAllocatedQuantity(DonationModel d) {
    final taken = [...activeAllocations(d.id), ..._refusedAllocations(d.id)];
    if (taken.isEmpty) return 0;
    if (!d.divisible) return d.quantity;
    final sum = taken.fold<double>(0, (s, r) => s + r.requestedQuantity);
    return sum > d.quantity ? d.quantity : sum;
  }

  double allocatedQuantity(DonationModel d) {
    final local = _localAllocatedQuantity(d);
    // Phase 6: an NGO browsing another donor's listing does not
    // hold other NGOs' requests locally, so the persisted counter
    // is authoritative when it exceeds the local sum. (Counter
    // recomputation in [_syncDonationStatus] uses the local sum
    // directly, so a cancellation can lower the counter.)
    final persisted = d.allocatedQuantity > d.quantity
        ? d.quantity
        : d.allocatedQuantity;
    return persisted > local ? persisted : local;
  }

  /// Quantity not yet allocated (SRS FR-34 "remaining").
  double remainingQuantity(DonationModel d) {
    final rest = d.quantity - allocatedQuantity(d);
    return rest < 0 ? 0 : rest;
  }

  /// Total, requested, reserved, collected and still-requestable
  /// quantities for a donation (SRS FR-14, FR-34).
  DonationQuantities quantitiesFor(DonationModel donation) {
    double requested = 0;
    double reserved = 0;
    double collected = 0;
    var unrecorded = 0;
    var recorded = 0;
    for (final r in requestRepository.getByDonation(donation.id)) {
      if (r.status == PickupRequestStatus.pending) {
        requested += r.requestedQuantity;
      }
      if (!r.isActiveApproved && !r.isRefusedAtCollection) continue;
      if (isAllocationCollected(r, donation)) {
        // A null collectedQuantity means "not recorded" (older data
        // collected before FR-43 recording existed). It is never assumed
        // to be the full approved quantity; it is counted separately.
        final q = r.collectedQuantity;
        if (q == null) {
          unrecorded++;
        } else {
          recorded++;
          collected += q;
        }
      } else {
        reserved += r.requestedQuantity;
      }
    }
    return DonationQuantities(
      total: donation.quantity,
      requested: requested,
      reserved: reserved > donation.reservedQuantity
          ? reserved
          : donation.reservedQuantity,
      collected: collected > donation.collectedQuantity
          ? collected
          : donation.collectedQuantity,
      availableToNgos: donation.isEligible ? remainingQuantity(donation) : 0,
      // A listing marked Collected/Delivered with no collected
      // allocation at all (older data with no pickup request) was
      // collected, but by an unknown amount: one unrecorded collection.
      unrecordedCollections:
          unrecorded +
          (recorded == 0 &&
                  unrecorded == 0 &&
                  (donation.status == DonationStatus.collected ||
                      donation.status == DonationStatus.completed)
              ? 1
              : 0),
      recordedCollections: recorded,
    );
  }

  /// SRS §6.3 "Partially Reserved" / "Partially Collected" label, now a
  /// stored status (DEC-12); null for any other status.
  String? partialStageLabel(DonationModel d) =>
      d.status == DonationStatus.partiallyReserved ||
          d.status == DonationStatus.partiallyCollected
      ? d.status.label
      : null;

  /// Whether the donor may still edit or cancel the listing (SRS FR-15):
  /// the status allows it and no allocation has been approved.
  bool canEditOrCancel(DonationModel d) =>
      d.status.isEditable && activeAllocations(d.id).isEmpty;

  /// Largest quantity requested by a pending request, or 0.
  double largestPendingQuantity(String donationId) => requestRepository
      .getByDonation(donationId)
      .where((r) => r.status == PickupRequestStatus.pending)
      .fold<double>(
        0,
        (max, r) => r.requestedQuantity > max ? r.requestedQuantity : max,
      );

  /// The first active allocation, if any.
  PickupRequestModel? approvedRequestFor(String donationId) {
    final active = activeAllocations(donationId);
    return active.isEmpty ? null : active.first;
  }

  /// Whether the pickup for an allocation can still be coordinated:
  /// approved, not yet collected, donation still open.
  bool canCoordinatePickup(PickupRequestModel r) {
    if (!r.status.isCoordinatable) return false;
    final d = donationRepository.getById(r.donationId);
    if (d == null) return false;
    if (d.status == DonationStatus.cancelled ||
        d.status == DonationStatus.expired) {
      return false;
    }
    return !isAllocationCollected(r, d);
  }

  /// Approved pickups of the signed-in donor that still need the pickup
  /// time and private instructions confirmed (SRS FR-18).
  List<PickupRequestModel> get pickupsAwaitingConfirmation => myRequests
      .where((r) => canCoordinatePickup(r) && !r.isPickupConfirmed)
      .toList();

  /// Pickup-time changes proposed by NGOs that wait for the donor's
  /// reply (SRS FR-47).
  List<PickupRequestModel> get rescheduleProposalsForDonor => myRequests
      .where(
        (r) =>
            canCoordinatePickup(r) &&
            r.rescheduleProposal?.proposedByRole == 'NGO',
      )
      .toList();

  /// The donor may report a no-show once the confirmed pickup time has
  /// passed without collection (SRS FR-46, §6.4).
  bool canReportNoShow(PickupRequestModel r, {DateTime? now}) =>
      canCoordinatePickup(r) &&
      r.status == PickupRequestStatus.scheduled &&
      r.isPickupConfirmed &&
      r.confirmedPickupTime!.isBefore(now ?? DateTime.now());

  /// DEC-04 cut-off: an approved pickup may be cancelled until its
  /// scheduled pickup time. After that it must be collected, reported as
  /// a no-show (then cancelled) or expire.
  bool canCancelApprovedPickup(PickupRequestModel r, {DateTime? now}) {
    if (!canCoordinatePickup(r)) return false;
    if (r.status == PickupRequestStatus.scheduled &&
        r.confirmedPickupTime != null &&
        r.confirmedPickupTime!.isBefore(now ?? DateTime.now())) {
      return false;
    }
    return true;
  }

  /// Brings a donation's stored status in line with its allocations
  /// (SRS §6.3, FR-38). Draft, cancelled, under-review, completed and
  /// expired listings are not recomputed here.
  void _syncDonationStatus(String donationId) {
    final d = donationRepository.getById(donationId);
    if (d == null) return;
    if (d.status == DonationStatus.draft ||
        d.status == DonationStatus.cancelled ||
        d.status == DonationStatus.underReview ||
        d.status == DonationStatus.completed ||
        d.status == DonationStatus.expired) {
      return;
    }
    final next = computedDonationStatus(d);
    if (next == null) return;
    // Phase 6 counters, recomputed from allocations so the local
    // model matches what the pickup batch persists even when the
    // status itself does not move.
    final allocated = _localAllocatedQuantity(d);
    var reserved = 0.0;
    var collected = 0.0;
    for (final r in requestRepository.getByDonation(d.id)) {
      if (!r.isActiveApproved && !r.isRefusedAtCollection) continue;
      if (isAllocationCollected(r, d)) {
        collected += r.collectedQuantity ?? 0;
      } else {
        reserved += r.requestedQuantity;
      }
    }
    final remaining = d.quantity - allocated;
    DonationModel withCounters(DonationModel x) => x.copyWith(
      allocatedQuantity: allocated,
      reservedQuantity: reserved,
      collectedQuantity: collected,
      remainingQuantity: remaining < 0 ? 0 : remaining,
    );
    if (next == d.status) {
      if (d.allocatedQuantity != allocated ||
          d.reservedQuantity != reserved ||
          d.collectedQuantity != collected ||
          d.remainingQuantity != (remaining < 0 ? 0 : remaining)) {
        donationRepository.update(
          withCounters(d).copyWith(updatedAt: DateTime.now()),
        );
      }
      return;
    }
    if (next == DonationStatus.cancelled) {
      // Every allocation was refused at collection and nothing else is
      // possible: the listing closes with the reason recorded.
      _setDonationStatus(
        d,
        next,
        (x) =>
            withCounters(x)
                .copyWith(cancellationReason: 'Not accepted at collection.'),
      );
    } else {
      _setDonationStatus(d, next, withCounters);
    }
  }

  /// The §6.3 status a published listing should have, from its
  /// allocations. Null when an older record has no allocation rows.
  DonationStatus? computedDonationStatus(DonationModel d) {
    final allocations = [
      ...activeAllocations(d.id),
      ..._refusedAllocations(d.id),
    ];
    final closedByExpiry = d.expiredAt != null;
    if (allocations.isEmpty) {
      // Older records without request rows keep their final status.
      if (d.status == DonationStatus.collected) return null;
      return closedByExpiry ? DonationStatus.expired : DonationStatus.available;
    }
    final fullyAllocated = !d.divisible || remainingQuantity(d) <= 0;
    // Collection is closed when nothing more can be requested.
    final collectionClosed = fullyAllocated || closedByExpiry;
    final waiting = allocations.where((r) => !isAllocationCollected(r, d));
    final finished = allocations.every((r) => isAllocationDelivered(r, d));
    if (collectionClosed && finished) {
      final anyDelivered = allocations.any(
        (r) => isAllocationDelivered(r, d) && !r.isRefusedAtCollection,
      );
      return anyDelivered ? DonationStatus.completed : DonationStatus.cancelled;
    }
    if (collectionClosed && waiting.isEmpty) return DonationStatus.collected;
    if (allocations.any((r) => isAllocationCollected(r, d))) {
      return DonationStatus.partiallyCollected;
    }
    return fullyAllocated
        ? DonationStatus.reserved
        : DonationStatus.partiallyReserved;
  }

  // ------------------------------------------------------------------
  // Expiry — SRS FR-48, BR-14, §6.4.
  // ------------------------------------------------------------------

  /// Expires listings whose safe-use deadline has passed (SRS FR-48,
  /// BR-14, §6.4; decision DEC-04):
  ///
  /// * pending requests become Expired (they held no quantity, BR-09);
  /// * approved / scheduled / no-show allocations that were not collected
  ///   become Expired and their reserved quantity is released; the NGO,
  ///   the donor and administrators are notified;
  /// * collected allocations continue to distribution;
  /// * disputed allocations stay disputed until an administrator decides;
  /// * the listing becomes Expired, or Collected / Completed when part of
  ///   it was already collected (collection is now closed).
  ///
  /// Every change is recorded in history with the reason and time.
  /// Runs on app start and resume and before every state operation; in
  /// the Firebase phase this is the scheduled `expireDonations` function.
  /// Returns how many listings were expired.
  int processExpiry({DateTime? now}) =>
      _withPickupSync(() => _processExpiryImpl(now: now));

  int _processExpiryImpl({DateTime? now}) {
    final count = _expireDue(now: now);
    if (count > 0) notifyListeners();
    return count;
  }

  int _expireDue({DateTime? now}) {
    final at = now ?? DateTime.now();
    var count = 0;
    for (final d in donationRepository.getAll()) {
      if (d.expiredAt != null) continue;
      if (d.status == DonationStatus.draft ||
          d.status == DonationStatus.cancelled ||
          d.status == DonationStatus.completed ||
          d.status == DonationStatus.expired ||
          d.status == DonationStatus.collected) {
        continue;
      }
      if (!d.safeUseDeadline.isBefore(at)) continue;
      const why = 'The donation passed its safe-use deadline.';
      const pickupWhy =
          'Not collected before the safe-use deadline; the reservation '
          'was released.';
      var closedPending = 0;
      var closedPickups = 0;
      for (final r in requestRepository.getByDonation(d.id)) {
        final coordinatable =
            r.status.isCoordinatable && !isAllocationCollected(r, d);
        if (r.status != PickupRequestStatus.pending && !coordinatable) {
          continue;
        }
        final pending = r.status == PickupRequestStatus.pending;
        _moveRequest(
          r,
          PickupRequestStatus.expired,
          (x) => x.copyWith(
            decisionReason: pending ? why : pickupWhy,
            expiredAt: at,
            clearRescheduleProposal: true,
          ),
        );
        _addHistory(
          requestId: r.id,
          donationId: d.id,
          donationName: d.foodName,
          eventType: pending ? 'requestExpired' : 'pickupExpired',
          description: pending
              ? 'Request from ${r.ngoName} expired at the safe-use deadline.'
              : 'Approved pickup with ${r.ngoName} expired before collection '
                    '(${_quantityText(r.requestedQuantity)} ${d.unit} '
                    'released).',
          timestamp: at,
          actorName: 'FoodLink',
          fromStatus: d.status.label,
          toStatus: d.status.label,
          requestFrom: r.status,
          requestTo: PickupRequestStatus.expired,
          reason: pending ? why : pickupWhy,
        );
        _notify(
          recipientId: r.ngoId,
          type: pending ? 'requestExpired' : 'pickupExpired',
          title: pending ? 'Request expired' : 'Pickup expired',
          body: pending
              ? 'Your request for “${d.foodName}” expired because the food '
                    'passed its safe-use deadline.'
              : 'Your approved pickup of “${d.foodName}” expired because it '
                    'was not collected before the safe-use deadline.',
          donationId: d.id,
          requestId: r.id,
        );
        if (pending) {
          closedPending++;
        } else {
          closedPickups++;
        }
      }
      final marked = d.copyWith(expiredAt: at, updatedAt: at);
      donationRepository.update(marked);
      if (d.status == DonationStatus.underReview) {
        _setDonationStatus(marked, DonationStatus.expired);
      } else {
        _syncDonationStatus(d.id);
      }
      final after = donationRepository.getById(d.id)!;
      final parts = [
        if (closedPending > 0)
          '$closedPending pending '
              '${closedPending == 1 ? 'request was' : 'requests were'} closed',
        if (closedPickups > 0)
          '$closedPickups uncollected '
              '${closedPickups == 1 ? 'pickup was' : 'pickups were'} closed',
      ];
      _addHistory(
        donationId: d.id,
        donationName: d.foodName,
        eventType: 'donationExpired',
        description: parts.isEmpty
            ? 'Listing expired at its safe-use deadline.'
            : 'Listing expired at its safe-use deadline; ${parts.join(' and ')}.',
        timestamp: at,
        actorName: 'FoodLink',
        fromStatus: d.status.label,
        toStatus: after.status.label,
        reason: why,
      );
      _notify(
        recipientId: d.donorId,
        type: 'donationExpired',
        title: 'Donation expired',
        body: closedPickups == 0
            ? '“${d.foodName}” passed its safe-use deadline and is no longer '
                  'shown to NGOs.'
            : '“${d.foodName}” passed its safe-use deadline. Uncollected '
                  'pickups were closed.',
        donationId: d.id,
      );
      if (closedPickups > 0) {
        _notifyAdmins(
          type: 'pickupExpired',
          title: 'Pickups expired',
          body:
              '“${d.foodName}” passed its safe-use deadline with uncollected '
              'pickups.',
          donationId: d.id,
        );
      }
      count++;
    }
    return count;
  }

  // ------------------------------------------------------------------
  // Donation actions — SRS business rules enforced here.
  // ------------------------------------------------------------------

  static const int maxReasonLength = 300;
  static const int maxInstructionsLength = 500;

  /// Shared listing validation (SRS FR-10, FR-11, FR-12, BR-01). Throws
  /// [ArgumentError] with a user-readable message.
  void _validateListing({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    required String notes,
    required FoodInfo? foodInfo,
    required bool declarationAccepted,
  }) {
    final now = DateTime.now();
    if (foodName.trim().isEmpty) {
      throw ArgumentError('Please enter the food name.');
    }
    if (foodName.trim().length > 80) {
      throw ArgumentError('Food name must be 80 characters or fewer.');
    }
    if (!foodCategories.contains(category)) {
      throw ArgumentError('Please choose a food category.');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }
    if (!quantityUnits.contains(unit)) {
      throw ArgumentError('Please choose a unit.');
    }
    if (safeUseDeadline.isBefore(now)) {
      throw ArgumentError('Safe-use deadline must be in the future.');
    }
    if (!pickupEnd.isAfter(pickupStart)) {
      throw ArgumentError('Pickup end time must be after the start time.');
    }
    // BR-01: the pickup window must still be open (it may already have
    // started, but not ended).
    if (!pickupEnd.isAfter(now)) {
      throw ArgumentError('The pickup window must end in the future.');
    }
    if (pickupArea.trim().isEmpty) {
      throw ArgumentError('Please enter the general pickup area.');
    }
    if (notes.trim().length > 500) {
      throw ArgumentError('Notes must be 500 characters or fewer.');
    }
    if (foodInfo == null) {
      throw ArgumentError('Please add the food details.');
    }
    final infoError = foodInfo.validate(now: now);
    if (infoError != null) {
      throw ArgumentError(infoError);
    }
    if (!declarationAccepted) {
      throw ArgumentError('Please confirm the food safety declaration.');
    }
  }

  /// Creates a listing (SRS FR-10, FR-11, FR-12, BR-01). [divisible] must
  /// be chosen explicitly by the donor (FR-11).
  DonationModel createDonation({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    required bool divisible,
    required FoodInfo foodInfo,
    required bool declarationAccepted,
    String notes = '',
    List<LocalAttachment> photos = const <LocalAttachment>[],
    bool publish = true,
  }) => _withPickupSync(
    () => _createDonationImpl(
      foodName: foodName,
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea,
      divisible: divisible,
      foodInfo: foodInfo,
      declarationAccepted: declarationAccepted,
      notes: notes,
      photos: photos,
      publish: publish,
    ),
  );

  DonationModel _createDonationImpl({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    required bool divisible,
    required FoodInfo foodInfo,
    required bool declarationAccepted,
    String notes = '',
    List<LocalAttachment> photos = const <LocalAttachment>[],
    bool publish = true,
  }) {
    _requireNotSuspended();
    final donor = currentDonor;
    if (donor == null) {
      throw StateError('No donor is signed in.');
    }
    if (donor.role != 'Donor') {
      throw StateError('Only a donor account can create donations.');
    }
    _validateListing(
      foodName: foodName,
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea,
      notes: notes,
      foodInfo: foodInfo,
      declarationAccepted: declarationAccepted,
    );
    _validatePhotos(photos);
    final now = DateTime.now();
    final donation = DonationModel(
      id: _nextId('don'),
      donorId: donor.id,
      donorName: donor.name,
      foodName: foodName.trim(),
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea.trim(),
      notes: notes.trim(),
      // §6.3 Draft: saved but not published, invisible to NGOs.
      status: publish ? DonationStatus.available : DonationStatus.draft,
      createdAt: now,
      updatedAt: now,
      divisible: divisible,
      foodInfo: foodInfo.trimmed(),
      declarationAccepted: declarationAccepted,
      photos: List<LocalAttachment>.unmodifiable(photos),
      remainingQuantity: quantity,
    );
    donationRepository.create(donation);
    _persistDonation(
      (store) => store.createDonation(donation, actorUid: donor.id),
    );
    _queueImageSync(donation: donation, keptRefs: const [], newPhotos: photos);
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: publish ? 'created' : 'draftSaved',
      description: publish
          ? 'Donation created.'
          : 'Donation saved as a draft (not visible to NGOs).',
      toStatus: donation.status.label,
    );
    notifyListeners();
    return donation;
  }

  /// DEC-19 (Spark): at most 5 validated JPEG/PNG photos, each
  /// at most 180 KB after picker compression.
  static void _validatePhotos(List<LocalAttachment> photos) {
    validateAttachmentCount(AttachmentPurpose.donationPhoto, photos.length);
    for (final p in photos) {
      if (!AttachmentPurpose.donationPhoto.allowedTypes.contains(p.type) ||
          p.sizeBytes <= 0 ||
          p.sizeBytes > AttachmentPurpose.donationPhoto.maxBytes) {
        throw ArgumentError('${p.fileName} is not an accepted photo.');
      }
    }
  }

  /// Publishes a draft (SRS §6.3 Draft → Available). The listing is
  /// validated again, because its pickup window may have passed since
  /// the draft was saved (BR-01).
  DonationModel publishDonation(String donationId) =>
      _withPickupSync(() => _publishDonationImpl(donationId));

  DonationModel _publishDonationImpl(String donationId) {
    final draft = _requireOwnedDonation(donationId, 'publish');
    if (draft.status != DonationStatus.draft) {
      throw StateError('Only a draft can be published.');
    }
    final info = draft.foodInfo;
    if (info == null) {
      throw ArgumentError('Add the food information before publishing.');
    }
    _validateListing(
      foodName: draft.foodName,
      category: draft.category,
      quantity: draft.quantity,
      unit: draft.unit,
      safeUseDeadline: draft.safeUseDeadline,
      pickupStart: draft.pickupStart,
      pickupEnd: draft.pickupEnd,
      pickupArea: draft.pickupArea,
      notes: draft.notes,
      foodInfo: info,
      declarationAccepted: draft.declarationAccepted,
    );
    final published = _setDonationStatus(draft, DonationStatus.available);
    _persistDonation(
      (store) => store.updateDonation(published, actorUid: published.donorId),
    );
    _addHistory(
      donationId: draft.id,
      donationName: draft.foodName,
      eventType: 'donationPublished',
      description: 'Draft published; NGOs can now see it.',
      fromStatus: DonationStatus.draft.label,
      toStatus: DonationStatus.available.label,
    );
    notifyListeners();
    return published;
  }

  /// Loads a donation and checks the signed-in donor owns it.
  DonationModel _requireOwnedDonation(String donationId, String action) {
    _requireNotSuspended();
    final donation = donationRepository.getById(donationId);
    if (donation == null) {
      throw StateError('Donation not found.');
    }
    final donor = currentDonor;
    if (donor == null || donation.donorId != donor.id) {
      throw StateError('Only the donor who owns this donation can $action it.');
    }
    return donation;
  }

  /// Edits a listing (SRS FR-15). Allowed only while it is Available or
  /// Requested (no approval exists). The quantity cannot drop below a
  /// pending request, so no pending request becomes invalid (BR-05).
  /// [divisible], [foodInfo] and [declarationAccepted] keep their
  /// current values when omitted.
  DonationModel updateDonation(
    DonationModel existing, {
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    String notes = '',
    bool? divisible,
    FoodInfo? foodInfo,
    bool? declarationAccepted,
    List<LocalAttachment>? photos,
    List<LocalAttachment>? newPhotos,
    List<String>? keptImageRefs,
  }) => _withPickupSync(
    () => _updateDonationImpl(
      existing,
      foodName: foodName,
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea,
      notes: notes,
      divisible: divisible,
      foodInfo: foodInfo,
      declarationAccepted: declarationAccepted,
      photos: photos,
      newPhotos: newPhotos,
      keptImageRefs: keptImageRefs,
    ),
  );

  DonationModel _updateDonationImpl(
    DonationModel existing, {
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    String notes = '',
    bool? divisible,
    FoodInfo? foodInfo,
    bool? declarationAccepted,
    List<LocalAttachment>? photos,
    List<LocalAttachment>? newPhotos,
    List<String>? keptImageRefs,
  }) {
    _expireDue();
    final current = _requireOwnedDonation(existing.id, 'edit');
    if (!current.status.isEditable) {
      throw StateError(
        'This donation cannot be edited because it is ${current.status.label}.',
      );
    }
    if (activeAllocations(current.id).isNotEmpty) {
      throw StateError(
        'This donation cannot be edited because part of it is reserved.',
      );
    }
    final info = foodInfo ?? current.foodInfo;
    final declared = declarationAccepted ?? current.declarationAccepted;
    _validateListing(
      foodName: foodName,
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea,
      notes: notes,
      foodInfo: info,
      declarationAccepted: declared,
    );
    if (photos != null) _validatePhotos(photos);
    // Phase 7: uploaded-photo bookkeeping. [keptImageRefs] are the
    // already-uploaded photos the donor kept; [newPhotos] are newly
    // picked files to upload. Together they obey DEC-19's maximum,
    // and kept references must be this donation's own.
    final keptRefs = keptImageRefs ?? current.imageRefs;
    for (final ref in keptRefs) {
      if (!current.imageRefs.contains(ref)) {
        throw StateError('That photo does not belong to this donation.');
      }
    }
    if (newPhotos != null) _validatePhotos(newPhotos);
    validateAttachmentCount(
      AttachmentPurpose.donationPhoto,
      keptRefs.length + (newPhotos?.length ?? 0),
    );
    final pendingMax = largestPendingQuantity(current.id);
    if (quantity < pendingMax) {
      throw ArgumentError(
        'Quantity cannot be less than a pending request '
        '(${_quantityText(pendingMax)} ${current.unit}).',
      );
    }
    if (unit != current.unit && pendingMax > 0) {
      throw ArgumentError(
        'The unit cannot change while pickup requests are pending.',
      );
    }
    final updated = current.copyWith(
      foodName: foodName.trim(),
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea.trim(),
      notes: notes.trim(),
      updatedAt: DateTime.now(),
      divisible: divisible,
      foodInfo: info!.trimmed(),
      declarationAccepted: declared,
      photos: photos == null
          ? null
          : List<LocalAttachment>.unmodifiable(photos),
      imageRefs: keptRefs,
      remainingQuantity: quantity - current.allocatedQuantity < 0
          ? 0
          : quantity - current.allocatedQuantity,
    );
    donationRepository.update(updated);
    _persistDonation(
      (store) => store.updateDonation(updated, actorUid: updated.donorId),
    );
    _queueImageSync(
      donation: updated,
      keptRefs: keptRefs,
      newPhotos: newPhotos ?? const [],
      removedRefs: [
        for (final ref in current.imageRefs)
          if (!keptRefs.contains(ref)) ref,
      ],
    );
    // FR-39: record what changed (previous → new). Editing never changes
    // the listing status, so from and to are the same status: the entry
    // is not shown as a transition.
    final changes = _donationChanges(current, updated);
    final stage = partialStageLabel(updated) ?? updated.status.label;
    _addHistory(
      donationId: updated.id,
      donationName: updated.foodName,
      eventType: 'donationUpdated',
      description: changes.isEmpty
          ? 'Donation details updated (no listing fields changed).'
          : 'Donation details updated: ${changes.join('; ')}.',
      fromStatus: stage,
      toStatus: stage,
    );
    for (final request in requestsFor(updated.id)) {
      if (request.status == PickupRequestStatus.pending) {
        _notify(
          recipientId: request.ngoId,
          type: 'donationUpdated',
          title: 'Donation details changed',
          body:
              'The donor updated “${updated.foodName}”. Check the details '
              'before pickup.',
          donationId: updated.id,
          requestId: request.id,
        );
      }
    }
    notifyListeners();
    return updated;
  }

  /// Cancels a listing with a reason (SRS FR-15, BR-13). Pending requests
  /// are cancelled with the same reason and their NGOs are notified.
  void cancelDonation(String donationId, {required String reason}) {
    final before = donationRepository.getById(donationId);
    _withPickupSync(() => _cancelDonationImpl(donationId, reason: reason));
    // Queued after the pickup batch above, so the references are
    // cleared in Firestore before the objects are deleted.
    if (before != null) _queueImageCleanup(before);
  }

  void _cancelDonationImpl(String donationId, {required String reason}) {
    final donation = _requireOwnedDonation(donationId, 'cancel');
    if (!donation.status.isEditable) {
      throw StateError(
        'This donation cannot be cancelled because it is ${donation.status.label}.',
      );
    }
    if (activeAllocations(donation.id).isNotEmpty) {
      throw StateError(
        'This donation cannot be cancelled because part of it is reserved. '
        'Cancel the approved pickups first.',
      );
    }
    final why = _requireReason(reason);
    _setDonationStatus(
      donation,
      DonationStatus.cancelled,
      // Phase 7: references are cleared with the cancel write and
      // the objects deleted on the persistence chain, so a
      // cancelled listing leaves neither orphans nor dangling refs.
      (d) => d.copyWith(
        cancellationReason: why,
        photos: const <LocalAttachment>[],
        imageRefs: const <String>[],
      ),
    );
    // With a pickup store, the atomic pickup batch writes the
    // donation workflow fields together with the pending-request
    // closures; a separate donation-store cancel would race it.
    if (requestStore == null) {
      _persistDonation(
        (store) => store.cancelDonation(
          donation.id,
          actorUid: donation.donorId,
          reason: why,
        ),
      );
    }
    // Pending requests for a cancelled donation are cancelled too,
    // so their status stays consistent with the donation (FR-38).
    for (final request in requestsFor(donationId)) {
      if (request.status == PickupRequestStatus.pending) {
        _moveRequest(
          request,
          PickupRequestStatus.cancelled,
          (r) => r.copyWith(decisionReason: why),
        );
        _addHistory(
          requestId: request.id,
          donationId: donation.id,
          donationName: donation.foodName,
          eventType: 'requestCancelled',
          description:
              'Request from ${request.ngoName} closed because the donation '
              'was cancelled.',
          fromStatus: donation.status.label,
          toStatus: DonationStatus.cancelled.label,
          requestFrom: PickupRequestStatus.pending,
          requestTo: PickupRequestStatus.cancelled,
          reason: why,
        );
        _notify(
          recipientId: request.ngoId,
          type: 'donationCancelled',
          title: 'Donation cancelled',
          body:
              'The donor cancelled “${donation.foodName}”, so your request '
              'was cancelled. Reason: $why',
          donationId: donation.id,
          requestId: request.id,
        );
      }
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationCancelled',
      description: 'Donation cancelled by donor.',
      fromStatus: donation.status.label,
      toStatus: DonationStatus.cancelled.label,
      reason: why,
    );
    notifyListeners();
  }

  /// Trims [reason] and checks it is present and not too long (BR-13).
  static String _requireReason(String reason) {
    final why = reason.trim();
    if (why.isEmpty) {
      throw ArgumentError('Please give a reason.');
    }
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    return why;
  }

  // ------------------------------------------------------------------
  // Pickup-request decisions — SRS FR-17, FR-35 – FR-38, BR-05 – BR-08.
  // ------------------------------------------------------------------

  /// Approves a pending request as an allocation. Non-divisible: one
  /// approval reserves the whole lot (FR-37, BR-07). Divisible: several
  /// approvals while their total fits the quantity (FR-36, BR-06). The
  /// checks and the update run in one synchronous step, so two approvals
  /// can never over-reserve (FR-35, BR-08 — server transaction later).
  void approveRequest(String requestId) => _withPickupSync(
    () => _approveRequestImpl(requestId),
    // Approval-time recheck snapshot when the NGO is known locally;
    // otherwise the repository/rules trusted-document check (and
    // Functions after deployment) is authoritative.
    requester: () =>
        userById(requestRepository.getById(requestId)?.ngoId ?? ''),
  );

  void _approveRequestImpl(String requestId) {
    _requireNotSuspended();
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be approved. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    // Ownership is required; a signed-out caller is refused too (FR-17,
    // TC-17).
    if (currentDonor == null || donation.donorId != currentDonor!.id) {
      throw StateError(
        'Only the donor who owns this donation can approve its requests.',
      );
    }
    final active = activeAllocations(donation.id);
    if (!donation.divisible && active.isNotEmpty) {
      throw StateError(
        'This donation already has an approved pickup request. '
        'A donation cannot have more than one active approved request.',
      );
    }
    if (donation.underReview) {
      throw StateError(
        'This listing is under administrator review, so requests cannot be '
        'approved until the review ends.',
      );
    }
    if (donation.isExpired) {
      throw StateError(
        'This donation is past its safe-use deadline and cannot be approved.',
      );
    }
    if (!donation.status.isOpen) {
      throw StateError(
        'This donation cannot be approved because it is ${donation.status.label}.',
      );
    }
    if (active.any((r) => r.ngoId == request.ngoId)) {
      throw StateError(
        'This NGO already has an approved allocation for this donation.',
      );
    }
    // BR-04: the requester must still be a verified, active NGO.
    final requester = userById(request.ngoId);
    if (requester != null && ngoRequestBlockedReason(requester) != null) {
      throw StateError(
        'This NGO is not currently verified and active, so the request '
        'cannot be approved.',
      );
    }
    // BR-05 / BR-06: the request must fit what is still unallocated.
    final remaining = remainingQuantity(donation);
    if (request.requestedQuantity > remaining) {
      throw StateError(
        active.isEmpty
            ? 'This request is for more than the donation’s current quantity.'
            : 'This request is for more than the remaining '
                  '${_quantityText(remaining)} ${donation.unit}.',
      );
    }
    _moveRequest(request, PickupRequestStatus.approved);
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestApproved',
      description:
          'Pickup request approved for ${request.ngoName} '
          '(${_quantityText(request.requestedQuantity)} ${donation.unit}).',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      requestFrom: PickupRequestStatus.pending,
      requestTo: PickupRequestStatus.approved,
    );
    _notify(
      recipientId: request.ngoId,
      type: 'requestApproved',
      title: 'Request approved',
      body:
          'Your request for “${donation.foodName}” was approved. The donor '
          'will confirm the pickup details.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// Rejects a pending request (SRS FR-17). [reason] is optional ("where
  /// appropriate") and is shared with the NGO.
  void rejectRequest(String requestId, {String reason = ''}) =>
      _withPickupSync(() => _rejectRequestImpl(requestId, reason: reason));

  void _rejectRequestImpl(String requestId, {String reason = ''}) {
    _requireNotSuspended();
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be rejected. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    // Ownership is required; a signed-out caller is refused too (FR-17,
    // TC-17).
    if (currentDonor == null || donation.donorId != currentDonor!.id) {
      throw StateError(
        'Only the donor who owns this donation can reject its requests.',
      );
    }
    final why = reason.trim();
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    _moveRequest(
      request,
      PickupRequestStatus.rejected,
      (r) => r.copyWith(decisionReason: why),
    );
    // FR-38: a rejection never touches approved allocations, and pending
    // requests hold no quantity (BR-09), so the listing status is kept.
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestRejected',
      description: 'Pickup request rejected for ${request.ngoName}.',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      requestFrom: PickupRequestStatus.pending,
      requestTo: PickupRequestStatus.rejected,
      reason: why,
    );
    _notify(
      recipientId: request.ngoId,
      type: 'requestRejected',
      title: 'Request not approved',
      body: why.isEmpty
          ? 'Your request for “${donation.foodName}” was not approved.'
          : 'Your request for “${donation.foodName}” was not approved. '
                'Reason: $why',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // Pickup coordination after approval — SRS FR-18, FR-42, FR-45 –
  // FR-47.
  // ------------------------------------------------------------------

  /// Loads an approved, not-yet-collected allocation on the signed-in
  /// donor's own donation.
  ({PickupRequestModel request, DonationModel donation}) _requireOwnApproved(
    String requestId,
    String action,
  ) {
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final donation = _requireOwnedDonation(request.donationId, action);
    return (
      request: request,
      donation: _requireCoordinatable(request, donation),
    );
  }

  DonationModel _requireCoordinatable(
    PickupRequestModel request,
    DonationModel donation,
  ) {
    if (!request.status.isCoordinatable) {
      throw StateError(
        'Only an approved or scheduled pickup can be changed. This request '
        'is ${request.status.label}.',
      );
    }
    if (isAllocationCollected(request, donation)) {
      throw StateError(
        'This pickup can no longer be changed because it has been collected.',
      );
    }
    if (donation.status == DonationStatus.cancelled ||
        donation.status == DonationStatus.expired) {
      throw StateError(
        'This pickup can no longer be changed because the donation is ${donation.status.label}.',
      );
    }
    return donation;
  }

  /// The donor confirms (or later updates) the pickup time and shares
  /// private pickup instructions with the approved NGO (SRS FR-18, FR-42).
  /// The instructions stay on the request (BR-15) and never go into the
  /// notification text (FR-59).
  ///
  /// While a reschedule proposal is open (FR-33, FR-47) the pickup time
  /// cannot be changed here: the donor must first accept or decline the
  /// NGO's proposal, or wait for the NGO to reply to the donor's own.
  /// This stops the donor silently discarding the other party's
  /// proposal. Changing only the instructions, with the same time, is
  /// still allowed and leaves the proposal open.
  PickupRequestModel confirmPickup(
    String requestId, {
    required DateTime pickupTime,
    required String instructions,
  }) => _withPickupSync(
    () => _confirmPickupImpl(
      requestId,
      pickupTime: pickupTime,
      instructions: instructions,
    ),
  );

  PickupRequestModel _confirmPickupImpl(
    String requestId, {
    required DateTime pickupTime,
    required String instructions,
  }) {
    _expireDue();
    final loaded = _requireOwnApproved(requestId, 'manage');
    final request = loaded.request;
    final donation = loaded.donation;
    _validatePickupTime(pickupTime, donation);
    final details = instructions.trim();
    if (details.isEmpty) {
      throw ArgumentError(
        'Please add the pickup address and instructions for the NGO.',
      );
    }
    if (details.length > maxInstructionsLength) {
      throw ArgumentError(
        'Pickup instructions must be $maxInstructionsLength characters or fewer.',
      );
    }
    final proposal = request.rescheduleProposal;
    if (proposal != null && pickupTime != request.confirmedPickupTime) {
      throw StateError(
        proposal.proposedByRole == 'Donor'
            ? 'Your proposed pickup time is waiting for the NGO\'s reply. '
                  'Wait for the reply before changing the time.'
            : 'The NGO proposed a new pickup time. Accept or decline it '
                  'before changing the time.',
      );
    }
    final isUpdate = request.isPickupConfirmed;
    final previousTime = request.confirmedPickupTime;
    // §6.2: Approved → Scheduled; a no-show is rescheduled the same way.
    // The one-time pickup code (FR-44, DEC-03) is created once.
    final updated = _moveRequest(
      request,
      PickupRequestStatus.scheduled,
      (r) => r.copyWith(
        confirmedPickupTime: pickupTime,
        pickupInstructions: details,
        pickupCode: r.pickupCode.isEmpty ? _newPickupCode() : null,
      ),
    );
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: isUpdate ? 'pickupUpdated' : 'pickupConfirmed',
      description: isUpdate
          ? 'Pickup details updated for ${request.ngoName}'
                '${previousTime != pickupTime ? ' (pickup time ${_timeText(previousTime)} → ${_timeText(pickupTime)})' : ''}.'
          : 'Pickup confirmed with ${request.ngoName}.',
      // FR-39: an update keeps the request Scheduled; the change is the
      // pickup time, recorded in the description.
      fromStatus: donation.status.label,
      toStatus: donation.status.label,
      requestFrom: request.status,
      requestTo: PickupRequestStatus.scheduled,
    );
    _notify(
      recipientId: request.ngoId,
      type: isUpdate ? 'pickupUpdated' : 'pickupConfirmed',
      title: isUpdate ? 'Pickup details changed' : 'Pickup confirmed',
      body: isUpdate
          ? 'The donor changed the pickup for “${donation.foodName}”. Open '
                'the request to see the new details.'
          : 'The donor confirmed the pickup for “${donation.foodName}”. Open '
                'the request to see the pickup details.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  void _validatePickupTime(DateTime time, DonationModel donation) {
    if (time.isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      throw ArgumentError('Pickup time cannot be in the past.');
    }
    if (time.isBefore(donation.pickupStart) ||
        time.isAfter(donation.pickupEnd)) {
      throw ArgumentError(
        "Pickup time must be inside the donor's pickup window.",
      );
    }
    if (time.isAfter(donation.safeUseDeadline)) {
      throw ArgumentError('Pickup time must be before the safe-use deadline.');
    }
  }

  /// The donor cancels an approved pickup with a reason (SRS FR-45,
  /// BR-13). The NGO is notified and the allocation is released in the
  /// same step, so its quantity returns to the donation (FR-35). Decision
  /// DEC-04: allowed until the scheduled pickup time (see
  /// [canCancelApprovedPickup]).
  void cancelApprovedPickup(String requestId, {required String reason}) =>
      _withPickupSync(
        () => _cancelApprovedPickupImpl(requestId, reason: reason),
      );

  void _cancelApprovedPickupImpl(String requestId, {required String reason}) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    // FR-45: the donor or the approved NGO may cancel before collection.
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    // DEC-04: cancellation is allowed until the scheduled pickup time.
    if (!canCancelApprovedPickup(request)) {
      throw StateError(
        'The scheduled pickup time has passed, so this pickup can no longer '
        'be cancelled. Record the collection or report a no-show first.',
      );
    }
    final why = _requireReason(reason);
    _moveRequest(
      request,
      PickupRequestStatus.cancelled,
      (r) => r.copyWith(decisionReason: why, clearRescheduleProposal: true),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    final byDonor = who.role == 'Donor';
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'pickupCancelled',
      description:
          'Approved pickup with ${request.ngoName} cancelled by '
          '${byDonor ? 'donor' : request.ngoName} '
          '(${_quantityText(request.requestedQuantity)} ${donation.unit} released).',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      requestFrom: request.status,
      requestTo: PickupRequestStatus.cancelled,
      reason: why,
    );
    _notify(
      recipientId: byDonor ? request.ngoId : donation.donorId,
      type: 'pickupCancelled',
      title: 'Pickup cancelled',
      body: byDonor
          ? 'The donor cancelled your approved pickup of “${donation.foodName}”. '
                'Reason: $why'
          : '${request.ngoName} cancelled its approved pickup of '
                '“${donation.foodName}”. Reason: $why',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// Who the signed-in user is on [request]: 'Donor' (owner of the
  /// donation) or 'NGO' (the requester). Anyone else is refused.
  ({String role, DonationModel donation}) _participant(
    PickupRequestModel request,
  ) {
    _requireNotSuspended();
    final user = currentDonor;
    final donation = donationRepository.getById(request.donationId);
    if (user == null || donation == null) {
      throw StateError('Pickup request not found.');
    }
    if (user.role == 'Donor' && donation.donorId == user.id) {
      return (role: 'Donor', donation: donation);
    }
    if (user.role == 'NGO' && request.ngoId == user.id) {
      return (role: 'NGO', donation: donation);
    }
    throw StateError('Only the donor and the approved NGO can do this.');
  }

  /// Proposes a new pickup time for an approved allocation (SRS FR-47).
  /// Either participant may propose; the other one accepts or declines.
  /// Only one proposal can be open at a time.
  PickupRequestModel proposeReschedule(
    String requestId, {
    required DateTime newTime,
    String reason = '',
  }) => _withPickupSync(
    () => _proposeRescheduleImpl(requestId, newTime: newTime, reason: reason),
  );

  PickupRequestModel _proposeRescheduleImpl(
    String requestId, {
    required DateTime newTime,
    String reason = '',
  }) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    if (request.rescheduleProposal != null) {
      throw StateError('A new pickup time is already waiting for a reply.');
    }
    _validatePickupTime(newTime, donation);
    final why = reason.trim();
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    final user = currentDonor!;
    final updated = request.copyWith(
      rescheduleProposal: RescheduleProposal(
        proposedTime: newTime,
        proposedByRole: who.role,
        proposedById: user.id,
        proposedByName: user.name,
        createdAt: DateTime.now(),
        reason: why,
      ),
    );
    requestRepository.update(updated);
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'rescheduleProposed',
      description:
          '${user.name} proposed a new pickup time '
          '(${_timeText(request.confirmedPickupTime)} → ${_timeText(newTime)}).',
      fromStatus: donation.status.label,
      toStatus: donation.status.label,
      requestFrom: request.status,
      requestTo: request.status,
      reason: why,
    );
    _notify(
      recipientId: who.role == 'Donor' ? request.ngoId : donation.donorId,
      type: 'rescheduleProposed',
      title: 'New pickup time proposed',
      body:
          '${user.name} proposed a new pickup time for “${donation.foodName}”. '
          'Open the request to reply.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  /// The other participant accepts or declines an open proposal (SRS
  /// FR-47). Accepting makes it the confirmed pickup time.
  PickupRequestModel respondToReschedule(
    String requestId, {
    required bool accept,
    String reason = '',
  }) => _withPickupSync(
    () => _respondToRescheduleImpl(requestId, accept: accept, reason: reason),
  );

  PickupRequestModel _respondToRescheduleImpl(
    String requestId, {
    required bool accept,
    String reason = '',
  }) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    final proposal = request.rescheduleProposal;
    if (proposal == null) {
      throw StateError('There is no new pickup time to reply to.');
    }
    if (proposal.proposedByRole == who.role) {
      throw StateError('The other party must reply to this proposal.');
    }
    final why = reason.trim();
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    if (accept) _validatePickupTime(proposal.proposedTime, donation);
    // Declining clears only the proposal; the previously confirmed time
    // (which may be null if none was confirmed yet) stays as it was.
    final previousTime = request.confirmedPickupTime;
    // Accepting a new time after a no-show reschedules it (§6.2 No-show →
    // Scheduled). Declining changes nothing but the proposal.
    final rescheduled =
        accept &&
        request.status == PickupRequestStatus.noShow &&
        request.pickupInstructions.trim().isNotEmpty;
    final updated = accept
        ? _moveRequest(
            request,
            rescheduled ? PickupRequestStatus.scheduled : request.status,
            (r) => r.copyWith(
              confirmedPickupTime: proposal.proposedTime,
              clearRescheduleProposal: true,
            ),
          )
        : _moveRequest(
            request,
            request.status,
            (r) => r.copyWith(clearRescheduleProposal: true),
          );
    assert(accept || updated.confirmedPickupTime == previousTime);
    requestRepository.update(updated);
    final user = currentDonor!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: accept ? 'rescheduleAccepted' : 'rescheduleDeclined',
      description: accept
          ? '${user.name} accepted the new pickup time '
                '(${_timeText(previousTime)} → ${_timeText(proposal.proposedTime)}).'
          : '${user.name} declined the new pickup time '
                '${_timeText(proposal.proposedTime)}; the pickup stays at '
                '${_timeText(previousTime)}.',
      // FR-39: the request keeps its status (or a no-show is
      // rescheduled); the pickup time change is recorded above.
      fromStatus: donation.status.label,
      toStatus: donation.status.label,
      requestFrom: request.status,
      requestTo: updated.status,
      reason: why,
    );
    _notify(
      recipientId: proposal.proposedById,
      type: accept ? 'rescheduleAccepted' : 'rescheduleDeclined',
      title: accept ? 'New pickup time accepted' : 'New pickup time declined',
      body: accept
          ? 'Your new pickup time for “${donation.foodName}” was accepted.'
          : 'Your new pickup time for “${donation.foodName}” was declined.'
                '${why.isEmpty ? '' : ' Reason: $why'}',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  /// Reports that a scheduled pickup did not happen (SRS FR-46). Allowed
  /// for either participant after the confirmed time has passed. The
  /// report is neutral (§6.4): it does not close the allocation or blame
  /// anyone; the participants then reschedule or cancel with a reason.
  PickupRequestModel reportNoShow(String requestId, {String notes = ''}) =>
      _withPickupSync(() => _reportNoShowImpl(requestId, notes: notes));

  PickupRequestModel _reportNoShowImpl(String requestId, {String notes = ''}) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    if (request.status == PickupRequestStatus.noShow) {
      throw StateError('A no-show has already been reported for this pickup.');
    }
    if (request.status != PickupRequestStatus.scheduled ||
        !request.isPickupConfirmed) {
      throw StateError(
        'A no-show can only be reported for a scheduled pickup.',
      );
    }
    if (!request.confirmedPickupTime!.isBefore(DateTime.now())) {
      throw StateError(
        'A no-show can be reported only after the scheduled pickup time.',
      );
    }
    if (request.noShowReport != null) {
      throw StateError('A no-show has already been reported for this pickup.');
    }
    final text = notes.trim();
    if (text.length > maxReasonLength) {
      throw ArgumentError(
        'Notes must be $maxReasonLength characters or fewer.',
      );
    }
    final user = currentDonor!;
    final updated = _moveRequest(
      request,
      PickupRequestStatus.noShow,
      (r) => r.copyWith(
        noShowReport: NoShowReport(
          reportedByRole: who.role,
          reportedById: user.id,
          reportedAt: DateTime.now(),
          notes: text,
        ),
      ),
    );
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'noShowReported',
      description: 'No-show reported by ${user.name}.',
      fromStatus: donation.status.label,
      toStatus: donation.status.label,
      requestFrom: PickupRequestStatus.scheduled,
      requestTo: PickupRequestStatus.noShow,
      reason: text,
    );
    _notify(
      recipientId: who.role == 'Donor' ? request.ngoId : donation.donorId,
      type: 'noShowReported',
      title: 'No-show reported',
      body:
          'A no-show was reported for the pickup of “${donation.foodName}”. '
          'Open the request to reschedule or cancel.',
      donationId: donation.id,
      requestId: request.id,
    );
    // Important transaction alert for administrators (neutral: no blame,
    // SRS §6.4).
    _notifyAdmins(
      type: 'noShowReported',
      title: 'No-show reported',
      body: 'A no-show was reported for the pickup of “${donation.foodName}”.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  // ------------------------------------------------------------------
  // NGO queries and actions — shared data, same repositories as the
  // Donor side. The NGO reads the same donation/request lists, so a
  // request created here is the same object the donor sees and
  // approves in the donor Pickup Requests screen (FR-16 / FR-17).
  //
  // NOTE: DonorState now serves all roles. The name is kept so the
  // Phase 1 donor files do not need to change.
  // ------------------------------------------------------------------

  /// Donations any NGO may browse (SRS FR-19 / FR-20): eligible across
  /// ALL donors — not donor-scoped like [eligibleDonations] — earliest
  /// safe-use deadline first.
  List<DonationModel> get ngoAvailableDonations {
    final list = donationRepository
        .getAll()
        .where((d) => d.isEligible && !d.isExpired)
        .toList();
    list.sort((a, b) => a.safeUseDeadline.compareTo(b.safeUseDeadline));
    return list;
  }

  /// The signed-in NGO's own requests, newest first.
  List<PickupRequestModel> get myNgoRequests {
    final ngo = currentDonor;
    if (ngo == null) return const <PickupRequestModel>[];
    final list = requestRepository.getByNgo(ngo.id);
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// Lookup of the NGO (or donor) behind a request, for the donor's
  /// Request Details screen. Returns null if the id is unknown.
  UserModel? userById(String id) {
    final matches = auth.users.where((u) => u.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  /// NGO verification label for a requester (SRS FR-16, FR-22). Seeded
  /// demo organisations carry "(demo)" so they are never presented as
  /// genuinely verified partners. Null for unknown or non-NGO accounts.
  String? ngoVerificationLabel(String ngoId) {
    final user = userById(ngoId);
    if (user == null || user.role != 'NGO') return null;
    final label = user.verificationStatus.publicLabel;
    return user.verificationIsDemo ? '$label (demo)' : label;
  }

  /// Browse filter for NGOs (SRS FR-12 / FR-19 / FR-20). Pure function
  /// over [source] so the Browse screen and the tests use one rule:
  /// [query] matches food name, category, area, donor or notes;
  /// [category] / [area] match exactly; [deadlineWithin] keeps
  /// donations whose safe-use deadline falls within that window.
  /// Order of [source] is preserved (earliest deadline first).
  static List<DonationModel> filterNgoDonations(
    List<DonationModel> source, {
    String query = '',
    String? category,
    String? area,
    Duration? deadlineWithin,
    double? minQuantity,
    double Function(DonationModel)? availableOf,
    PickupAvailability pickup = PickupAvailability.any,
    DateTime? now,
  }) {
    final q = query.trim().toLowerCase();
    final reference = now ?? DateTime.now();
    return source.where((d) {
      final info = d.foodInfo;
      if (q.isNotEmpty &&
          !d.foodName.toLowerCase().contains(q) &&
          !d.category.toLowerCase().contains(q) &&
          !d.pickupArea.toLowerCase().contains(q) &&
          !d.donorName.toLowerCase().contains(q) &&
          !d.notes.toLowerCase().contains(q) &&
          !(info != null &&
              ('${info.foodTypeState} ${info.ingredients} ${info.storageMethod}')
                  .toLowerCase()
                  .contains(q))) {
        return false;
      }
      // FR-27: quantity still available to NGOs.
      if (minQuantity != null &&
          (availableOf?.call(d) ?? d.quantity) < minQuantity) {
        return false;
      }
      if (!pickup.matches(d, reference)) return false;
      if (category != null && d.category != category) return false;
      if (area != null && d.pickupArea != area) return false;
      if (deadlineWithin != null &&
          d.safeUseDeadline.isAfter(reference.add(deadlineWithin))) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Distinct pickup areas among the donations NGOs can browse, for
  /// the location filter.
  List<String> get ngoPickupAreas {
    final areas = ngoAvailableDonations.map((d) => d.pickupArea).toSet()
      ..removeWhere((a) => a.trim().isEmpty);
    return areas.toList()..sort();
  }

  /// Where a request stands in the full workflow. Approved requests take
  /// their Collected / Delivered stage from the allocation record (older
  /// records: from the donation).
  NgoRequestStage requestStage(PickupRequestModel request) {
    switch (request.status) {
      case PickupRequestStatus.pending:
        return NgoRequestStage.pending;
      case PickupRequestStatus.rejected:
        return NgoRequestStage.rejected;
      case PickupRequestStatus.cancelled:
        return request.isRefusedAtCollection
            ? NgoRequestStage.notCollected
            : NgoRequestStage.cancelled;
      case PickupRequestStatus.expired:
        return NgoRequestStage.expired;
      case PickupRequestStatus.scheduled:
        return NgoRequestStage.scheduled;
      case PickupRequestStatus.collected:
        return NgoRequestStage.collected;
      case PickupRequestStatus.delivered:
        return NgoRequestStage.delivered;
      case PickupRequestStatus.noShow:
        return NgoRequestStage.noShow;
      case PickupRequestStatus.disputed:
        return NgoRequestStage.disputed;
      case PickupRequestStatus.approved:
        // Older records: collection taken from the donation.
        final donation = donationRepository.getById(request.donationId);
        if (donation != null && isAllocationDelivered(request, donation)) {
          return NgoRequestStage.delivered;
        }
        if (donation != null && isAllocationCollected(request, donation)) {
          return NgoRequestStage.collected;
        }
        return NgoRequestStage.approved;
    }
  }

  /// The signed-in NGO's open (pending or approved) request for a
  /// donation, if any. Used to show "Request Submitted" instead of a
  /// second request button.
  PickupRequestModel? myOpenRequestFor(String donationId) {
    for (final r in myNgoRequests) {
      if (r.donationId == donationId &&
          (r.status == PickupRequestStatus.pending ||
              r.status.holdsAllocation)) {
        return r;
      }
    }
    return null;
  }

  int _ngoStageCount(NgoRequestStage stage) =>
      myNgoRequests.where((r) => requestStage(r) == stage).length;

  int get ngoPendingCount => _ngoStageCount(NgoRequestStage.pending);

  /// Approved pickups not yet collected: Approved, Scheduled or No-show.
  int get ngoApprovedCount =>
      _ngoStageCount(NgoRequestStage.approved) +
      _ngoStageCount(NgoRequestStage.scheduled) +
      _ngoStageCount(NgoRequestStage.noShow);
  int get ngoCollectedCount => _ngoStageCount(NgoRequestStage.collected);
  int get ngoDeliveredCount => _ngoStageCount(NgoRequestStage.delivered);
  int get ngoRejectedCount => _ngoStageCount(NgoRequestStage.rejected);
  int get ngoCancelledCount => _ngoStageCount(NgoRequestStage.cancelled);

  /// Current requests: pending, approved (awaiting collection) or
  /// collected (awaiting delivery), newest first.
  List<PickupRequestModel> get ngoActiveRequests =>
      myNgoRequests.where((r) => requestStage(r).isActive).toList();

  /// Previous requests with a final status: delivered, rejected or
  /// cancelled, newest first.
  List<PickupRequestModel> get ngoPastRequests =>
      myNgoRequests.where((r) => requestStage(r).isFinal).toList();

  UserModel _requireNgo() {
    _requireNotSuspended();
    final ngo = currentDonor;
    if (ngo == null || ngo.role != 'NGO') {
      throw StateError('Please sign in with an NGO account.');
    }
    return ngo;
  }

  /// Loads a request and checks it belongs to the signed-in NGO, so
  /// only the requesting NGO can cancel / collect / deliver it.
  PickupRequestModel _requireOwnRequest(UserModel ngo, String requestId) {
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (request.ngoId != ngo.id) {
      throw StateError('You can only update your own pickup requests.');
    }
    return request;
  }

  /// NGO requests a pickup for a donation (SRS FR-13 / FR-14).
  ///
  /// [quantity] defaults to the whole donation and may not exceed it.
  /// [proposedPickupTime] defaults to the start of the donor's pickup
  /// window; an explicit time must not be in the past or after the
  /// safe-use deadline. The request is created in the shared
  /// [requestRepository] with the signed-in NGO's real id, name and
  /// contact, so it appears in the donor's Pickup Requests screen and
  /// the Admin monitoring screens immediately. An Available donation
  /// becomes Requested.
  PickupRequestModel requestPickup(
    String donationId, {
    double? quantity,
    DateTime? proposedPickupTime,
    String message = '',
  }) => _withPickupSync(
    () => _requestPickupImpl(
      donationId,
      quantity: quantity,
      proposedPickupTime: proposedPickupTime,
      message: message,
    ),
  );

  PickupRequestModel _requestPickupImpl(
    String donationId, {
    double? quantity,
    DateTime? proposedPickupTime,
    String message = '',
  }) {
    final ngo = _requireNgo();
    // BR-04 / FR-24: only verified, active NGOs with a verified email
    // make live requests (FR-03: email verification is separate from
    // NGO verification and is checked independently).
    final blocked = ngoRequestBlockedReason(ngo);
    if (blocked != null) throw StateError(blocked);
    _expireDue();
    final donation = donationRepository.getById(donationId);
    // Eligible means Available or Requested and not expired: several
    // NGOs may hold pending requests for one donation, and only an
    // approval reserves it. Cancelled, removed, reserved, collected,
    // delivered and expired donations cannot receive new requests.
    if (donation == null || !donation.isEligible) {
      throw StateError('This donation is no longer available.');
    }
    final alreadyRequested = requestRepository
        .getByNgo(ngo.id)
        .any(
          (r) =>
              r.donationId == donationId &&
              (r.status == PickupRequestStatus.pending ||
                  r.status.holdsAllocation),
        );
    if (alreadyRequested) {
      throw StateError('You have already requested this donation.');
    }
    // BR-05: 0 < requested <= available. For a divisible donation the
    // available quantity is what is not yet allocated.
    if (donation.donorId == ngo.id) {
      throw StateError('You cannot request your own donation.');
    }
    final available = remainingQuantity(donation);
    final requested =
        quantity ?? (donation.divisible ? available : donation.quantity);
    if (!donation.divisible && (requested - donation.quantity).abs() > 1e-9) {
      throw ArgumentError(
        'This donation is not divisible; request the whole quantity.',
      );
    }
    if (!requested.isFinite || requested <= 0) {
      throw ArgumentError('Requested quantity must be greater than zero.');
    }
    if (requested > available) {
      throw ArgumentError(
        'Requested quantity cannot be more than the available '
        '${_quantityText(available)} ${donation.unit}.',
      );
    }
    final now = DateTime.now();
    final pickupTime =
        proposedPickupTime ??
        (donation.pickupStart.isAfter(now) ? donation.pickupStart : now);
    _validatePickupTime(pickupTime, donation);
    final note = message.trim();
    if (note.length > 300) {
      throw ArgumentError('Message must be 300 characters or fewer.');
    }
    final request = PickupRequestModel(
      id: _nextId('req'),
      donationId: donation.id,
      donorId: donation.donorId,
      donationName: donation.foodName,
      ngoId: ngo.id,
      ngoName: ngo.name,
      ngoContact: ngo.phone.isEmpty ? ngo.email : '${ngo.email} • ${ngo.phone}',
      requestedQuantity: requested,
      unit: donation.unit,
      proposedPickupTime: pickupTime,
      status: PickupRequestStatus.pending,
      createdAt: DateTime.now(),
      message: note.isEmpty ? 'Pickup requested by ${ngo.name}.' : note,
    );
    requestRepository.create(request);
    // BR-09: a pending request holds no quantity, so the listing status
    // does not change (DEC-12 removed the prototype "Requested" status).
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestReceived',
      description: 'Pickup request received from ${ngo.name}.',
      fromStatus: donation.status.label,
      toStatus: donation.status.label,
      requestTo: PickupRequestStatus.pending,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'requestReceived',
      title: 'New pickup request',
      body:
          '${ngo.name} requested ${_quantityText(requested)} ${donation.unit} '
          'of ${donation.foodName}.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return request;
  }

  /// Human-readable "field previous → new" list for a donation edit
  /// (SRS FR-39). Private notes are summarised, not copied.
  static List<String> _donationChanges(DonationModel a, DonationModel b) {
    String qty(DonationModel d) => '${_quantityText(d.quantity)} ${d.unit}';
    String window(DonationModel d) =>
        '${DonorFormat.dateTime(d.pickupStart)} – '
        '${DonorFormat.dateTime(d.pickupEnd)}';
    return [
      if (a.foodName != b.foodName) 'name "${a.foodName}" → "${b.foodName}"',
      if (a.category != b.category) 'category ${a.category} → ${b.category}',
      if (a.quantity != b.quantity || a.unit != b.unit)
        'quantity ${qty(a)} → ${qty(b)}',
      if (a.divisible != b.divisible)
        b.divisible ? 'now divisible' : 'no longer divisible',
      if (a.safeUseDeadline != b.safeUseDeadline)
        'safe-use deadline ${DonorFormat.dateTime(a.safeUseDeadline)} → '
            '${DonorFormat.dateTime(b.safeUseDeadline)}',
      if (a.pickupStart != b.pickupStart || a.pickupEnd != b.pickupEnd)
        'pickup window ${window(a)} → ${window(b)}',
      if (a.pickupArea != b.pickupArea)
        'pickup area "${a.pickupArea}" → "${b.pickupArea}"',
      if (a.notes != b.notes) 'notes changed',
      if (a.foodInfo != b.foodInfo) 'food information changed',
    ];
  }

  /// Pickup time for history text, or "not set" when none is confirmed.
  static String _timeText(DateTime? time) =>
      time == null ? 'not set' : DonorFormat.dateTime(time);

  static String _quantityText(double value) => value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();

  /// NGO cancels its own pending request with a reason (SRS FR-32,
  /// BR-13). A Requested donation with no other pending request returns
  /// to Available.
  void cancelPickupRequest(String requestId, {String reason = ''}) =>
      _withPickupSync(
        () => _cancelPickupRequestImpl(requestId, reason: reason),
      );

  void _cancelPickupRequestImpl(String requestId, {String reason = ''}) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be cancelled. This request is ${request.status.label}.',
      );
    }
    final why = _requireReason(reason);
    _moveRequest(
      request,
      PickupRequestStatus.cancelled,
      (r) => r.copyWith(decisionReason: why),
    );
    final donation = donationRepository.getById(request.donationId);
    if (donation != null) _syncDonationStatus(donation.id);
    final after = donation == null
        ? null
        : donationRepository.getById(donation.id);
    final listingChange =
        donation != null && after != null && donation.status != after.status
        ? ' Listing ${donation.status.label} → ${after.status.label}.'
        : '';
    _addHistory(
      requestId: request.id,
      donationId: request.donationId,
      donationName: request.donationName,
      eventType: 'requestCancelled',
      description: 'Pickup request cancelled by ${ngo.name}.$listingChange',
      // FR-39: the request itself moves Pending → Cancelled (§6.2).
      fromStatus: donation?.status.label ?? '',
      toStatus: after?.status.label ?? '',
      requestFrom: PickupRequestStatus.pending,
      requestTo: PickupRequestStatus.cancelled,
      reason: why,
    );
    if (donation != null) {
      _notify(
        recipientId: donation.donorId,
        type: 'requestCancelled',
        title: 'Request withdrawn',
        body:
            '${ngo.name} withdrew its request for ${donation.foodName}. '
            'Reason: $why',
        donationId: donation.id,
        requestId: request.id,
      );
    }
    notifyListeners();
  }

  /// The donor confirms the handover in the app when the pickup code
  /// cannot be used (SRS FR-44 fallback, decision DEC-03). A reason is
  /// required. The NGO then records the collected quantity without the
  /// code. Allowed once, for a scheduled pickup.
  PickupRequestModel confirmHandoverWithoutCode(
    String requestId, {
    required String reason,
  }) => _withPickupSync(
    () => _confirmHandoverWithoutCodeImpl(requestId, reason: reason),
  );

  PickupRequestModel _confirmHandoverWithoutCodeImpl(
    String requestId, {
    required String reason,
  }) {
    _expireDue();
    final loaded = _requireOwnApproved(requestId, 'confirm the handover for');
    final request = loaded.request;
    final donation = loaded.donation;
    if (request.status != PickupRequestStatus.scheduled) {
      throw StateError('Confirm the pickup time before the handover.');
    }
    if (request.handover != null) {
      throw StateError('The handover has already been confirmed.');
    }
    final why = _requireReason(reason);
    final donor = currentDonor!;
    final updated = _moveRequest(
      request,
      request.status,
      (r) => r.copyWith(
        handover: HandoverConfirmation(
          method: HandoverMethod.donorConfirmed,
          confirmedAt: DateTime.now(),
          confirmedById: donor.id,
          reason: why,
        ),
      ),
    );
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'handoverConfirmed',
      description:
          'Donor confirmed the handover to ${request.ngoName} without the '
          'pickup code.',
      fromStatus: donation.status.label,
      toStatus: donation.status.label,
      requestFrom: request.status,
      requestTo: request.status,
      reason: why,
    );
    _notify(
      recipientId: request.ngoId,
      type: 'handoverConfirmed',
      title: 'Handover confirmed',
      body:
          'The donor confirmed handing over “${donation.foodName}”. Record '
          'the collected quantity to finish the collection.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  /// The requesting NGO records collection of its allocation (SRS FR-43,
  /// FR-44, BR-12; decision DEC-03). The pickup must be Scheduled (§6.2:
  /// Scheduled → Collected). The handover is confirmed either with the
  /// donor's one-time [pickupCode] or by the donor's in-app fallback
  /// confirmation. [actualQuantity] defaults to the approved quantity and
  /// must be between 0 and it. Food past its safe-use deadline must not be
  /// collected. Collection can be recorded once only.
  void markRequestCollected(
    String requestId, {
    double? actualQuantity,
    DateTime? collectedAt,
    String? pickupCode,
  }) => _withPickupSync(
    () => _markRequestCollectedImpl(
      requestId,
      actualQuantity: actualQuantity,
      collectedAt: collectedAt,
      pickupCode: pickupCode,
    ),
    enteredPickupCodeByRequestId: (pickupCode ?? '').trim().isEmpty
        ? const <String, String>{}
        : {requestId: pickupCode!.trim()},
  );

  void _markRequestCollectedImpl(
    String requestId, {
    double? actualQuantity,
    DateTime? collectedAt,
    String? pickupCode,
  }) {
    _expireDue();
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.isRefusedAtCollection) {
      throw StateError('This food was already recorded as not accepted.');
    }
    if (request.status == PickupRequestStatus.expired) {
      throw StateError(
        'This pickup closed at the safe-use deadline, so the food must not '
        'be collected.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (request.status == PickupRequestStatus.collected ||
        request.status == PickupRequestStatus.delivered ||
        isAllocationCollected(request, donation)) {
      throw StateError('This donation has already been collected.');
    }
    if (request.status == PickupRequestStatus.approved) {
      throw StateError(
        'The donor has not confirmed the pickup yet, so collection cannot '
        'be recorded.',
      );
    }
    if (request.status != PickupRequestStatus.scheduled) {
      throw StateError(
        'Only a scheduled pickup can be marked as collected. This request '
        'is ${request.status.label}.',
      );
    }
    if (donation.status == DonationStatus.cancelled ||
        donation.status == DonationStatus.expired ||
        donation.status == DonationStatus.underReview) {
      throw StateError(
        'This donation cannot be collected because it is ${donation.status.label}.',
      );
    }
    if (donation.safeUseDeadline.isBefore(DateTime.now())) {
      throw StateError(
        'This food is past its safe-use deadline and must not be collected.',
      );
    }
    final quantity = actualQuantity ?? request.requestedQuantity;
    if (!quantity.isFinite ||
        quantity < 0 ||
        quantity > request.requestedQuantity) {
      throw ArgumentError(
        'Collected quantity must be between 0 and the approved '
        '${_quantityText(request.requestedQuantity)} ${request.unit}.',
      );
    }
    final now = DateTime.now();
    final when = collectedAt ?? now;
    if (when.isAfter(now.add(const Duration(minutes: 5)))) {
      throw ArgumentError('Collection time cannot be in the future.');
    }
    if (when.isBefore(request.createdAt)) {
      throw ArgumentError(
        'Collection time cannot be before the request was made.',
      );
    }
    // DEC-03: the code, or the donor's fallback confirmation.
    var handover = request.handover;
    if (handover == null) {
      if (request.isCodeLocked) {
        throw StateError(
          'Too many wrong pickup codes. Ask the donor to confirm the '
          'handover in the app.',
        );
      }
      final code = (pickupCode ?? '').trim();
      if (code.isEmpty) {
        throw ArgumentError(
          'Enter the pickup code from the donor, or ask the donor to '
          'confirm the handover in the app.',
        );
      }
      // Cross-device: the NGO's loaded request never carries the
      // code (Phase 6 privacy split), so a non-empty entered code
      // is accepted optimistically and verified by the repository
      // + rules against the private record; a refusal reloads the
      // persisted snapshot and surfaces [pickupSyncError].
      final unverifiableLocally =
          request.pickupCode.isEmpty && requestStore != null;
      if (!unverifiableLocally && code != request.pickupCode) {
        final attempts = request.failedCodeAttempts + 1;
        _moveRequest(
          request,
          request.status,
          (r) => r.copyWith(failedCodeAttempts: attempts),
        );
        _addHistory(
          requestId: request.id,
          donationId: donation.id,
          donationName: donation.foodName,
          eventType: 'pickupCodeFailed',
          description:
              'A wrong pickup code was entered '
              '($attempts of ${PickupRequestModel.maxCodeAttempts}).',
          fromStatus: donation.status.label,
          toStatus: donation.status.label,
        );
        notifyListeners();
        final left = PickupRequestModel.maxCodeAttempts - attempts;
        throw ArgumentError(
          left > 0
              ? 'That pickup code is not correct. $left '
                    '${left == 1 ? 'attempt' : 'attempts'} left.'
              : 'That pickup code is not correct. The code is now locked; '
                    'ask the donor to confirm the handover in the app.',
        );
      }
      handover = HandoverConfirmation(
        method: HandoverMethod.pickupCode,
        confirmedAt: when,
        confirmedById: ngo.id,
      );
    }
    _moveRequest(
      request,
      PickupRequestStatus.collected,
      (r) => r.copyWith(
        collectedQuantity: quantity,
        collectedAt: when,
        handover: handover,
        clearRescheduleProposal: true,
      ),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationCollected',
      description:
          'Collected by ${ngo.name} '
          '(${_quantityText(quantity)} ${donation.unit}; ${handover.label.toLowerCase()}).',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      requestFrom: PickupRequestStatus.scheduled,
      requestTo: PickupRequestStatus.collected,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationCollected',
      title: 'Donation collected',
      body:
          '${ngo.name} collected ${_quantityText(quantity)} ${donation.unit} '
          'of ${donation.foodName}.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// The requesting NGO records the distribution outcome of a collected
  /// allocation (SRS FR-50 – FR-52, BR-11, BR-12, BR-18). The optional
  /// figures are aggregate only and may not exceed the collected
  /// quantity.
  void markRequestDelivered(
    String requestId, {
    double? distributedQuantity,
    double? remainingQuantity,
    DistributionException? exception,
    int? beneficiaryCount,
    DateTime? distributedAt,
    String note = '',
  }) => _withPickupSync(
    () => _markRequestDeliveredImpl(
      requestId,
      distributedQuantity: distributedQuantity,
      remainingQuantity: remainingQuantity,
      exception: exception,
      beneficiaryCount: beneficiaryCount,
      distributedAt: distributedAt,
      note: note,
    ),
  );

  void _markRequestDeliveredImpl(
    String requestId, {
    double? distributedQuantity,
    double? remainingQuantity,
    DistributionException? exception,
    int? beneficiaryCount,
    DateTime? distributedAt,
    String note = '',
  }) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (isAllocationDelivered(request, donation)) {
      throw StateError('This donation has already been delivered.');
    }
    // FR-40, TC-13: Delivered only after Collected (§6.2).
    if (!isAllocationCollected(request, donation)) {
      throw StateError(
        'Mark the donation as collected before marking it as delivered.',
      );
    }
    if (request.status == PickupRequestStatus.disputed) {
      throw StateError(
        'This pickup is disputed. Distribution can be recorded once an '
        'administrator resolves the dispute.',
      );
    }
    // Upper bound for distribution (BR-12: within [0, approved]). When
    // the collected quantity was never recorded, the approved quantity is
    // the only known bound; this does not claim that much was collected.
    final collected = request.collectedQuantity ?? request.requestedQuantity;
    final distributed = distributedQuantity ?? collected;
    if (!distributed.isFinite || distributed < 0 || distributed > collected) {
      throw ArgumentError(
        'Distributed quantity must be between 0 and the collected '
        '${_quantityText(collected)} ${request.unit}.',
      );
    }
    // FR-51: what was not distributed is recorded with a reason.
    final left = remainingQuantity ?? (collected - distributed);
    if (!left.isFinite || left < 0) {
      throw ArgumentError('Remaining quantity cannot be negative.');
    }
    if (distributed + left > collected + 1e-9) {
      throw ArgumentError(
        'Distributed and remaining quantities together cannot be more '
        'than the collected ${_quantityText(collected)} ${request.unit}.',
      );
    }
    final fullyDistributed = distributed >= collected - 1e-9;
    if (!fullyDistributed && exception == null) {
      throw ArgumentError(
        'Please choose why the food was not fully distributed.',
      );
    }
    if (beneficiaryCount != null && beneficiaryCount < 0) {
      throw ArgumentError('Beneficiary count cannot be negative.');
    }
    final text = note.trim();
    if (text.length > maxReasonLength) {
      throw ArgumentError(
        'The note must be $maxReasonLength characters or fewer.',
      );
    }
    if (exception == DistributionException.other && text.isEmpty) {
      throw ArgumentError('Please describe what happened to the rest.');
    }
    final now = DateTime.now();
    final when = distributedAt ?? now;
    if (when.isAfter(now.add(const Duration(minutes: 5)))) {
      throw ArgumentError('Distribution date cannot be in the future.');
    }
    final collectedWhen = request.collectedAt ?? now;
    if (when.isBefore(collectedWhen.subtract(const Duration(minutes: 1)))) {
      throw ArgumentError('Distribution cannot be before collection.');
    }
    // Older records may still be Approved with collection taken from the
    // donation; they move straight to Delivered through Collected.
    final collectedRequest = request.status == PickupRequestStatus.approved
        ? _moveRequest(
            _moveRequest(request, PickupRequestStatus.scheduled),
            PickupRequestStatus.collected,
          )
        : request;
    _moveRequest(
      collectedRequest,
      PickupRequestStatus.delivered,
      (r) => r.copyWith(
        collectedAt: collectedWhen,
        deliveredAt: when,
        distributedQuantity: distributed,
        remainingAfterDistribution: left,
        distributionException: fullyDistributed ? null : exception,
        beneficiaryCount: beneficiaryCount,
        distributionNote: text,
      ),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationDelivered',
      description: 'Delivered by ${ngo.name}.',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      requestFrom: collectedRequest.status,
      requestTo: PickupRequestStatus.delivered,
      reason: text,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationDelivered',
      title: 'Donation delivered',
      body:
          '${ngo.name} distributed ${_quantityText(distributed)} '
          '${donation.unit} of ${donation.foodName}. Thank you!',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// NGO profile editing (SRS FR-04 for NGOs). [phone] is optional for
  /// backward compatibility; when given it must be a valid number.
  void updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
    String? phone,
  }) {
    _requireNotSuspended();
    if (phone != null) {
      final error = Validators.validatePhoneNumber(phone);
      if (error != null) {
        throw StateError(error);
      }
    }
    // One repository write for the organisation fields + phone
    // (Phase 4 performance): updateNgoProfile followed by
    // updateUser emitted the session twice and wrote the profile
    // documents twice for one save. Same shared validation and
    // the same NGO-only refusal updateNgoProfile made.
    final current = currentDonor;
    if (current == null || current.role != 'NGO') {
      throw StateError('Please sign in with an NGO account.');
    }
    AuthRepository.validateNgoProfileUpdate(
      fullName: fullName,
      description: description,
      workingArea: workingArea,
      communitiesServed: communitiesServed,
    );
    final ngo = auth.updateUser(
      current.copyWith(
        name: fullName.trim(),
        ngoDescription: description.trim(),
        workingArea: workingArea.trim(),
        communitiesServed: communitiesServed.trim(),
        phone: phone?.trim(),
      ),
    );
    _addHistory(
      donationId: '',
      donationName: ngo.name,
      eventType: 'profileUpdated',
      description: 'NGO profile updated.',
    );
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // Admin queries and actions.
  // ------------------------------------------------------------------

  /// Admin summary counts, computed live from the shared data
  /// (replaces the hardcoded values in the original dashboard).
  int get totalUsers => auth.users.length;

  int get totalDonationCount => donationRepository.getAll().length;

  int get totalPendingRequestCount => requestRepository
      .getAll()
      .where((r) => r.status == PickupRequestStatus.pending)
      .length;

  /// Collected + delivered donations (same definition as the
  /// original repository's completed-donations count).
  int get totalCollectedCount => donationRepository
      .getAll()
      .where(
        (d) =>
            d.status == DonationStatus.collected ||
            d.status == DonationStatus.completed,
      )
      .length;

  /// All users (admin views).
  List<UserModel> get allUsers => auth.users;

  /// All donations, newest first (admin views).
  List<DonationModel> get allDonations {
    final list = List<DonationModel>.from(donationRepository.getAll());
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// All pickup requests, newest first (admin views).
  List<PickupRequestModel> get allRequests {
    final list = List<PickupRequestModel>.from(requestRepository.getAll());
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int get totalDonors => auth.users.where((u) => u.role == 'Donor').length;

  int get totalNgos => auth.users.where((u) => u.role == 'NGO').length;

  int get activeUserCount =>
      auth.users.where((u) => u.status == AccountStatus.active).length;

  int get suspendedUserCount =>
      auth.users.where((u) => u.status == AccountStatus.suspended).length;

  int donationCountByStatus(DonationStatus status) =>
      donationRepository.getAll().where((d) => d.status == status).length;

  /// Listings removed by an administrator (stored as Cancelled, DEC-12).
  int get removedDonationCount =>
      donationRepository.getAll().where((d) => d.cancelledByAdmin).length;

  int requestCountByStatus(PickupRequestStatus status) =>
      requestRepository.getAll().where((r) => r.status == status).length;

  void _requireAdmin() {
    final user = currentDonor;
    if (user?.role != 'Admin' ||
        user?.status == AccountStatus.suspended ||
        (user?.provisioningPending ?? true)) {
      throw StateError('Only an administrator can perform this action.');
    }
  }

  void _requireNotSuspended() {
    final user = currentDonor;
    if (user == null) {
      throw StateError('Please sign in first.');
    }
    if (user.provisioningPending) {
      throw StateError('Your account is still being set up.');
    }
    if (user.status == AccountStatus.suspended) {
      throw StateError('Your account is suspended.');
    }
  }

  /// Suspend a user account (SRS FR-07, FR-66). Only an admin may do
  /// this; an admin cannot suspend their own account or the only active
  /// admin. A reason is required and recorded in the audit log (BR-16).
  void suspendUser(String userId, {String reason = ''}) {
    _requireAdmin();
    _requireNotSuspended();
    final target = auth.getUserById(userId);
    if (target == null) {
      throw StateError('User not found.');
    }
    if (userId == currentDonor!.id) {
      throw StateError('You cannot suspend your own account.');
    }
    if (target.role == 'Admin' &&
        !auth.users.any(
          (u) =>
              u.role == 'Admin' &&
              u.status == AccountStatus.active &&
              u.id != userId,
        )) {
      throw StateError('Cannot suspend the only administrator account.');
    }
    if (target.status != AccountStatus.active) {
      throw StateError('Only an active account can be suspended.');
    }
    final why = _requireReason(reason);
    // A status change goes through updateTrustedFields, never
    // updateUser (which refuses it), and is then persisted
    // durably to Firestore with its audit entry (rules: active
    // Admin only, never self).
    final updated = target.copyWith(status: AccountStatus.suspended);
    auth.updateTrustedFields(updated);
    _persistTrusted(() => auth.persistAccountStatus(updated, reason: why));
    _recordAccountStatusChange(
      target,
      action: 'accountSuspended',
      from: AccountStatus.active,
      to: AccountStatus.suspended,
      reason: why,
    );
    // Phase 9: account-status changes are a notification event
    // (in-app record here; push follows the same document once
    // trusted delivery deploys). Generic text only (FR-59) — the
    // reason stays in the audit log, never in the notification.
    _notify(
      recipientId: userId,
      type: 'accountStatusChanged',
      title: 'Account suspended',
      body: 'Your account has been suspended. Contact support for help.',
    );
    notifyListeners();
  }

  /// Reactivate a suspended user account (SRS FR-66). Only an admin may
  /// do this, with a recorded reason.
  void activateUser(String userId, {String reason = ''}) {
    _requireAdmin();
    _requireNotSuspended();
    final target = auth.getUserById(userId);
    if (target == null) {
      throw StateError('User not found.');
    }
    if (target.status != AccountStatus.suspended) {
      throw StateError('Only a suspended account can be activated.');
    }
    final why = _requireReason(reason);
    // See suspendUser: session record first, then the durable
    // Firestore write with its audit entry.
    final updated = target.copyWith(status: AccountStatus.active);
    auth.updateTrustedFields(updated);
    _persistTrusted(() => auth.persistAccountStatus(updated, reason: why));
    _recordAccountStatusChange(
      target,
      action: 'accountReactivated',
      from: AccountStatus.suspended,
      to: AccountStatus.active,
      reason: why,
    );
    _notify(
      recipientId: userId,
      type: 'accountStatusChanged',
      title: 'Account reactivated',
      body: 'Your account is active again.',
    );
    notifyListeners();
  }

  /// Remove a donation listing (SRS FR-62). Only an admin may do this,
  /// with a recorded reason. Reserved, collected and delivered donations
  /// cannot be removed; cancelled and already-removed listings are
  /// rejected with their own messages. Pending requests for the
  /// donation are cancelled and the NGOs notified.
  void removeDonation(String donationId, {String reason = ''}) =>
      _withPickupSync(() => _removeDonationImpl(donationId, reason: reason));

  void _removeDonationImpl(String donationId, {String reason = ''}) {
    _requireAdmin();
    _requireNotSuspended();
    final donation = donationRepository.getById(donationId);
    if (donation == null) {
      throw StateError('Donation not found.');
    }
    if (donation.status == DonationStatus.cancelled) {
      throw StateError(
        donation.cancelledByAdmin
            ? 'This listing has already been removed.'
            : 'This listing has already been cancelled.',
      );
    }
    if (donation.status != DonationStatus.available &&
        donation.status != DonationStatus.underReview) {
      throw StateError(
        'This donation cannot be removed because it is ${donation.status.label}.',
      );
    }
    if (activeAllocations(donation.id).isNotEmpty) {
      throw StateError(
        'This donation cannot be removed while it has approved pickups.',
      );
    }
    final why = _requireReason(reason);
    // DEC-12: removal is Cancelled by an administrator.
    _setDonationStatus(
      donation,
      DonationStatus.cancelled,
      (d) => d.copyWith(
        moderationReason: why,
        cancelledByAdmin: true,
        cancellationReason: why,
        clearStatusBeforeReview: true,
      ),
    );
    for (final request in requestsFor(donationId)) {
      if (request.status == PickupRequestStatus.pending) {
        _moveRequest(
          request,
          PickupRequestStatus.cancelled,
          (r) => r.copyWith(
            decisionReason: 'Listing removed by an administrator.',
          ),
        );
        _notify(
          recipientId: request.ngoId,
          type: 'donationRemoved',
          title: 'Listing removed',
          body:
              '“${donation.foodName}” was removed by an administrator, so '
              'your request was cancelled.',
          donationId: donation.id,
          requestId: request.id,
        );
      }
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationRemoved',
      description: 'Donation removed by admin (cancelled by an administrator).',
      fromStatus: donation.status.label,
      toStatus: DonationStatus.cancelled.label,
      reason: why,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationRemoved',
      title: 'Listing removed',
      body:
          '“${donation.foodName}” was removed by an administrator. Open '
          'the listing to see the reason.',
      donationId: donation.id,
    );
    notifyListeners();
  }

  /// Update the signed-in admin's own profile.
  UserModel updateAdminProfile({required String name, required String phone}) {
    _requireAdmin();
    final before = currentDonor!;
    final updated = auth.updateProfile(name: name, phone: phone);
    // FR-68: audited by the admin's stable ID. The phone number itself is
    // not copied into the log (minimal personal data, NFR-03); only the
    // fact that it changed.
    final changes = <String>[
      if (before.name != updated.name)
        'name "${before.name}" → "${updated.name}"',
      if (before.phone != updated.phone) 'phone number changed',
    ];
    if (changes.isNotEmpty) {
      _addHistory(
        donationId: '',
        donationName: updated.name,
        eventType: 'adminProfileUpdated',
        description: 'Administrator profile updated: ${changes.join('; ')}.',
        actorId: updated.id,
        accountId: updated.id,
        auditTarget: AuditTargetType.account,
      );
    }
    notifyListeners();
    return updated;
  }

  // Phase 5 (DEC-06): there is no in-app Admin creation. Admin
  // accounts are provisioned by the project owner only, through the
  // documented trusted process (Phase 4); no state method or screen
  // creates an Admin.
}

/// Quantities for one donation (SRS FR-14, FR-34). [availableToNgos] is
/// what NGOs can still request: the unallocated quantity while the
/// listing is open, 0 once it is fully reserved, closed or expired.
class DonationQuantities {
  const DonationQuantities({
    required this.total,
    required this.reserved,
    required this.collected,
    required this.availableToNgos,
    this.requested = 0,
    this.unrecordedCollections = 0,
    this.recordedCollections = 0,
  });

  final double total;

  /// Sum of pending requests. Pending requests hold no quantity (BR-09).
  final double requested;
  final double reserved;

  /// Sum of recorded collected quantities only (SRS FR-43).
  final double collected;
  final double availableToNgos;

  /// Collected allocations whose quantity was never recorded. Their
  /// quantity is unknown, so it is not added to [collected].
  final int unrecordedCollections;

  /// Collected allocations with a recorded quantity (0 included).
  final int recordedCollections;

  /// The collected amount is entirely unknown: something was collected
  /// but no quantity was ever recorded. UIs show "Not recorded" instead
  /// of [collected] (which is 0). A recorded 0 is not unknown.
  bool get collectedUnknown =>
      unrecordedCollections > 0 && recordedCollections == 0;
}

/// Pickup-availability filter for NGO browsing (SRS FR-27).
enum PickupAvailability { any, openNow, today, next24h }

extension PickupAvailabilityX on PickupAvailability {
  String get label {
    switch (this) {
      case PickupAvailability.any:
        return 'Any pickup time';
      case PickupAvailability.openNow:
        return 'Pickup open now';
      case PickupAvailability.today:
        return 'Pickup today';
      case PickupAvailability.next24h:
        return 'Pickup within 24 hours';
    }
  }

  /// Whether the donor's pickup window overlaps the chosen period.
  bool matches(DonationModel d, DateTime now) {
    bool overlaps(DateTime from, DateTime to) =>
        d.pickupStart.isBefore(to) && d.pickupEnd.isAfter(from);
    switch (this) {
      case PickupAvailability.any:
        return true;
      case PickupAvailability.openNow:
        return !d.pickupStart.isAfter(now) && d.pickupEnd.isAfter(now);
      case PickupAvailability.today:
        final end = DateTime(now.year, now.month, now.day + 1);
        return overlaps(now, end);
      case PickupAvailability.next24h:
        return overlaps(now, now.add(const Duration(hours: 24)));
    }
  }
}
