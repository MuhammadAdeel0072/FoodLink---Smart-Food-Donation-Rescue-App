import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/firebase_options.dart';
import 'package:foodlink/main.dart' as entrypoint;

/// Minimal fake Firebase platform: records `initializeApp` calls and
/// serves the created app back. It never touches a network, a method
/// channel, or a real Firebase project, so this test runs without a
/// live Firebase connection.
class FakeFirebasePlatform extends FirebasePlatform {
  final List<FirebaseAppPlatform> _apps = [];

  @override
  List<FirebaseAppPlatform> get apps => List.unmodifiable(_apps);

  @override
  Future<FirebaseAppPlatform> initializeApp({
    String? name,
    FirebaseOptions? options,
  }) async {
    final app = FirebaseAppPlatform(
      name ?? defaultFirebaseAppName,
      options!,
    );
    _apps.add(app);
    return app;
  }

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) {
    return _apps.firstWhere((app) => app.name == name);
  }
}

void main() {
  late FakeFirebasePlatform fake;

  setUp(() {
    fake = FakeFirebasePlatform();
    Firebase.delegatePackingProperty = fake;
  });

  tearDown(() {
    Firebase.delegatePackingProperty = null;
  });

  testWidgets('main() initializes Firebase before running the app',
      (tester) async {
    // `flutter test` runs on the Linux host, for which
    // DefaultFirebaseOptions.currentPlatform throws (Linux was never
    // configured via FlutterFire). Run the entry point as the Windows
    // target so the generated options resolve. Set and reset inside
    // the test body: the framework verifies foundation debug variables
    // are unset after the test, before `tearDown` callbacks run.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await entrypoint.main();
      await tester.pump();

      // Firebase was initialized exactly once, with the current-platform
      // (Windows, per the override) options from firebase_options.dart.
      expect(fake.apps, hasLength(1));
      expect(Firebase.apps, hasLength(1));
      expect(Firebase.app().options.projectId, 'foodlink-donor-app-2026');
      expect(
        Firebase.app().options.appId,
        DefaultFirebaseOptions.windows.appId,
      );

      // ... and only then did the app itself start.
      expect(find.byType(FoodLinkApp), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
