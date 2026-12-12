import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/forgot_password_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Auth-form focus/editing regressions.
///
/// The old submit path unfocused the whole form up front and never
/// restored focus, so after a failed login the keyboard was gone
/// and the password could not be edited (backspace did nothing)
/// until the field was tapped again. These tests pin: focus lands
/// back on the error field, fields stay editable (backspace works)
/// in matching and mismatching states, and shown errors clear /
/// revalidate as the user edits.
void main() {
  Finder field(String key) => find.byKey(ValueKey(key));

  EditableText editable(WidgetTester tester, String key) =>
      tester.widget<EditableText>(
        find.descendant(of: field(key), matching: find.byType(EditableText)),
      );

  String textOf(WidgetTester tester, String key) =>
      editable(tester, key).controller.text;

  Future<void> pumpLogin(WidgetTester tester, DonorState state) async {
    await tester.pumpWidget(MaterialApp(home: AuthScreen(state: state)));
    await tester.pumpAndSettle();
  }

  Future<void> pumpSignup(WidgetTester tester, DonorState state) async {
    await tester.pumpWidget(
      MaterialApp(home: AuthScreen(state: state, isSignup: true)),
    );
    await tester.pumpAndSettle();
  }

  group('login form focus and editing', () {
    testWidgets('failed login refocuses the password field; backspace '
        'and retyping work without tapping the field again', (tester) async {
      final state = testState();
      await pumpLogin(tester, state);
      await tester.enterText(field('auth-email-field'), 'adeel@foodlink.demo');
      await tester.enterText(field('auth-password-field'), 'wrong-password');
      await tester.tap(find.widgetWithText(FilledButton, 'Log In'));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect email or password.'), findsOneWidget);
      // Focus is back on the password field (not dropped), and the
      // field was never disabled.
      expect(
        editable(tester, 'auth-password-field').focusNode.hasFocus,
        isTrue,
      );
      final textField = tester.widget<TextField>(
        find.descendant(
          of: field('auth-password-field'),
          matching: find.byType(TextField),
        ),
      );
      expect(textField.enabled, isNot(false));
      // Backspace edits immediately — the reported defect.
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(textOf(tester, 'auth-password-field'), 'wrong-passwor');
      // Correcting the password clears the server error and the
      // retry succeeds from the same field.
      await tester.enterText(field('auth-password-field'), 'demo1234');
      // The generic failure is a SnackBar; let it time out.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect email or password.'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Log In'));
      await tester.pumpAndSettle();
      expect(state.auth.currentUser?.email, 'adeel@foodlink.demo');
    });

    testWidgets('invalid email submit focuses the email field and the '
        'error clears as it is fixed', (tester) async {
      final state = testState();
      await pumpLogin(tester, state);
      await tester.enterText(field('auth-email-field'), 'not-an-email');
      await tester.enterText(field('auth-password-field'), 'demo1234');
      await tester.tap(find.widgetWithText(FilledButton, 'Log In'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
      expect(editable(tester, 'auth-email-field').focusNode.hasFocus, isTrue);
      await tester.enterText(field('auth-email-field'), 'adeel@foodlink.demo');
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid email address.'), findsNothing);
    });

    testWidgets('compact layout: no reserved blank helper line under fields', (
      tester,
    ) async {
      final state = testState();
      await pumpLogin(tester, state);
      for (final key in ['auth-email-field', 'auth-password-field']) {
        final textField = tester.widget<TextField>(
          find.descendant(of: field(key), matching: find.byType(TextField)),
        );
        // No blank helper line: fields stay compact like the older UI.
        expect(textField.decoration?.helperText, isNot(' '), reason: key); // compact layout: no reserved blank helper line
        expect(textField.decoration?.errorMaxLines, 2, reason: key);
      }
    });
  });

  group('signup confirm-password editing', () {
    testWidgets('backspace in a matching confirm shows the mismatch; '
        'fixing it clears the error', (tester) async {
      final state = testState();
      await pumpSignup(tester, state);
      await tester.enterText(field('auth-password-field'), 'password1');
      await tester.ensureVisible(field('signup-confirm-field'));
      await tester.enterText(field('signup-confirm-field'), 'password1');
      await tester.pump();
      expect(find.textContaining('Passwords do not match'), findsNothing);
      // Backspace while matching: now mismatching, error appears
      // live and the field stays editable.
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(textOf(tester, 'signup-confirm-field'), 'password');
      expect(find.textContaining('Passwords do not match'), findsOneWidget);
      // Backspace again while mismatching still edits.
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(textOf(tester, 'signup-confirm-field'), 'passwor');
      expect(find.textContaining('Passwords do not match'), findsOneWidget);
      // Retyping to a match clears the error without a submit.
      await tester.enterText(field('signup-confirm-field'), 'password1');
      await tester.pump();
      expect(find.textContaining('Passwords do not match'), findsNothing);
    });

    testWidgets('editing the password updates the confirm match state', (
      tester,
    ) async {
      final state = testState();
      await pumpSignup(tester, state);
      await tester.enterText(field('auth-password-field'), 'password1');
      await tester.ensureVisible(field('signup-confirm-field'));
      await tester.enterText(field('signup-confirm-field'), 'password1');
      await tester.pump();
      expect(find.textContaining('Passwords do not match'), findsNothing);
      // Break the match from the password side: no stale "matching".
      await tester.ensureVisible(field('auth-password-field'));
      await tester.enterText(field('auth-password-field'), 'password12');
      await tester.pump();
      expect(find.textContaining('Passwords do not match'), findsOneWidget);
      // Restore the match from the password side: error clears.
      await tester.enterText(field('auth-password-field'), 'password1');
      await tester.pump();
      expect(find.textContaining('Passwords do not match'), findsNothing);
    });

    testWidgets('confirm field has newPassword autofill; weak signup '
        'password revalidates as it is fixed', (tester) async {
      final state = testState();
      await pumpSignup(tester, state);
      final confirm = tester.widget<TextField>(
        find.descendant(
          of: field('signup-confirm-field'),
          matching: find.byType(TextField),
        ),
      );
      expect(confirm.autofillHints, contains(AutofillHints.newPassword));
      await tester.enterText(field('auth-password-field'), 'abc');
      await tester.pump();
      expect(find.textContaining('at least'), findsWidgets);
      await tester.enterText(field('auth-password-field'), 'password1');
      await tester.pump();
      // Helper text mentions the minimum; the error is gone.
      expect(find.textContaining('Password must be at least'), findsNothing);
    });
  });

  group('forgot-password form focus and editing', () {
    testWidgets('invalid email keeps focus and stays editable; fixing '
        'it clears the error', (tester) async {
      final state = testState();
      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(state: state)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(field('reset-email-field'), 'not-an-email');
      await tester.tap(find.text('Send reset email'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
      expect(editable(tester, 'reset-email-field').focusNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(textOf(tester, 'reset-email-field'), 'not-an-emai');
      await tester.enterText(field('reset-email-field'), 'adeel@foodlink.demo');
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid email address.'), findsNothing);
    });
  });
}
