// What the current platform can do. KusinAI is built for phones; on desktop (Windows) a few
// phone-only features fall back: Google sign-in, Gemini Live audio, and the config file Firebase reads.

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Android or iPhone.
bool get isPhone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Firebase settings for desktop builds. Phones read android/app/google-services.json (or
/// GoogleService-Info.plist) instead. Same project (kusinai-b7c14) and the same public values.
FirebaseOptions? get desktopFirebaseOptions => isPhone || kIsWeb
    ? null
    : const FirebaseOptions(
        apiKey: 'AIzaSyBfacYFQJA25A13QKXByN8REIbNk71P-fc',
        appId: '1:665431208802:android:4e37c75e685021defa723b',
        messagingSenderId: '665431208802',
        projectId: 'kusinai-b7c14',
        authDomain: 'kusinai-b7c14.firebaseapp.com',
        storageBucket: 'kusinai-b7c14.firebasestorage.app',
      );
