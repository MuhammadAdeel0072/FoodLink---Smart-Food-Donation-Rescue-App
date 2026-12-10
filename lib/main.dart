import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';

/// Application entry point.
///
/// Firebase is initialized before anything else runs, so every later
/// startup step (state, navigation, workflows) can rely on Firebase
/// already being available. No Firebase feature (Auth, Firestore,
/// Storage, notifications) is used yet — this is core initialization
/// only (Phase D).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const FoodLinkApp());
}
