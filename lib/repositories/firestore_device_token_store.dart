import 'package:cloud_firestore/cloud_firestore.dart';

import 'push_notification_service.dart';

/// Firestore [DeviceTokenStore] over `deviceTokens/{id}`
/// (`uid`, `token`, `platform`, `createdAt`, `updatedAt` —
/// implementation plan §3/§6).
///
/// Ownership is enforced here (actor must be the token owner) and
/// in `firestore.rules` (own-token read/create/update/delete only,
/// deny by default). Trusted logic (Admin SDK) reads tokens to
/// deliver and prunes invalid/stale ones; no client can read
/// another user's tokens or send anything.
class FirestoreDeviceTokenStore implements DeviceTokenStore {
  FirestoreDeviceTokenStore({FirebaseFirestore? firestore})
    : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _tokens =>
      _db.collection('deviceTokens');

  void _requireOwn(String actorUid, String uid) {
    if (actorUid != uid) {
      throw StateError('A user can only manage their own device tokens.');
    }
  }

  Future<QuerySnapshot<Map<String, dynamic>>> _ownTokenDocs(
    String uid,
    String token,
  ) {
    return _tokens
        .where('uid', isEqualTo: uid)
        .where('token', isEqualTo: token)
        .get();
  }

  @override
  Future<void> saveToken({
    required String actorUid,
    required String uid,
    required String token,
    required String platform,
  }) async {
    _requireOwn(actorUid, uid);
    if (token.isEmpty) throw ArgumentError('Token must not be empty.');
    // Rules allow lowercase platform values only ('ios', 'macos');
    // normalise at the write boundary as defence in depth.
    final platformValue = platform.toLowerCase();
    final existing = await _ownTokenDocs(uid, token);
    if (existing.docs.isEmpty) {
      await _tokens.add({
        'uid': uid,
        'token': token,
        'platform': platformValue,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      // Same device re-registering (sign-in, token refresh to an
      // already-stored value): refresh in place, never duplicate.
      for (final doc in existing.docs) {
        await doc.reference.update({
          'platform': platformValue,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }
  }

  @override
  Future<void> removeToken({
    required String actorUid,
    required String uid,
    required String token,
  }) async {
    _requireOwn(actorUid, uid);
    final existing = await _ownTokenDocs(uid, token);
    for (final doc in existing.docs) {
      await doc.reference.delete();
    }
  }

  @override
  Future<List<String>> tokensForOwnUser({
    required String actorUid,
    required String uid,
  }) async {
    _requireOwn(actorUid, uid);
    final snapshot = await _tokens.where('uid', isEqualTo: uid).get();
    return [
      for (final doc in snapshot.docs)
        if (doc.data()['token'] is String) doc.data()['token'] as String,
    ];
  }
}
