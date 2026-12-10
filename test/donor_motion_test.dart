import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/core/strings/donor_strings.dart';
import 'package:foodlink/core/theme/donor_theme.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/donor/donor_components.dart';
import 'package:foodlink/widgets/role_nav_shell.dart';

/// M0: Warm Rescue motion tokens, reduced-motion behaviour (NFR-01,
/// NFR-11) and verbatim migration of Donor strings (NFR-12).
void main() {
  /// Pumps [child] in a themed app, optionally with the platform's
  /// "remove animations" accessibility setting turned on.
  Future<void> pumpDonor(
    WidgetTester tester,
    Widget child, {
    bool reduceMotion = false,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduceMotion),
          child: app!,
        ),
        home: DonorTheme(child: Scaffold(body: child)),
      ),
    );
  }

  group('DonorMotion tokens', () {
    test('keep the exact values the Donor UI already used', () {
      // Guards "no visible change": each token replaced a literal.
      expect(DonorMotion.press, const Duration(milliseconds: 120));
      expect(DonorMotion.quick, const Duration(milliseconds: 160));
      expect(DonorMotion.fast, const Duration(milliseconds: 200));
      expect(DonorMotion.standard, const Duration(milliseconds: 260));
      expect(DonorMotion.emphasis, const Duration(milliseconds: 350));
      expect(DonorMotion.count, const Duration(milliseconds: 500));
      expect(DonorMotion.progress, const Duration(milliseconds: 650));
      expect(DonorMotion.standardCurve, Curves.easeOutCubic);
      expect(DonorMotion.easeOut, Curves.easeOut);
      expect(DonorMotion.overshoot, Curves.easeOutBack);
    });

    test('are ordered from shortest to longest and stay short', () {
      const ordered = [
        DonorMotion.press,
        DonorMotion.quick,
        DonorMotion.fast,
        DonorMotion.standard,
        DonorMotion.emphasis,
        DonorMotion.count,
        DonorMotion.progress,
      ];
      for (var i = 1; i < ordered.length; i++) {
        expect(ordered[i] > ordered[i - 1], isTrue, reason: 'index $i');
      }
      expect(ordered.first > Duration.zero, isTrue);
      // Purposeful motion never makes the user wait.
      expect(ordered.last <= const Duration(milliseconds: 700), isTrue);
    });
  });

  group('Reduced motion (NFR-11)', () {
    Future<BuildContext> contextWith(
      WidgetTester tester, {
      required bool reduceMotion,
    }) async {
      late BuildContext captured;
      await pumpDonor(
        tester,
        Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
        reduceMotion: reduceMotion,
      );
      return captured;
    }

    testWidgets('is off by default and durations are unchanged', (
      tester,
    ) async {
      final context = await contextWith(tester, reduceMotion: false);
      expect(DonorMotion.reduceMotion(context), isFalse);
      expect(
        DonorMotion.duration(context, DonorMotion.standard),
        DonorMotion.standard,
      );
    });

    testWidgets('collapses every duration to zero when requested', (
      tester,
    ) async {
      final context = await contextWith(tester, reduceMotion: true);
      expect(DonorMotion.reduceMotion(context), isTrue);
      for (final d in [
        DonorMotion.press,
        DonorMotion.quick,
        DonorMotion.fast,
        DonorMotion.standard,
        DonorMotion.emphasis,
        DonorMotion.count,
        DonorMotion.progress,
      ]) {
        expect(DonorMotion.duration(context, d), Duration.zero);
      }
    });

    testWidgets('is false when there is no MediaQuery', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(DonorMotion.reduceMotion(captured), isFalse);
    });

    testWidgets('stat card counts up normally', (tester) async {
      await pumpDonor(
        tester,
        const DonorStatCard(
          icon: Icons.inventory_2_outlined,
          value: 12,
          label: 'Donations',
        ),
      );
      // First frame starts the count-up from zero.
      expect(find.text('0'), findsOneWidget);
      expect(find.text('12'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('stat card shows the final value at once with reduced motion', (
      tester,
    ) async {
      await pumpDonor(
        tester,
        const DonorStatCard(
          icon: Icons.inventory_2_outlined,
          value: 12,
          label: 'Donations',
        ),
        reduceMotion: true,
      );
      await tester.pump();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });

    testWidgets('deadline ring and progress bar honour reduced motion', (
      tester,
    ) async {
      final now = DateTime.now();
      final donation = DonationModel(
        id: 'don-motion',
        donorId: 'donor-1',
        donorName: 'Test Donor',
        foodName: 'Test Rice',
        category: 'Cooked Food',
        quantity: 5,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(hours: 6)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 3)),
        pickupArea: 'Test Area',
        createdAt: now.subtract(const Duration(hours: 1)),
        updatedAt: now,
      );
      Future<List<Duration>> durations({required bool reduceMotion}) async {
        await pumpDonor(
          tester,
          Column(
            children: [
              DeadlineRing(donation: donation),
              const DonationProgress(status: DonationStatus.reserved),
            ],
          ),
          reduceMotion: reduceMotion,
        );
        final ring = tester.widget<TweenAnimationBuilder<double>>(
          find.descendant(
            of: find.byType(DeadlineRing),
            matching: find.byType(TweenAnimationBuilder<double>),
          ),
        );
        final steps = tester.widgetList<AnimatedContainer>(
          find.descendant(
            of: find.byType(DonationProgress),
            matching: find.byType(AnimatedContainer),
          ),
        );
        return [ring.duration, for (final s in steps) s.duration];
      }

      final normal = await durations(reduceMotion: false);
      expect(normal.first, DonorMotion.progress);
      expect(normal.skip(1), everyElement(DonorMotion.emphasis));

      final reduced = await durations(reduceMotion: true);
      expect(reduced, everyElement(Duration.zero));
    });

    testWidgets('Donor bottom bar animations honour reduced motion', (
      tester,
    ) async {
      Future<Iterable<Duration>> barDurations({
        required bool reduceMotion,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, app) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: reduceMotion),
              child: app!,
            ),
            home: RoleNavShell(role: 'Donor', state: DonorState()),
          ),
        );
        await tester.pumpAndSettle();
        final bar = find.byKey(const ValueKey('donor_bottom_bar'));
        expect(bar, findsOneWidget);
        // Flutter's own Material widget builds theme-change transitions
        // (kThemeChangeDuration) that only run when a Material's colour or
        // elevation changes. They are framework internals, not Donor
        // motion, so they are excluded; every other implicit animation in
        // the bar must follow DonorMotion.
        bool builtByMaterial(Element e) {
          Widget? parent;
          e.visitAncestorElements((a) {
            parent = a.widget;
            return false;
          });
          return parent is Material ||
              parent.runtimeType.toString() == '_InkFeatures';
        }

        final implicit = find
            .descendant(
              of: bar,
              matching: find.byWidgetPredicate(
                (w) => w is ImplicitlyAnimatedWidget,
              ),
            )
            .evaluate()
            .where((e) => !builtByMaterial(e))
            .map((e) => (e.widget as ImplicitlyAnimatedWidget).duration);
        final switchers = tester
            .widgetList<AnimatedSwitcher>(
              find.descendant(of: bar, matching: find.byType(AnimatedSwitcher)),
            )
            .map((w) => w.duration);
        return [...implicit, ...switchers];
      }

      final normal = await barDurations(reduceMotion: false);
      expect(normal, isNotEmpty);
      expect(normal.every((d) => d > Duration.zero), isTrue);

      final reduced = await barDurations(reduceMotion: true);
      expect(reduced.length, normal.length);
      expect(reduced, everyElement(Duration.zero));

      // Switching tabs still works with motion reduced, and the selected
      // destination is exposed to assistive technology.
      final bar = find.byKey(const ValueKey('donor_bottom_bar'));
      final profileTab = find.descendant(
        of: bar,
        matching: find.text(DonorStrings.navProfile),
      );
      await tester.tap(profileTab);
      await tester.pumpAndSettle();
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(profileTab),
        isSemantics(
          isSelected: true,
          isButton: true,
          label: DonorStrings.navProfile,
        ),
      );
      semantics.dispose();
    });
  });

  group('DonorStrings keep the original text (NFR-12)', () {
    test('navigation labels', () {
      expect(DonorStrings.navHome, 'Home');
      expect(DonorStrings.navMyDonations, 'My Donations');
      expect(DonorStrings.navPickupRequests, 'Pickup Requests');
      expect(DonorStrings.navProfile, 'Profile');
      expect(DonorStrings.navNewDonationTooltip, 'New donation');
    });

    test('cancel-donation message for 0, 1 and many pending requests', () {
      expect(
        DonorStrings.cancelDonationMessage('Rice', 0),
        '“Rice” will be removed from NGO listings. This can’t be undone.',
      );
      expect(
        DonorStrings.cancelDonationMessage('Rice', 1),
        '“Rice” will be removed from NGO listings. Its 1 pending request '
        'will also be cancelled. This can’t be undone.',
      );
      expect(
        DonorStrings.cancelDonationMessage('Rice', 3),
        '“Rice” will be removed from NGO listings. Its 3 pending requests '
        'will also be cancelled. This can’t be undone.',
      );
    });

    test('approve / reject messages', () {
      expect(
        DonorStrings.approveMessage('Rice', 'Hope Foundation'),
        '“Rice” will be reserved for Hope Foundation. Other pending '
        'requests can still be rejected.',
      );
      expect(
        DonorStrings.rejectMessage('Hope Foundation', 'Rice'),
        'The request from Hope Foundation for “Rice” will be marked as '
        'rejected. They will see this in their requests.',
      );
      expect(
        DonorStrings.requestApproved('Hope Foundation'),
        'Request approved for Hope Foundation. Donation is now Reserved.',
      );
      expect(
        DonorStrings.approvalBlockedStatus('Reserved'),
        'This donation is Reserved and can no longer be approved.',
      );
    });
  });
}
