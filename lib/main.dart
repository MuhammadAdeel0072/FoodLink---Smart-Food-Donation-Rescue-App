import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'repositories/firebase_push_messaging_client.dart';

/// Application entry point.
///
/// Firebase is initialized before anything else runs, so every later
/// startup step (state, navigation, workflows) can rely on Firebase
/// already being available. Auth, Firestore and Storage are in use;
/// push notifications (Phase 9) register the device token while
/// signed in — delivery is trusted Functions logic, not deployed
/// yet, so no push arrives until that deployment (DEC-05/DEC-09).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(foodLinkBackgroundMessageHandler);
  runApp(const FoodLinkApp());
}
