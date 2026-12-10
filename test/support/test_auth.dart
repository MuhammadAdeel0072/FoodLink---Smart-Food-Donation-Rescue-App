import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/state/donor_state.dart';

/// Test-only credentials for the seeded sample accounts (see
/// `lib/repositories/sample_users.dart`). These are fictional demo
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
InMemoryLocalAuthRepository testAuthRepository() =>
    InMemoryLocalAuthRepository(credentials: sampleTestCredentials);

/// A fresh [DonorState] wired to the test fake (same as [testAuthRepository]).
/// Tests that sign in or register with a password must use this instead
/// of the bare `DonorState()` constructor — the app default is the
/// Firebase repository, which has no network in tests. Tests that only
/// use the demo preview (`loginAsSample*`) or the workflow methods may
/// keep using `DonorState()` directly.
DonorState testState({bool seed = true}) =>
    DonorState(auth: testAuthRepository(), seed: seed);
