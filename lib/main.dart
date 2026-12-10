import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';

/// Application entry point.
///
/// Firebase is initialized before anything else runs, so every later
/// startup step (state, navigation, workflows) can rely on Firebase
/// already being available. Firebase Authentication is in use (Phase 1);
/// Firestore, Storage and notifications are not used yet.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const FoodLinkApp());
}
