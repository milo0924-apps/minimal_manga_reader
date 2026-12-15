import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase configuration for `minimal-manga-reader` across Web (Vercel / iOS Safari)
/// and Android (Z Fold 6 APK).
///
/// Security note: Firebase API keys & App IDs are public client identifiers.
/// Per-user privacy is enforced server-side by Cloud Firestore Security Rules
/// (`request.auth != null && request.auth.uid == userId`).
class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatformOrNull {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return null;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBFmPOnZA_OrzQb5e23C6mMjRtAaSyLdcA',
    appId: '1:73733866899:web:2374701a6de957bfe35466',
    messagingSenderId: '73733866899',
    projectId: 'minimal-manga-reader',
    authDomain: 'minimal-manga-reader.firebaseapp.com',
    storageBucket: 'minimal-manga-reader.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBFmPOnZA_OrzQb5e23C6mMjRtAaSyLdcA',
    appId: '1:73733866899:android:a3bfa5f9be219fc9e35466',
    messagingSenderId: '73733866899',
    projectId: 'minimal-manga-reader',
    storageBucket: 'minimal-manga-reader.firebasestorage.app',
  );
}
