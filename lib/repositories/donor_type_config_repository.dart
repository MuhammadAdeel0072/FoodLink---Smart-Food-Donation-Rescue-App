import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/donor_type_config.dart';

/// Reads/writes the dynamic donor-type categories
/// (`appConfig/donorTypes`, see `docs/firebase/app-config.md`).
///
/// Spark model: no Cloud Functions. The document is publicly
/// readable (registration is pre-auth and the list is not
/// sensitive); only an active, email-verified Admin document may
/// write it, and every save is batched with an append-only
/// `auditLogs` entry — `firestore.rules` enforces both halves.
abstract class DonorTypeConfigRepository {
  /// Loads the config. An absent document yields the built-in
  /// defaults (`exists == false`, seedable by an Admin); a malformed
  /// document also yields defaults but with `exists == true` so the
  /// manager edits/saves over it instead of offering a seed. Read
  /// failures throw — the state layer decides the fallback.
  Future<DonorTypeConfig> load();

  /// Saves [categories] (validated/normalised by
  /// [DonorTypeConfig.validateForSave]) with `updatedBy = actorUid`
  /// and a server `updatedAt`, batched with an `auditLogs` entry
  /// (`action`, human-readable [details]). Returns the saved config.
  Future<DonorTypeConfig> save(
    List<DonorTypeCategory> categories, {
    required String actorUid,
    required String action,
    required String details,
  });

  /// True when at least one `users` document carries
  /// `donorType == name` (Admin read; `limit(1)`). A referenced
  /// category must be deactivated, not removed, so existing
  /// accounts keep a recognisable type.
  Future<bool> isNameInUse(String name);
}

/// [DonorTypeConfigRepository] backed by Cloud Firestore. The
/// instance is injectable for tests (fake Firestore) and resolved
/// lazily otherwise, so constructing it before Firebase init is
/// safe (same pattern as `FirestoreProfileRepository`).
class FirestoreDonorTypeConfigRepository implements DonorTypeConfigRepository {
  FirestoreDonorTypeConfigRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  static const String appConfigCollection = 'appConfig';
  static const String donorTypesDocId = 'donorTypes';
  static const String usersCollection = 'users';
  static const String auditLogsCollection = 'auditLogs';

  DocumentReference<Map<String, dynamic>> get _doc =>
      _firestore.collection(appConfigCollection).doc(donorTypesDocId);

  @override
  Future<DonorTypeConfig> load() async {
    final snap = await _doc.get();
    final data = snap.data();
    if (data == null) return DonorTypeConfig.defaults();
    return DonorTypeConfig.fromMap(data) ??
        DonorTypeConfig(
          categories: DonorTypeConfig.defaultCategories,
          exists: true,
        );
  }

  @override
  Future<DonorTypeConfig> save(
    List<DonorTypeCategory> categories, {
    required String actorUid,
    required String action,
    required String details,
  }) async {
    final normalised = DonorTypeConfig.validateForSave(categories);
    final batch = _firestore.batch();
    batch.set(_doc, <String, dynamic>{
      'categories': <Map<String, dynamic>>[
        for (final category in normalised) category.toMap(),
      ],
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': actorUid,
    });
    // Same append-only audit shape as the other Admin decisions
    // (profile_repository.dart): actor bound to the caller by rules.
    batch.set(_firestore.collection(auditLogsCollection).doc(), {
      'actorUid': actorUid,
      'action': action,
      'targetId': donorTypesDocId,
      'details': details.length > 1000 ? details.substring(0, 1000) : details,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return DonorTypeConfig(categories: normalised, exists: true);
  }

  @override
  Future<bool> isNameInUse(String name) async {
    final snap = await _firestore
        .collection(usersCollection)
        .where('donorType', isEqualTo: name)
        .limit(1)
        .get();
    return snap.docs.isNotEmpty;
  }
}

/// In-memory fake for tests: holds a config (absent by default, so
/// the seed flow is exercised), records saves/audit entries, and
/// answers [isNameInUse] from a fixed set of referenced names.
class InMemoryDonorTypeConfigRepository implements DonorTypeConfigRepository {
  InMemoryDonorTypeConfigRepository({
    DonorTypeConfig? initial,
    Set<String> inUseNames = const <String>{},
    this.loadError,
  }) : _config = initial,
       _inUseNames = Set<String>.of(inUseNames);

  DonorTypeConfig? _config;
  final Set<String> _inUseNames;

  /// When set, [load] throws it (fallback testing).
  Object? loadError;

  /// Every save, in order: the audit action + details and the
  /// normalised categories written.
  final List<({String action, String details, String actorUid})> auditEntries =
      <({String action, String details, String actorUid})>[];
  final List<List<DonorTypeCategory>> saves = <List<DonorTypeCategory>>[];

  @override
  Future<DonorTypeConfig> load() async {
    final error = loadError;
    if (error != null) throw error;
    return _config ?? DonorTypeConfig.defaults();
  }

  @override
  Future<DonorTypeConfig> save(
    List<DonorTypeCategory> categories, {
    required String actorUid,
    required String action,
    required String details,
  }) async {
    final normalised = DonorTypeConfig.validateForSave(categories);
    _config = DonorTypeConfig(categories: normalised, exists: true);
    saves.add(normalised);
    auditEntries.add((action: action, details: details, actorUid: actorUid));
    return _config!;
  }

  @override
  Future<bool> isNameInUse(String name) async => _inUseNames.contains(name);
}
