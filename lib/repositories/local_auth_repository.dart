import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/strings/account_strings.dart';
import '../models/user_model.dart';
import '../models/user_role.dart';
import 'auth_repository.dart';

/// Test fake for [AuthRepository]: the same contract, no network, no
/// Firebase.
///
/// It holds a small in-memory user list (seeded by the test, e.g.
/// with the sample profiles in `test/support/sample_users.dart`)
/// plus a map of test email → test credential. The credentials
/// come from the test that constructs it — see
/// `test/support/test_auth.dart` — and never from production code:
/// [UserModel] carries no password, and no password exists in
/// production code, seeds, or fixtures. [register] and [addUser] record
/// the credential they are given, so a test can register an account and
/// sign in to it afterwards.
///
/// Only tests construct this class. The app's default repository is
/// [FirebaseAuthRepository]; no production code path reaches this fake.
class InMemoryLocalAuthRepository implements AuthRepository {
  InMemoryLocalAuthRepository({
    List<UserModel>? seedUsers,
    Map<String, String>? credentials,
  }) : _users = List<UserModel>.from(seedUsers ?? const <UserModel>[]),
       _credentials = <String, String>{
         for (final entry in (credentials ?? const <String, String>{}).entries)
           entry.key.toLowerCase(): entry.value,
       };

  final List<UserModel> _users;

  /// Test credentials by lower-cased email. Populated from the
  /// constructor and by [register]/[addUser].
  final Map<String, String> _credentials;

  /// Emails a verification email was "sent" to, in order (Phase 3).
  /// Tests assert on this instead of real delivery, which never
  /// happens in the VM.
  final List<String> verificationEmailsSent = <String>[];

  /// Emails a password-reset email was "sent" to, in order (Phase 3).
  final List<String> passwordResetEmailsSent = <String>[];

  /// Set by a test to force the next verification send (registration's
  /// or [sendEmailVerification]'s) to fail with a [StateError]
  /// carrying this message.
  String? throwNextVerificationError;

  String? _verificationSendFailure;

  @override
  String? get verificationSendFailure => _verificationSendFailure;

  /// Set by a test to force the next [sendPasswordResetEmail] to fail
  /// with an [ArgumentError] carrying this message.
  String? throwNextResetError;

  /// Test-only: flips the stored record's [UserModel.emailVerified]
  /// without touching the session — the server-side change a test
  /// simulates (the user clicked the link in a real inbox). The
  /// session sees it only through [refreshCurrentUser], exactly like
  /// the Firebase `reload()` flow.
  void setEmailVerified({required String email, required bool verified}) {
    final cleanEmail = email.trim().toLowerCase();
    final index = _users.indexWhere((u) => u.email.toLowerCase() == cleanEmail);
    if (index < 0) return;
    _users[index] = _users[index].copyWith(emailVerified: verified);
  }

  UserModel? _currentUser;
  final StreamController<UserModel?> _controller =
      StreamController<UserModel?>.broadcast();

  void _setCurrentUser(UserModel? user) {
    _currentUser = user;
    _controller.add(user);
  }

  /// Test-only: the credential the fake holds for [email], or null when
  /// it holds none. Test helpers use it to sign in as a user whose
  /// password the test itself supplied (see `test/support/handover.dart`).
  String? credentialForEmail(String email) =>
      _credentials[email.trim().toLowerCase()];

  @override
  UserModel? get currentUser => _currentUser;

  @override
  List<UserModel> get users => List<UserModel>.unmodifiable(_users);

  @override
  Stream<UserModel?> get authStateChanges async* {
    // Mirror Firebase Auth: the stream emits the current session
    // immediately on listen, then every change. The auth gate (Phase 2)
    // resolves its loading state on the first event, so a listener must
    // never wait indefinitely for an event that only a later change
    // produces.
    yield _currentUser;
    yield* _controller.stream;
  }

  int _idSeq = 0;

