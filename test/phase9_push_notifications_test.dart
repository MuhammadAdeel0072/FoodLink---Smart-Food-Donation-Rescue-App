import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/screens/donor/donor_notifications_screen.dart';

import 'support/test_auth.dart';

/// Phase 9 (Spark revision): notifications are in-app only.
///
/// FCM sending needs trusted server logic (Cloud Functions,
/// Blaze), so the demo has no push: no `firebase_messaging`
/// dependency, no device-token registration, no foreground
/// banner or tap routing. Delivery is the realtime in-app
/// `notifications` record itself (FR-55/FR-57), which these
/// tests exercise end to end: a workflow event creates the
/// record for exactly its recipient, unread counts track it,
/// only the recipient can mark it read, and the notification
/// screen shows it. The `deviceTokens`/`pushDeliveries` rules
/// sections stay in `firestore.rules` harmless and unused.
void main() {
  group('in-app delivery', () {
    test('NGO request notifies the donor; approval notifies '
        'the NGO; nobody else sees either', () {
      final state = testState();
      loginAsSampleDonor(state);
      final donorUnreadBefore = state.unreadNotificationCount;
      final donorIdsBefore = state.myNotifications.map((n) => n.id).toSet();

      loginAsSampleNgo(state);
      final ngo = state.currentDonor!;
      final request = state.requestPickup('don-2', quantity: 5);
      // The requester is not notified about their own request.
      expect(
        state.myNotifications.where((n) => n.relatedRequestId == request.id),
        isEmpty,
      );

      loginAsSampleDonor(state);
      final delivered = state.myNotifications
          .where((n) => !donorIdsBefore.contains(n.id))
          .toList();
      expect(delivered, hasLength(1));
      expect(delivered.single.type, 'requestReceived');
      expect(delivered.single.title, 'New pickup request');
      expect(delivered.single.relatedRequestId, request.id);
      expect(delivered.single.isRead, isFalse);
      expect(state.unreadNotificationCount, donorUnreadBefore + 1);
      // Recipient scoping: the NGO cannot list the donor's record.
      expect(
        state.notificationsFor(ngo.id).map((n) => n.id),
        isNot(contains(delivered.single.id)),
      );

      state.approveRequest(request.id);
      loginAsSampleNgo(state);
      final approvals = state.myNotifications
          .where(
            (n) =>
                n.type == 'requestApproved' && n.relatedRequestId == request.id,
          )
          .toList();
      expect(approvals, hasLength(1));
      expect(approvals.single.isRead, isFalse);
      state.dispose();
    });

    test('mark one / mark all read; only the recipient may', () {
      final state = testState();
      loginAsSampleDonor(state);
      final first = state.myNotifications.first;
      final unreadBefore = state.unreadNotificationCount;
      state.markNotificationRead(first.id);
      expect(state.unreadNotificationCount, unreadBefore - 1);
      expect(
        state.myNotifications.firstWhere((n) => n.id == first.id).isRead,
        isTrue,
      );

      loginAsSampleNgo(state);
      expect(() => state.markNotificationRead(first.id), throwsStateError);

      loginAsSampleDonor(state);
      state.markAllNotificationsRead();
      expect(state.unreadNotificationCount, 0);
      state.dispose();
    });

    test('signed out: no notifications, sign-out needs no '
        'token cleanup', () async {
      final state = testState();
      expect(state.myNotifications, isEmpty);
      expect(state.unreadNotificationCount, 0);
      loginAsSampleDonor(state);
      await state.signOut();
      expect(state.currentDonor, isNull);
      expect(state.myNotifications, isEmpty);
      state.dispose();
    });

    testWidgets('notification screen shows the delivered '
        'record', (tester) async {
      final state = testState();
      loginAsSampleNgo(state);
      state.requestPickup('don-2', quantity: 5);
      loginAsSampleDonor(state);
      await tester.pumpWidget(
        MaterialApp(home: DonorNotificationsScreen(state: state)),
      );
      await tester.pumpAndSettle();
      expect(find.text('New pickup request'), findsWidgets);
      state.dispose();
    });

    testWidgets('app pumps signed in and out with no push '
        'wiring', (tester) async {
      final state = testState();
      await tester.pumpWidget(FoodLinkApp(state: state));
      await tester.pumpAndSettle();
      loginAsSampleDonor(state);
      await tester.pumpAndSettle();
      await state.signOut();
      await tester.pumpAndSettle();
      expect(state.currentDonor, isNull);
      state.dispose();
    });
  });

  group('no FCM on Spark (static)', () {
    test('no firebase_messaging in lib or pubspec; push files '
        'gone', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('firebase_messaging')));
      for (final f in Directory(
        'lib',
      ).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        expect(text.contains('firebase_messaging'), isFalse, reason: f.path);
        expect(text.contains('FirebaseMessaging'), isFalse, reason: f.path);
        expect(
          text.contains('PushNotificationService'),
          isFalse,
          reason: f.path,
        );
        expect(text.contains('deviceTokens'), isFalse, reason: f.path);
      }
      for (final gone in [
        'lib/repositories/push_notification_service.dart',
        'lib/repositories/firestore_device_token_store.dart',
        'lib/repositories/firebase_push_messaging_client.dart',
        'lib/repositories/firebase_donation_image_store.dart',
      ]) {
        expect(File(gone).existsSync(), isFalse, reason: gone);
      }
    });

    test('deviceTokens/pushDeliveries rules remain closed and '
        'unused', () {
      final rules = File('firestore.rules')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(rules, contains('match /deviceTokens/{id}'));
      final section = rules.substring(
        rules.indexOf('match /deviceTokens/{id}'),
        rules.indexOf('match /pushDeliveries/{id}'),
      );
      // Every verb is bound to the caller's own uid; no admin
      // read of other users' tokens, no client send path.
      expect(
        'request.auth.uid'.allMatches(section).length,
        greaterThanOrEqualTo(4),
      );
      expect(section, isNot(contains('isAdmin()')));
      final deliveries = rules.substring(
        rules.indexOf('match /pushDeliveries/{id}'),
      );
      expect(
        deliveries,
        contains('allow read, create, update, delete: if false;'),
      );
    });
  });
}
