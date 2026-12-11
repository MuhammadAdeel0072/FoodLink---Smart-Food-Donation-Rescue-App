import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/state/donor_state.dart';

import 'sample_users.dart';

/// Test-only credentials for the seeded sample accounts (see
/// `test/support/sample_users.dart`). These are fictional demo
/// accounts; the passwords exist only in test code so tests can drive
/// the password-login path through the fake. Production code never
/// holds them, and [UserModel] carries no password.
const Map<String, String> sampleTestCredentials = <String, String>{
  'adeel@foodlink.demo': 'demo1234',
  'community@foodlink.demo': 'demo1234',
  'hope@foodlink.demo': 'demo1234',
  'cityfood@foodlink.demo': 'demo1234',
  'iqtedarngo@gmail.com': 'Pass1234',
  'admin@gmail.com': 'Admin@12345',
};

/// The test fake, seeded with the sample accounts and their test
/// credentials. Use this wherever a test signs in or registers with a
/// password.
InMemoryLocalAuthRepository testAuthRepository() => InMemoryLocalAuthRepository(
  seedUsers: sampleUsers,
  credentials: sampleTestCredentials,
);

/// Test-only sample sign-ins (Phase 5, DEC-18): the production demo
/// preview is gone, so tests reach a sample session only through the
/// fake. No credential or suspension check — exactly what workflow
/// guard tests need.
UserModel loginAsSampleDonor(DonorState s) =>
    (s.auth as InMemoryLocalAuthRepository).loginAsSampleDonor();
UserModel loginAsSampleNgo(DonorState s) =>
    (s.auth as InMemoryLocalAuthRepository).loginAsSampleNgo();
UserModel loginAsSampleAdmin(DonorState s) =>
    (s.auth as InMemoryLocalAuthRepository).loginAsSampleAdmin();

/// Simulates the email-verification round trip for a test account
/// (Phase 3, FR-03): the "user" clicks the link in the verification
/// email (the fake's stored record flips), then the app reloads the
/// session ([AuthRepository.refreshCurrentUser]). Use it in flows that
/// must reach a step gated on a verified email — NGO pickup requests
/// — so the new requirement is an explicit step in the test, not
/// hidden inside a registration helper.
Future<void> verifyTestEmail(DonorState s, String email) async {
  final auth = s.auth;
  if (auth is InMemoryLocalAuthRepository) {
    auth.setEmailVerified(email: email, verified: true);
  }
  await s.auth.refreshCurrentUser();
}

/// A fresh [DonorState] wired to the test fake (same as [testAuthRepository]).
/// Tests that sign in or register with a password must use this instead
/// of the bare `DonorState()` constructor — the app default is the
/// Firebase repository, which has no network in tests. Tests that only
/// use the demo preview (`loginAsSample*`) or the workflow methods may
/// keep using `DonorState()` directly.
DonorState testState({bool seed = true}) =>
    DonorState(auth: testAuthRepository(), seed: seed);