  @override
  Future<UserModel> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    UserRole role = UserRole.donor,
    String? donorType,
  }) async {
    final cleanEmail = AuthRepository.validateRegistration(
      name: name,
      email: email,
      phone: phone,
      password: password,
      role: role,
      donorType: donorType,
    );
    if (_users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw AccountFieldError(
        AccountField.email,
        AuthRepository.duplicateEmailMessage,
      );
    }
    final prefix = role == UserRole.ngo ? 'ngo' : 'donor';
    // A sequence number keeps IDs unique even for two registrations in
    // the same millisecond.
    _idSeq++;
    final user = UserModel(
      id: '$prefix-${DateTime.now().millisecondsSinceEpoch}-$_idSeq',
      name: name.trim(),
      email: cleanEmail,
      phone: phone.trim(),
      role: role.label,
      donorType: role == UserRole.ngo ? '' : (donorType?.trim() ?? 'Household'),
    );
    _users.add(user);
    // The credential lives only in this fake's map, never on the model.
    _credentials[cleanEmail] = password;
    _setCurrentUser(user);
    // Phase 3 (FR-03): registration sends the verification email,
    // mirroring the Firebase implementation. A forced failure is
    // recorded in [verificationSendFailure] (registration still
    // succeeds), exactly like the real repository.
    final forced = throwNextVerificationError;
    throwNextVerificationError = null;
    if (forced != null) {
      _verificationSendFailure =
          '${AccountStrings.verificationSendFailedOnRegister} ($forced)';
    } else {
      _verificationSendFailure = null;
      verificationEmailsSent.add(cleanEmail);
    }
    return user;
  }

  @override
  Future<UserModel> login({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final user = _users.where((u) => u.email.toLowerCase() == cleanEmail);
    if (user.isEmpty || _credentials[cleanEmail] != password) {
      throw ArgumentError('Incorrect email or password.');
    }
    if (user.first.status == AccountStatus.suspended) {
      throw ArgumentError('This account is suspended.');
    }
    _verificationSendFailure = null;
    _setCurrentUser(user.first);
    return user.first;
  }

  /// Test-only sign-in as a seeded sample account, with no
  /// credential or suspension check: tests use these to put a
  /// session (including a suspended one) in place and prove the
  /// state guards reject it. There is no production equivalent —
  /// the demo preview was removed in Phase 5 (DEC-18), and these
  /// methods exist only on this fake, not on [AuthRepository].
  UserModel _loginAsSample(String id) {
    // Phase 8: sample sign-in is debug/test only, never release.
    if (!kDebugMode) {
      throw StateError('Sample accounts are not available.');
    }
    final user = _users.firstWhere(
      (u) => u.id == id,
      orElse: () => throw StateError('Sample account $id is not seeded.'),
    );
    _setCurrentUser(user);
    return user;
  }

  UserModel loginAsSampleDonor() => _loginAsSample('donor-1');

  UserModel loginAsSampleNgo() => _loginAsSample('ngo-iqtedar');

  UserModel loginAsSampleAdmin() => _loginAsSample('admin-1');

  @override
  Future<UserModel> addUser(UserModel user, {required String password}) async {
    if (_users.any((u) => u.email.toLowerCase() == user.email.toLowerCase())) {
      throw StateError('An account with this email already exists.');
    }
    _users.add(user);
    _credentials[user.email.toLowerCase()] = password;
    return user;
  }

  @override
  Future<void> logout() async {
    _verificationSendFailure = null;
    _setCurrentUser(null);
  }

  @override
  Future<void> sendEmailVerification() async {
    if (_currentUser == null) {
      throw StateError(
        'Please sign in with a registered account to verify your email.',
      );
    }
    final forced = throwNextVerificationError;
    throwNextVerificationError = null;
    if (forced != null) throw StateError(forced);
    _verificationSendFailure = null;
    verificationEmailsSent.add(_currentUser!.email);
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!AuthRepository.isValidEmail(cleanEmail)) {
      throw AccountFieldError(
        AccountField.email,
        'Please enter a valid email address.',
      );
    }
    final forced = throwNextResetError;
    throwNextResetError = null;
    if (forced != null) throw ArgumentError(forced);
    // Never reveals whether the email is registered (FR-09): unknown
    // emails are recorded exactly like known ones.
    passwordResetEmailsSent.add(cleanEmail);
  }

  @override
  Future<UserModel?> refreshCurrentUser() async {
    final user = _currentUser;
    if (user == null) return null;
    final stored = _users.where((u) => u.id == user.id);
    if (stored.isEmpty) return user;
    final updated = stored.first;
    if (identical(updated, user)) return user;
    // Emit so the gate, the verification screen and the NGO request guard see the
    // new flag without a re-login. This never signs the user out.
    _setCurrentUser(updated);
    return updated;
  }

  @override
  UserModel updateProfile({required String name, required String phone}) {
    final user = _currentUser;
    if (user == null) {
      throw StateError('No user is signed in.');
    }
    AuthRepository.validateProfileUpdate(name: name, phone: phone);
    final updated = user.copyWith(name: name.trim(), phone: phone.trim());
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index >= 0) {
      _users[index] = updated;
    }
    _setCurrentUser(updated);
    return updated;
  }

  @override
  UserModel updateUser(UserModel user) {
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index < 0) {
      throw StateError('User not found.');
    }
    AuthRepository.checkUpdateAllowed(existing: _users[index], updated: user);
    _users[index] = user;
    if (_currentUser?.id == user.id) {
      _setCurrentUser(user);
    }
    return user;
  }

  @override
  UserModel updateTrustedFields(UserModel user) {
    // The fake is the whole store: there is no Firestore document
    // and no Functions deployment to defer to, so the guarded
    // workflow change is stored exactly like updateUser used to
    // store it. The guard still applies — ID, email, role and the
    // verification flag cannot change even here (DEC-10).
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index < 0) {
      throw StateError('User not found.');
    }
    AuthRepository.checkTrustedUpdateAllowed(
      existing: _users[index],
      updated: user,
    );
    _users[index] = user;
    if (_currentUser?.id == user.id) {
      _setCurrentUser(user);
    }
    return user;
  }

  // The fake is the whole store: updateTrustedFields already
  // stored the change, so there is nothing further to persist.
  @override
  Future<void> persistAccountStatus(
    UserModel user, {
    required String reason,
  }) async {}

  @override
  Future<void> persistNgoVerification(
    UserModel user, {
    required String reason,
    required bool adminDecision,
  }) async {}

  @override
  UserModel? getUserById(String id) {
    final matches = _users.where((u) => u.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  @override
  UserModel updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
  }) {
    final user = _currentUser;
    if (user == null || user.role != 'NGO') {
      throw StateError('Please sign in with an NGO account.');
    }
    AuthRepository.validateNgoProfileUpdate(
      fullName: fullName,
      description: description,
      workingArea: workingArea,
      communitiesServed: communitiesServed,
    );
    final updated = user.copyWith(
      name: fullName.trim(),
      ngoDescription: description.trim(),
      workingArea: workingArea.trim(),
      communitiesServed: communitiesServed.trim(),
    );
    final index = _users.indexWhere((u) => u.id == user.id);
    if (index >= 0) {
      _users[index] = updated;
    }
    _setCurrentUser(updated);
    return updated;
  }

  /// Closes the [authStateChanges] stream. Tests do not need to call
  /// this; the fake is discarded with the test.
  void dispose() {
    _controller.close();
  }
}
