import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';

/// Application entry point.
///
/// Firebase is initialized before anything else runs, so every later
/// startup step (state, navigation, workflows) can rely on Firebase
/// already being available. Auth and Firestore are in use; donation
/// photos are base64 slots in Firestore and notifications are
/// in-app only — the Spark plan has no Storage bucket and no FCM
/// sending, so neither is wired here.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const FoodLinkApp());
}
