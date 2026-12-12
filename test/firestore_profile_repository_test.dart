import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/profile_repository.dart';

/// Spark free-plan redesign: the Firestore profile store, tested
/// against a fake Firestore — no live project, no emulator, no
/// network. The client writes its own Donor/NGO registration
/// document (rules enforce the exact shape); direct writes to the
/// fake simulate owner provisioning (Admin documents) and legacy
/// pre-redesign shells. The fake has no rules engine, so rule
/// enforcement itself is covered by the rules tests.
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

  /// Simulates an owner write (Admin provisioning / a status set
  /// outside the app): merges role/status into the document.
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
    test('createProfile writes the full registration document with '
        'exactly the contract keys', () async {
      await repo.createProfile(donor());
      final data = (await firestore.collection('users').doc('donor-1').get())
          .data()!;
      expect(data['displayName'], 'Dana Donor');
      expect(data['phone'], '0300-1111111');
      expect(data['email'], 'dana@foodlink.demo');
      expect(data['donorType'], 'Household');
      expect(data['role'], 'Donor');
      expect(data['accountStatus'], 'active');
      expect(data.containsKey('emailVerified'), isFalse);
      expect(data.keys.toSet(), {
        'displayName',
        'phone',
        'email',
        'donorType',
        'role',
        'accountStatus',
        'createdAt',
        'updatedAt',
      });
      // No NGO document for a donor.
      expect(
        (await firestore.collection('ngoProfiles').doc('donor-1').get()).exists,
        isFalse,
      );
    });

    test('createProfile for an NGO writes the NGO document with '
        'verificationStatus notSubmitted and empty donorType', () async {
      await repo.createProfile(ngo());
      final data =
          (await firestore.collection('ngoProfiles').doc('ngo-1').get())
              .data()!;
      expect(data['organizationName'], 'Hope Org');
      expect(data['contactPerson'], 'Hina');
      expect(data['description'], 'Feeding people');
      expect(data['workingArea'], 'Islamabad');
      expect(data['verificationStatus'], 'notSubmitted');
      final userData = (await firestore.collection('users').doc('ngo-1').get())
          .data()!;
      expect(userData['role'], 'NGO');
      expect(userData['accountStatus'], 'active');
      expect(userData['donorType'], '');
    });

    test('createProfile refuses to create an Admin document', () async {
      const admin = UserModel(
        id: 'admin-1',
        name: 'Ada Admin',
        email: 'ada@foodlink.demo',
        phone: '',
        role: 'Admin',
        donorType: '',
      );
      await expectLater(repo.createProfile(admin), throwsStateError);
      expect(
        (await firestore.collection('users').doc('admin-1').get()).exists,
        isFalse,
      );
    });

    test('createProfile completes a legacy role-less shell', () async {
      // Pre-redesign shell: client fields, no role/accountStatus.
      await firestore.collection('users').doc('donor-1').set({
        'displayName': 'Dana Donor',
        'phone': '0300-1111111',
        'email': 'dana@foodlink.demo',
        'donorType': 'Restaurant',
      });
      await repo.createProfile(donor().copyWith(donorType: 'Restaurant'));
      final data = (await firestore.collection('users').doc('donor-1').get())
          .data()!;
      expect(data['role'], 'Donor');
      expect(data['accountStatus'], 'active');
      expect(data['donorType'], 'Restaurant');
      expect(data['email'], 'dana@foodlink.demo');
    });

    test('legacy NGO shell completion preserves organisation fields', () async {
      await firestore.collection('users').doc('ngo-1').set({
        'displayName': 'Hope Org',
        'phone': '0300-2222222',
        'email': 'hope@foodlink.demo',
        'donorType': '',
      });
      await firestore.collection('ngoProfiles').doc('ngo-1').set({
        'organizationName': 'Hope Org',
        'contactPerson': 'Hina',
        'officialEmail': 'hope@foodlink.demo',
        'phone': '0300-2222222',
        'address': '1 Hope St',
        'serviceArea': 'Islamabad',
        'description': 'Feeding people',
        'workingArea': 'Islamabad',
        'communitiesServed': 'Families',
      });
      // Completion carries only shell fields (empty org fields).
      const shellUser = UserModel(
        id: 'ngo-1',
        name: 'Hope Org',
        email: 'hope@foodlink.demo',
        phone: '0300-2222222',
        role: 'NGO',
        donorType: '',
      );
      await repo.createProfile(shellUser);
      final data =
          (await firestore.collection('ngoProfiles').doc('ngo-1').get())
              .data()!;
      expect(data['contactPerson'], 'Hina');
      expect(data['description'], 'Feeding people');
      expect(data['address'], '1 Hope St');
      final userData = (await firestore.collection('users').doc('ngo-1').get())
          .data()!;
      expect(userData['role'], 'NGO');
      expect(userData['accountStatus'], 'active');
    });

    test('createProfile never completes a shell as Admin', () async {
      await firestore.collection('users').doc('admin-1').set({
        'displayName': 'Ada Admin',
        'phone': '',
        'email': 'ada@foodlink.demo',
        'donorType': '',
      });
      const admin = UserModel(
        id: 'admin-1',
        name: 'Ada Admin',
        email: 'ada@foodlink.demo',
        phone: '',
        role: 'Admin',
        donorType: '',
      );
      await expectLater(repo.createProfile(admin), throwsStateError);
      final data = (await firestore.collection('users').doc('admin-1').get())
          .data()!;
      expect(data.containsKey('role'), isFalse);
    });

    test('createProfile on a document with a role updates client '
        'fields only', () async {
      await provision('donor-1', role: 'Donor');
      await repo.createProfile(donor());
      final data = (await firestore.collection('users').doc('donor-1').get())
          .data()!;
      expect(data['role'], 'Donor');
      expect(data['displayName'], 'Dana Donor');
    });

    test('fetchProfile returns null when the document is missing', () async {
      expect(await repo.fetchProfile('nobody', emailVerified: false), isNull);
    });

    test('fetchProfile assembles the profile from the documents', () async {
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
      expect(await repo.fetchProfile('donor-1', emailVerified: false), isNull);
    });

    test('fetchProfile returns null for a malformed status', () async {
      await repo.createProfile(donor());
      await firestore.collection('users').doc('donor-1').set({
        'role': 'Donor',
        'accountStatus': 'banned',
      }, SetOptions(merge: true));
      expect(await repo.fetchProfile('donor-1', emailVerified: false), isNull);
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
      expect(await repo.fetchProfile('ngo-1', emailVerified: false), isNull);
    });

    test('fetchProfile never takes emailVerified from the document', () async {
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
        'touches role, status or verification', () async {
      await repo.createProfile(donor());
      await provision('donor-1', role: 'Donor', accountStatus: 'suspended');
      final changed = donor().copyWith(
        name: 'Dana Renamed',
        phone: '0300-9999999',
      );
      await repo.updateClientFields(changed);
      final data = (await firestore.collection('users').doc('donor-1').get())
          .data()!;
      expect(data['displayName'], 'Dana Renamed');
      expect(data['phone'], '0300-9999999');
      expect(data['role'], 'Donor');
      expect(data['accountStatus'], 'suspended');
    });
    test('adminSetAccountStatus writes status and audit entry in '
        'one batch', () async {
      await repo.createProfile(donor());
      await repo.adminSetAccountStatus(
        'donor-1',
        AccountStatus.suspended,
        actorUid: 'admin-1',
        reason: 'Repeated no-shows',
      );
      final data = (await firestore.collection('users').doc('donor-1').get())
          .data()!;
      expect(data['accountStatus'], 'suspended');
      final audit = await firestore.collection('auditLogs').get();
      expect(audit.docs, hasLength(1));
      final entry = audit.docs.single.data();
      expect(entry.keys.toSet(), {
        'actorUid',
        'action',
        'targetUid',
        'reason',
        'createdAt',
      });
      expect(entry['actorUid'], 'admin-1');
      expect(entry['action'], 'accountSuspended');
      expect(entry['targetUid'], 'donor-1');
      expect(entry['reason'], 'Repeated no-shows');
    });

    test('adminSetAccountStatus refuses self-action', () async {
      await repo.createProfile(donor());
      await expectLater(
        repo.adminSetAccountStatus(
          'donor-1',
          AccountStatus.suspended,
          actorUid: 'donor-1',
          reason: 'self',
        ),
        throwsStateError,
      );
      expect((await firestore.collection('auditLogs').get()).docs, isEmpty);
    });

    test('adminSetNgoVerification writes verification and audit', () async {
      await repo.createProfile(ngo());
      await repo.submitNgoVerification('ngo-1');
      var data = (await firestore.collection('ngoProfiles').doc('ngo-1').get())
          .data()!;
      expect(data['verificationStatus'], 'pending');
      await repo.adminSetNgoVerification(
        'ngo-1',
        NgoVerificationStatus.verified,
        actorUid: 'admin-1',
        reason: 'Documents checked',
      );
      data = (await firestore.collection('ngoProfiles').doc('ngo-1').get())
          .data()!;
      expect(data['verificationStatus'], 'verified');
      final audit = await firestore.collection('auditLogs').get();
      expect(audit.docs, hasLength(1));
      expect(audit.docs.single.data()['action'], 'ngoVerificationApproved');
      expect(audit.docs.single.data()['targetUid'], 'ngo-1');
    });

    test('submitNgoVerification throws without an NGO profile', () async {
      await expectLater(
        repo.submitNgoVerification('ngo-missing'),
        throwsStateError,
      );
    });

    test('fetchAllProfiles lists parseable accounts and skips '
        'shells', () async {
      await repo.createProfile(donor());
      await repo.createProfile(ngo());
      // Owner-provisioned Admin document.
      await firestore.collection('users').doc('admin-1').set({
        'displayName': 'Ada Admin',
        'phone': '',
        'email': 'ada@foodlink.demo',
        'donorType': '',
        'role': 'Admin',
        'accountStatus': 'active',
      });
      // Legacy role-less shell: not an account yet.
      await firestore.collection('users').doc('shell-1').set({
        'displayName': 'Shell',
        'phone': '',
        'email': 'shell@foodlink.demo',
        'donorType': '',
      });
      final all = await repo.fetchAllProfiles();
      expect(all.map((u) => u.id).toSet(), {'donor-1', 'ngo-1', 'admin-1'});
      expect(
        all.singleWhere((u) => u.id == 'ngo-1').verificationStatus,
        NgoVerificationStatus.notSubmitted,
      );
      // Other accounts' email verification is Auth-only: unknown.
      expect(all.every((u) => !u.emailVerified), isTrue);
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
