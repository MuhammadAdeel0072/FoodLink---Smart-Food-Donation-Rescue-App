import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/profile_repository.dart';

/// Phase 4 (DEC-10): the Firestore profile store, tested against a
/// fake Firestore — no live project, no emulator, no network.
/// Direct writes to the fake simulate the trusted logic (the
/// `completeRegistration` Function): the fake has no rules engine,
/// so a test that writes `role`/`accountStatus` into a document is
/// writing what only trusted logic may write, exactly like the
/// Function would.
void main() {
  late FakeFirebaseFirestore firestore;
  late FirestoreProfileRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = FirestoreProfileRepository(firestore: firestore);
  });

  UserModel donor({String id = 'donor-1'}) => UserModel(
    id: id,
    name: 'Dana Donor',
    email: 'dana@foodlink.demo',
    phone: '0300-1111111',
    role: 'Donor',
  );

  UserModel ngo({String id = 'ngo-1'}) => UserModel(
    id: id,
    name: 'Hope Org',
    email: 'hope@foodlink.demo',
    phone: '0300-2222222',
    role: 'NGO',
    contactPerson: 'Hina',
    officialEmail: 'hope@foodlink.demo',
    organizationAddress: '1 Hope St',
    serviceArea: 'Islamabad',
    ngoDescription: 'Feeding people',
    workingArea: 'Islamabad',
    communitiesServed: 'Families',
  );

  /// Simulates trusted provisioning (the Function's write): sets
  /// the trusted fields on the `users/{uid}` document.
  Future<void> provision(
    String uid, {
    String role = 'Donor',
    String accountStatus = 'active',
  }) async {
    await firestore.collection('users').doc(uid).set({
      'role': role,
      'accountStatus': accountStatus,
    }, SetOptions(merge: true));
  }

  group('FirestoreProfileRepository', () {
    test('createProfile writes client fields only — never trusted fields',
        () async {
      await repo.createProfile(donor());
      final data = (await firestore
              .collection('users')
              .doc('donor-1')
              .get())
          .data()!;
      expect(data['displayName'], 'Dana Donor');
      expect(data['phone'], '0300-1111111');
      expect(data['email'], 'dana@foodlink.demo');
      expect(data['donorType'], 'Household');
      expect(data.containsKey('role'), isFalse);
      expect(data.containsKey('accountStatus'), isFalse);
      expect(data.containsKey('emailVerified'), isFalse);
      // No NGO document for a donor.
      expect(
        (await firestore.collection('ngoProfiles').doc('donor-1').get())
            .exists,
        isFalse,
      );
    });

    test('createProfile for an NGO writes the NGO document without '
        'verificationStatus', () async {
      await repo.createProfile(ngo());
      final data = (await firestore
              .collection('ngoProfiles')
              .doc('ngo-1')
              .get())
          .data()!;
      expect(data['organizationName'], 'Hope Org');
      expect(data['contactPerson'], 'Hina');
      expect(data['description'], 'Feeding people');
      expect(data['workingArea'], 'Islamabad');
      expect(data.containsKey('verificationStatus'), isFalse);
    });

    test('createProfile merges with trusted fields already present',
        () async {
      await provision('donor-1', role: 'Donor');
      await repo.createProfile(donor());
      final data = (await firestore
              .collection('users')
              .doc('donor-1')
              .get())
          .data()!;
      expect(data['role'], 'Donor');
      expect(data['displayName'], 'Dana Donor');
    });

    test('fetchProfile returns null when the document is missing',
        () async {
      expect(
        await repo.fetchProfile('nobody', emailVerified: false),
        isNull,
      );
    });

    test('fetchProfile assembles the profile from the documents',
        () async {
      await repo.createProfile(ngo());
      await provision('ngo-1', role: 'NGO');
      await firestore.collection('ngoProfiles').doc('ngo-1').set({
        'verificationStatus': 'verified',
      }, SetOptions(merge: true));
      final user = await repo.fetchProfile('ngo-1', emailVerified: true);
      expect(user, isNotNull);
      expect(user!.id, 'ngo-1');
      expect(user.role, 'NGO');
      expect(user.status, AccountStatus.active);
      expect(user.verificationStatus, NgoVerificationStatus.verified);
      expect(user.emailVerified, isTrue);
      expect(user.name, 'Hope Org');
      expect(user.workingArea, 'Islamabad');
      expect(user.isSampleAccount, isFalse);
    });

    test('fetchProfile returns null for a malformed role', () async {
      await repo.createProfile(donor());
      await provision('donor-1', role: 'SuperUser');
      expect(
        await repo.fetchProfile('donor-1', emailVerified: false),
        isNull,
      );
    });

    test('fetchProfile returns null for a malformed status', () async {
      await repo.createProfile(donor());
      await firestore.collection('users').doc('donor-1').set({
        'role': 'Donor',
        'accountStatus': 'banned',
      }, SetOptions(merge: true));
      expect(
        await repo.fetchProfile('donor-1', emailVerified: false),
        isNull,
      );
    });

    test('fetchProfile returns null for a malformed NGO verification '
        'status', () async {
      await repo.createProfile(ngo());
      await firestore.collection('users').doc('ngo-1').set({
        'role': 'NGO',
        'accountStatus': 'active',
      }, SetOptions(merge: true));
      await firestore.collection('ngoProfiles').doc('ngo-1').set({
        'verificationStatus': 'approved-ish',
      }, SetOptions(merge: true));
      expect(
        await repo.fetchProfile('ngo-1', emailVerified: false),
        isNull,
      );
    });

    test('fetchProfile never takes emailVerified from the document',
        () async {
      await repo.createProfile(donor());
      await firestore.collection('users').doc('donor-1').set({
        'role': 'Donor',
        'accountStatus': 'active',
        'emailVerified': true,
      }, SetOptions(merge: true));
      // The Auth user is authoritative for the flag (Phase 3): the
      // document says verified, the parameter says not.
      final user = await repo.fetchProfile('donor-1', emailVerified: false);
      expect(user!.emailVerified, isFalse);
    });

    test('updateClientFields writes only client fields and never '
        'touches trusted fields', () async {
      await repo.createProfile(donor());
      await provision('donor-1', role: 'Donor', accountStatus: 'suspended');
      final changed = donor().copyWith(
        name: 'Dana Renamed',
        phone: '0300-9999999',
      );
      await repo.updateClientFields(changed);
      final data = (await firestore
              .collection('users')
              .doc('donor-1')
              .get())
          .data()!;
      expect(data['displayName'], 'Dana Renamed');
      expect(data['phone'], '0300-9999999');
      expect(data['role'], 'Donor');
      expect(data['accountStatus'], 'suspended');
    });
  });

  group('UserModel.fromFirestore', () {
    test('unknown role throws instead of defaulting to Donor', () {
      expect(
        () => UserModel.fromFirestore(
          {'role': 'SuperUser', 'accountStatus': 'active'},
          uid: 'u1',
          emailVerified: false,
        ),
        throwsFormatException,
      );
      expect(
        () => UserModel.fromFirestore(
          {'accountStatus': 'active'},
          uid: 'u1',
          emailVerified: false,
        ),
        throwsFormatException,
      );
      expect(
        () => UserModel.fromFirestore(
          {'role': 7, 'accountStatus': 'active'},
          uid: 'u1',
          emailVerified: false,
        ),
        throwsFormatException,
      );
    });

    test('unknown status throws', () {
      expect(
        () => UserModel.fromFirestore(
          {'role': 'Donor', 'accountStatus': 'banned'},
          uid: 'u1',
          emailVerified: false,
        ),
        throwsFormatException,
      );
    });

    test('client fields are lenient, trusted fields strict', () {
      final user = UserModel.fromFirestore(
        {'role': 'Admin', 'accountStatus': 'suspended'},
        uid: 'a1',
        emailVerified: true,
      );
      expect(user.role, 'Admin');
      expect(user.status, AccountStatus.suspended);
      expect(user.name, '');
      expect(user.emailVerified, isTrue);
      expect(user.isSampleAccount, isFalse);
      expect(user.verificationStatus, NgoVerificationStatus.notSubmitted);
    });
  });
}
