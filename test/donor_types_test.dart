import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donor_type_config.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/repositories/donor_type_config_repository.dart';
import 'package:foodlink/screens/admin/admin_donor_types_screen.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/donor/edit_profile_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Phase 3: dynamic donor business types (`appConfig/donorTypes`).
/// Config parsing/fallback, repository writes (fake Firestore +
/// in-memory), registration dynamic list + "Other" free text,
/// edit-profile custom-value preservation, and the Admin manager.
/// Rules enforcement is covered by the static + emulator suites.
void main() {
  DonorState stateWith(DonorTypeConfigRepository repo) => DonorState(
    auth: testAuthRepository(),
    seed: true,
    donorTypeConfigRepository: repo,
  );

  DonorTypeConfig seeded(List<DonorTypeCategory> categories) =>
      DonorTypeConfig(categories: categories, exists: true);

  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  group('DonorTypeConfig parsing and validation', () {
    test('defaults are the pre-Phase-3 list, unseeded', () {
      final config = DonorTypeConfig.defaults();
      expect(config.exists, isFalse);
      expect(config.isFallback, isFalse);
      expect(config.activeNames, DonorTypeConfig.defaultNames);
    });

    test('fromMap sorts, skips malformed, dedupes, hides inactive', () {
      final config = DonorTypeConfig.fromMap(<String, dynamic>{
        'categories': <dynamic>[
          {'name': 'Cafe', 'active': true, 'sortOrder': 2},
          {'name': 'Bakery', 'active': false, 'sortOrder': 0},
          {'name': 'cafe', 'active': true, 'sortOrder': 1},
          {'name': '', 'active': true, 'sortOrder': 3},
          {'name': 'Broken', 'active': 'yes', 'sortOrder': 4},
          'not-a-map',
          {'name': 'Hotel', 'active': true, 'sortOrder': 1},
        ],
        'updatedBy': 'admin-1',
      })!;
      expect(config.exists, isTrue);
      expect(config.categories.map((c) => c.name), <String>[
        'Bakery',
        'Hotel',
        'Cafe',
      ]);
      expect(config.activeNames, <String>['Hotel', 'Cafe']);
    });

    test('fromMap rejects a malformed top level', () {
      expect(DonorTypeConfig.fromMap(<String, dynamic>{}), isNull);
      expect(
        DonorTypeConfig.fromMap(<String, dynamic>{'categories': 'nope'}),
        isNull,
      );
    });

    test('validateForSave trims, renumbers, refuses bad lists', () {
      final saved = DonorTypeConfig.validateForSave(const <DonorTypeCategory>[
        DonorTypeCategory(name: ' Cafe ', sortOrder: 9),
        DonorTypeCategory(name: 'Hotel', active: false, sortOrder: 9),
      ]);
      expect(saved.map((c) => c.name), <String>['Cafe', 'Hotel']);
      expect(saved.map((c) => c.sortOrder), <int>[0, 1]);

      expect(
        () => DonorTypeConfig.validateForSave(const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Cafe'),
          DonorTypeCategory(name: 'CAFE'),
        ]),
        throwsArgumentError,
      );
      expect(
        () => DonorTypeConfig.validateForSave(const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Other'),
        ]),
        throwsArgumentError,
      );
      expect(
        () => DonorTypeConfig.validateForSave(const <DonorTypeCategory>[
          DonorTypeCategory(name: '  '),
        ]),
        throwsArgumentError,
      );
      expect(
        () => DonorTypeConfig.validateForSave(
          List<DonorTypeCategory>.generate(
            DonorTypeConfig.maxCategories + 1,
            (i) => DonorTypeCategory(name: 'Type $i'),
          ),
        ),
        throwsArgumentError,
      );
      expect(
        DonorTypeConfig.validateName('x' * 51, forCategory: false),
        isNotNull,
      );
      expect(
        DonorTypeConfig.validateName(' Catering ', forCategory: false),
        isNull,
      );
    });
  });

  group('FirestoreDonorTypeConfigRepository (fake Firestore)', () {
    late FakeFirebaseFirestore firestore;
    late FirestoreDonorTypeConfigRepository repo;

    setUp(() {
      firestore = FakeFirebaseFirestore();
      repo = FirestoreDonorTypeConfigRepository(firestore: firestore);
    });

    test('absent document loads as seedable defaults', () async {
      final config = await repo.load();
      expect(config.exists, isFalse);
      expect(config.activeNames, DonorTypeConfig.defaultNames);
    });

    test('save writes the config doc plus an audit entry', () async {
      final saved = await repo.save(
        const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Cafe', sortOrder: 5),
          DonorTypeCategory(name: 'Bakery', active: false),
        ],
        actorUid: 'admin-1',
        action: 'donorTypeCategoryAdded',
        details: 'Added donor type "Cafe".',
      );
      expect(saved.exists, isTrue);
      expect(saved.activeNames, <String>['Cafe']);

      final doc = await firestore
          .collection('appConfig')
          .doc('donorTypes')
          .get();
      final data = doc.data()!;
      expect(
        data.keys,
        containsAll(<String>['categories', 'updatedAt', 'updatedBy']),
      );
      expect(data['updatedBy'], 'admin-1');
      expect(data['categories'], <Map<String, dynamic>>[
        {'name': 'Cafe', 'active': true, 'sortOrder': 0},
        {'name': 'Bakery', 'active': false, 'sortOrder': 1},
      ]);

      final audit = await firestore.collection('auditLogs').get();
      expect(audit.docs, hasLength(1));
      expect(audit.docs.single.data()['actorUid'], 'admin-1');
      expect(audit.docs.single.data()['action'], 'donorTypeCategoryAdded');
      expect(audit.docs.single.data()['targetId'], 'donorTypes');

      final reloaded = await repo.load();
      expect(reloaded.exists, isTrue);
      expect(reloaded.activeNames, <String>['Cafe']);
    });

    test('isNameInUse checks users.donorType', () async {
      await firestore.collection('users').doc('donor-9').set({
        'donorType': 'Bakery',
        'role': 'Donor',
      });
      expect(await repo.isNameInUse('Bakery'), isTrue);
      expect(await repo.isNameInUse('Cafe'), isFalse);
    });
  });

  group('state cache and fallback', () {
    test('load caches the config; failure falls back to defaults', () async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Cafe'),
        ]),
      );
      final s = stateWith(repo);
      expect(s.donorTypeConfig.activeNames, DonorTypeConfig.defaultNames);
      await s.loadDonorTypeConfig();
      expect(s.donorTypeConfig.activeNames, <String>['Cafe']);

      final failing = InMemoryDonorTypeConfigRepository(
        loadError: StateError('offline'),
      );
      final s2 = stateWith(failing);
      final config = await s2.loadDonorTypeConfig();
      expect(config.isFallback, isTrue);
      expect(config.activeNames, DonorTypeConfig.defaultNames);
      // Retry after recovery picks up the real document.
      failing.loadError = null;
      final retried = await s2.loadDonorTypeConfig();
      expect(retried.isFallback, isFalse);
    });

    test('saveDonorTypeConfig requires an Admin session', () async {
      final s = stateWith(InMemoryDonorTypeConfigRepository());
      loginAsSampleDonor(s);
      expect(
        () => s.saveDonorTypeConfig(
          DonorTypeConfig.defaultCategories,
          action: 'donorTypesSeeded',
          details: 'seed',
        ),
        throwsStateError,
      );
    });
  });

  group('donorType validation (workflow + registration)', () {
    test('updateDonorProfile accepts custom, trims, rejects bad', () {
      final s = stateWith(InMemoryDonorTypeConfigRepository());
      loginAsSampleDonor(s);
      final updated = s.updateDonorProfile(
        name: 'Adeel Khan',
        phone: '0300-1234567',
        donorType: '  Catering Service ',
      );
      expect(updated.donorType, 'Catering Service');
      expect(
        () => s.updateDonorProfile(
          name: 'Adeel Khan',
          phone: '0300-1234567',
          donorType: '   ',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.updateDonorProfile(
          name: 'Adeel Khan',
          phone: '0300-1234567',
          donorType: 'x' * 51,
        ),
        throwsArgumentError,
      );
    });

    test('register stores custom type; NGO stores empty', () async {
      final s = stateWith(InMemoryDonorTypeConfigRepository());
      final donor = await s.auth.register(
        name: 'Cat Erer',
        email: 'caterer@example.com',
        phone: '',
        password: 'secret12',
        donorType: ' Catering Service ',
      );
      expect(donor.donorType, 'Catering Service');
      await s.auth.logout();
      final ngo = await s.auth.register(
        name: 'Hope Org',
        email: 'hope-org@example.com',
        phone: '0300-1234567',
        password: 'secret12',
        role: UserRole.ngo,
        donorType: 'Catering Service',
      );
      expect(ngo.donorType, '');
      await s.auth.logout();
      expect(
        () => s.auth.register(
          name: 'Bad Type',
          email: 'bad@example.com',
          phone: '',
          password: 'secret12',
          donorType: 'x' * 51,
        ),
        throwsArgumentError,
      );
    });
  });

  group('registration UI', () {
    Future<void> fillSignup(WidgetTester tester) async {
      await tester.enterText(
        find.byKey(const ValueKey('signup-name-field')),
        'New Donor',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-email-field')),
        'new-donor@example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password-field')),
        'secret12',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup-confirm-field')),
        'secret12',
      );
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
    }

    testWidgets('chips come from the active config, sorted', (tester) async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Hotel', sortOrder: 1),
          DonorTypeCategory(name: 'Cafe', sortOrder: 0),
          DonorTypeCategory(name: 'Bakery', active: false, sortOrder: 2),
        ]),
      );
      final s = stateWith(repo);
      await pumpScreen(
        tester,
        AuthScreen(role: 'Donor', isSignup: true, state: s),
      );
      expect(find.text('Cafe'), findsOneWidget);
      expect(find.text('Hotel'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);
      expect(find.text('Household'), findsNothing);
      expect(find.text('Other'), findsOneWidget);
      // First active category is selected by default.
      final cafe = tester.widget<ChoiceChip>(
        find.ancestor(of: find.text('Cafe'), matching: find.byType(ChoiceChip)),
      );
      expect(cafe.selected, isTrue);
    });

    testWidgets('Other free text is stored as entered', (tester) async {
      final s = stateWith(InMemoryDonorTypeConfigRepository());
      await pumpScreen(
        tester,
        AuthScreen(role: 'Donor', isSignup: true, state: s),
      );
      await tester.ensureVisible(find.text('Other'));
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('donor-type-other-field')),
        'Catering Service',
      );
      await fillSignup(tester);
      await tester.ensureVisible(find.text('Create Account'));
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(s.currentDonor?.donorType, 'Catering Service');
    });

    testWidgets('Other with empty text is refused beside the field', (
      tester,
    ) async {
      final s = stateWith(InMemoryDonorTypeConfigRepository());
      await pumpScreen(
        tester,
        AuthScreen(role: 'Donor', isSignup: true, state: s),
      );
      await tester.ensureVisible(find.text('Other'));
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();
      await fillSignup(tester);
      await tester.ensureVisible(find.text('Create Account'));
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a donor type.'), findsOneWidget);
      expect(s.currentDonor, isNull);
    });
  });

  group('edit profile UI', () {
    testWidgets('custom value is preserved as Other, never coerced', (
      tester,
    ) async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Cafe'),
          DonorTypeCategory(name: 'Bakery', active: false, sortOrder: 1),
        ]),
      );
      final s = stateWith(repo);
      final donor = loginAsSampleDonor(s);
      s.auth.updateUser(donor.copyWith(donorType: 'Catering Service'));
      await pumpScreen(tester, EditProfileScreen(state: s));

      expect(find.text('Cafe'), findsOneWidget);
      expect(find.text('Bakery'), findsNothing);
      expect(find.text('Household'), findsNothing);
      final other = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Other'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(other.selected, isTrue);
      expect(find.text('Catering Service'), findsOneWidget);

      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(s.currentDonor?.donorType, 'Catering Service');
    });

    testWidgets('inactive category value is preserved too', (tester) async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(const <DonorTypeCategory>[
          DonorTypeCategory(name: 'Cafe'),
          DonorTypeCategory(name: 'Bakery', active: false, sortOrder: 1),
        ]),
      );
      final s = stateWith(repo);
      final donor = loginAsSampleDonor(s);
      s.auth.updateUser(donor.copyWith(donorType: 'Bakery'));
      await pumpScreen(tester, EditProfileScreen(state: s));
      expect(find.text('Bakery'), findsOneWidget); // in the Other field
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(s.currentDonor?.donorType, 'Bakery');
    });
  });

  group('Admin donor types manager', () {
    testWidgets('non-admin sees the locked screen', (tester) async {
      final s = stateWith(InMemoryDonorTypeConfigRepository());
      loginAsSampleDonor(s);
      await pumpScreen(tester, AdminDonorTypesScreen(state: s));
      expect(
        find.text('Only an administrator can manage donor types.'),
        findsOneWidget,
      );
    });

    testWidgets('absent config offers seeding the defaults', (tester) async {
      final repo = InMemoryDonorTypeConfigRepository();
      final s = stateWith(repo);
      loginAsSampleAdmin(s);
      await pumpScreen(tester, AdminDonorTypesScreen(state: s));
      expect(find.text('Create default categories'), findsOneWidget);
      await tester.tap(find.text('Create default categories'));
      await tester.pumpAndSettle();
      expect(repo.auditEntries.single.action, 'donorTypesSeeded');
      expect(repo.auditEntries.single.actorUid, 'admin-1');
      expect(s.donorTypeConfig.exists, isTrue);
      expect(find.text('Add category'), findsOneWidget);
      expect(find.text('Household'), findsOneWidget);
    });

    testWidgets('add, deactivate and reorder save with audit entries', (
      tester,
    ) async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(DonorTypeConfig.defaultCategories),
      );
      final s = stateWith(repo);
      loginAsSampleAdmin(s);
      await pumpScreen(tester, AdminDonorTypesScreen(state: s));

      // Add "Cafe".
      await tester.ensureVisible(find.text('Add category'));
      await tester.tap(find.text('Add category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('donor-type-name-field')),
        'Cafe',
      );
      await tester.tap(find.text('Add category').last);
      await tester.pumpAndSettle();
      expect(find.text('Cafe'), findsOneWidget);
      expect(repo.auditEntries.last.action, 'donorTypeCategoryAdded');

      // Deactivate Household (first switch).
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(repo.auditEntries.last.action, 'donorTypeCategoryDeactivated');
      expect(s.donorTypeConfig.activeNames, isNot(contains('Household')));
      expect(
        s.donorTypeConfig.categories.map((c) => c.name),
        contains('Household'),
      );

      // Move Restaurant (now second row) up to first.
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded).at(1));
      await tester.pumpAndSettle();
      expect(repo.auditEntries.last.action, 'donorTypeCategoriesReordered');
      expect(s.donorTypeConfig.categories.first.name, 'Restaurant');
    });

    testWidgets('remove is blocked while accounts reference the name', (
      tester,
    ) async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(DonorTypeConfig.defaultCategories),
        inUseNames: const <String>{'Bakery'},
      );
      final s = stateWith(repo);
      loginAsSampleAdmin(s);
      await pumpScreen(tester, AdminDonorTypesScreen(state: s));

      // Bakery is the third row.
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).at(2));
      await tester.pumpAndSettle();
      expect(find.textContaining('Deactivate it instead'), findsOneWidget);
      expect(find.text('Bakery'), findsOneWidget);
      expect(repo.saves, isEmpty);

      // Supermarket is unreferenced: removal goes through.
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).at(3));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').last);
      await tester.pumpAndSettle();
      expect(find.text('Supermarket'), findsNothing);
      expect(repo.auditEntries.last.action, 'donorTypeCategoryRemoved');
    });

    testWidgets('rename saves the new name', (tester) async {
      final repo = InMemoryDonorTypeConfigRepository(
        initial: seeded(DonorTypeConfig.defaultCategories),
      );
      final s = stateWith(repo);
      loginAsSampleAdmin(s);
      await pumpScreen(tester, AdminDonorTypesScreen(state: s));
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('donor-type-name-field')),
        'Home',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(repo.auditEntries.last.action, 'donorTypeCategoryRenamed');
    });
  });
}
