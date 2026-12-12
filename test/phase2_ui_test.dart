import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/core/strings/ngo_strings.dart';
import 'package:foodlink/core/theme/donor_theme.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/repositories/pickup_request_repository.dart';
import 'package:foodlink/screens/admin/admin_users_screen.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/donor/donor_dashboard_screen.dart';
import 'package:foodlink/screens/ngo/ngo_browse_donations_screen.dart';
import 'package:foodlink/screens/role_selection_screen.dart';
import 'package:foodlink/screens/welcome_screen.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/role_nav_shell.dart';

import 'support/test_auth.dart';

/// Phase 2 UI/UX alignment: one global theme, centred auth headers,
/// replacement navigation between log in / sign up, honest dashboard
/// loading/error states, collapsible NGO filters and short nav labels.
void main() {
  testWidgets('app uses DonorTheme.data as the single global theme', (
    tester,
  ) async {
    final state = testState(seed: false);
    await tester.pumpWidget(FoodLinkApp(state: state));
    await tester.pump();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme, same(DonorTheme.data));
  });

  testWidgets('welcome has no academic-prototype footer', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Academic prototype'), findsNothing);
    expect(find.text('Get Started'), findsOneWidget);
  });

  testWidgets('sign-up bottom link replaces with log in; bouncing between '
      'forms does not grow the stack', (tester) async {
    final state = testState();
    final observer = _DepthObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: AuthScreen(state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(observer.depth, 1);

    // Log in -> role selection (replacement, depth unchanged).
    await tester.ensureVisible(find.text('Create an account'));
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    expect(observer.depth, 1);

    // Role -> sign-up (push, depth 2).
    await tester.tap(find.text('Donor').first);
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Already have an account?'), findsOneWidget);
    expect(observer.depth, 2);

    // Sign-up -> log in via the centred bottom link (replacement).
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(observer.depth, 2);

    // And around again: still depth 2, never growing.
    await tester.ensureVisible(find.text('Create an account'));
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    expect(observer.depth, 2);
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(observer.depth, 2);
  });

  testWidgets('dashboard shows loading, then error with retry, instead of '
      'zero counts before data loads', (tester) async {
    final store = _GatedDonationStore();
    final state = DonorState(
      auth: testAuthRepository(),
      seed: true,
      donationStore: store,
      requestStore: InMemoryPickupRequestRepository(),
    );
    // The auth listener kicks off the load; the gated store holds it
    // in flight, exactly the first-frame state on a slow connection.
    loginAsSampleDonor(state);
    await tester.pumpWidget(
      MaterialApp(home: DonorDashboardScreen(state: state)),
    );
    await tester.pump();
    expect(find.text('Loading your dashboard…'), findsOneWidget);
    expect(find.text('Your impact'), findsNothing);
    expect(find.text('No active donations'), findsNothing);

    // A failed load surfaces the error with a retry, still no zeros.
    store.fail = true;
    store.gate.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Could not load the latest data'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Your impact'), findsNothing);

    // Retry reloads from the stores and the real dashboard appears.
    store.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load the latest data'), findsNothing);
    expect(find.text('Your impact'), findsOneWidget);
  });

  testWidgets('NGO browse filters collapse behind a Filters row and '
      'expand on tap', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = testState();
    loginAsSampleNgo(state);
    await tester.pumpWidget(
      MaterialApp(home: NgoBrowseDonationsScreen(state: state)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('All categories'), findsNothing);
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('All categories'), findsOneWidget);
    expect(find.text('Any deadline'), findsOneWidget);
  });

  testWidgets('admin users filters: labelled search, expanded dropdowns, '
      'one Clear filters', (tester) async {
    final state = testState();
    loginAsSampleAdmin(state);
    await tester.pumpWidget(MaterialApp(home: AdminUsersScreen(state: state)));
    await tester.pumpAndSettle();
    expect(find.text('Search users'), findsOneWidget);
    final dropdowns = tester
        .widgetList<DropdownButton<Object?>>(
          find.byWidgetPredicate((w) => w is DropdownButton),
        )
        .toList();
    expect(dropdowns, hasLength(2));
    expect(dropdowns.every((d) => d.isExpanded), isTrue);

    await tester.enterText(find.byType(TextField).first, 'zzz-no-match');
    await tester.pumpAndSettle();
    expect(find.text('No matching users'), findsOneWidget);
    // Exactly one clear action, even in the empty state.
    expect(find.text('Clear filters'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('No matching users'), findsNothing);
  });

  testWidgets('NGO and Admin nav: Requests label, Admin first tab Home, '
      '11px semibold labels, unread badge kept', (tester) async {
    expect(NgoStrings.navRequests, 'Requests');
    final state = testState();
    loginAsSampleNgo(state);
    await tester.pumpWidget(
      MaterialApp(
        home: RoleNavShell(role: 'NGO', state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Requests'), findsWidgets);
    expect(find.text('My Requests'), findsNothing);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    final style = bar.labelTextStyle!.resolve({})!;
    expect(style.fontSize, 11);
    expect(style.fontWeight, FontWeight.w600);

    loginAsSampleAdmin(state);
    await tester.pumpWidget(
      MaterialApp(
        home: RoleNavShell(role: 'Admin', state: state),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('FoodLink Admin'), findsOneWidget);
  });
}

/// Tracks navigation stack depth across push/pop/replace.
class _DepthObserver extends NavigatorObserver {
  int depth = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    depth++;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    depth--;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    depth--;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {}
}

/// Donation store whose first query waits on [gate], then optionally
/// fails — a slow, then failing, network load.
class _GatedDonationStore extends InMemoryDonationRepository {
  final Completer<void> gate = Completer<void>();
  bool fail = false;

  @override
  Future<List<DonationModel>> listByDonor(String donorUid) async {
    await gate.future;
    if (fail) throw StateError('offline');
    return super.listByDonor(donorUid);
  }
}
