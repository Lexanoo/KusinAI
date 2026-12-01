// Sign-in with Firebase Authentication: email + password, or a Google account.
// Needs the app registered in Firebase (android/app/google-services.json, see README).

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'platform.dart';

/// Who's signed in, as shown on the profile.
class AppUser {
  const AppUser({required this.id, required this.email, this.name, this.photoUrl, this.emailVerified = false, this.google = false, this.hasPassword = true});

  /// The account's Firebase user id; their cloud data is stored under it.
  final String id;
  final String email;
  final String? name;
  final String? photoUrl;
  final bool emailVerified;

  /// Signed in with a Google account (rather than email + password).
  final bool google;

  /// The account can also sign in with email + password. A Google account has no password until
  /// the cook sets one (Profile → Set a password).
  final bool hasPassword;

  /// The name to greet them with: their name, or the part of the email before the @.
  String get displayName => (name != null && name!.trim().isNotEmpty) ? name!.trim() : email.split('@').first;
}

/// A sign-in problem worth telling the user about.
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class AuthService {
  /// Connects to Firebase (call once at startup). Never throws.
  Future<void> init();

  /// The signed-in user, kept between app launches.
  AppUser? get user;

  /// A fresh sign-in token for the cloud database, or null when signed out.
  Future<String?> idToken();

  Future<AppUser> signInWithEmail(String email, String password);
  Future<AppUser> register(String name, String email, String password);

  /// Returns null if the user closed the Google account picker.
  Future<AppUser?> signInWithGoogle();
  Future<void> sendPasswordReset(String email);

  /// Adds an email + password sign-in to the signed-in account (for cooks who joined with Google),
  /// so the same account, with the same data, opens either way.
  Future<void> setPassword(String password);

  /// Emails the signed-in user a new link to confirm their address.
  Future<void> resendVerification();

  /// Checks with Firebase whether they've confirmed their email since signing in.
  Future<bool> refreshVerified();
  Future<void> signOut();
}

/// Signed up with email + password but hasn't opened the link in the verification email yet. Such an
/// account could belong to an address that doesn't exist (or isn't theirs), so it stays at the
/// "Verify your email" step: no Home, no cloud data, no Gemini. Google accounts are verified by Google.
bool needsEmailVerification(AppUser? user) => user != null && !user.emailVerified && !user.google;

/// What's missing from a new password, or null when it's strong enough.
String? passwordProblem(String password) {
  if (password.length < 8) return 'Use at least 8 characters.';
  if (!password.contains(RegExp('[A-Za-z]')) || !password.contains(RegExp('[0-9]'))) return 'Mix letters and numbers.';
  return null;
}

/// 0 (weak) to 3 (strong): length, letters with numbers, and symbols or mixed case.
int passwordStrength(String password) {
  if (password.isEmpty) return 0;
  var score = 0;
  if (password.length >= 8) score++;
  if (password.length >= 12) score++;
  if (password.contains(RegExp('[A-Za-z]')) && password.contains(RegExp('[0-9]'))) score++;
  if (password.contains(RegExp(r'[^A-Za-z0-9]')) || (password.contains(RegExp('[a-z]')) && password.contains(RegExp('[A-Z]')))) score++;
  return passwordProblem(password) != null ? 1 : score.clamp(1, 3);
}

/// The app's sign-in service. Tests swap in a fake.
AuthService auth = FirebaseAuthService();

class FirebaseAuthService implements AuthService {
  static const _webClientId = '665431208802-fhrr9989mefem3sklkq5ajne0l1dkf90.apps.googleusercontent.com';

  bool _ready = false;
  bool _googleReady = false;

  @override
  Future<void> init() async {
    try {
      // Phones read android/app/google-services.json (or GoogleService-Info.plist on iPhone);
      // Windows gets the same settings in code
      await Firebase.initializeApp(options: desktopFirebaseOptions);
      _ready = true;
      await _startAppCheck();
    } catch (_) {
      _ready = false;
    }
  }

  /// App Check's token for APKs installed from a file (not from Google Play). Google Play Integrity
  /// only vouches for apps installed from the Play Store, so a shared APK fails it ("Too many
  /// attempts") and Gemini refuses the app. Register this token once in Firebase console → App Check
  /// → Apps → (the Android app) → ⋮ → Manage debug tokens. Override with
  /// --dart-define=APP_CHECK_DEBUG_TOKEN=...
  static const _appCheckToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN', defaultValue: '3C23DE62-5772-428C-BDDF-041E8E7514C4');

  /// Build with --dart-define=PLAY_STORE=true for the Google Play release: App Check then uses Play
  /// Integrity, which is stronger but only works for installs from the Play Store.
  static const _playStore = bool.fromEnvironment('PLAY_STORE');

  /// App Check proves requests (sign-in, the Gemini AI cooking assistant) come from the real app on a
  /// real phone, so a copied API key can't run up the Gemini bill.
  static Future<void> _startAppCheck() async {
    if (!isPhone) return;
    try {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: _playStore ? const AndroidPlayIntegrityProvider() : const AndroidDebugProvider(debugToken: _appCheckToken),
        providerApple: kDebugMode ? const AppleDebugProvider() : const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
    } catch (e) {
      debugPrint('App Check unavailable: $e');
    }
  }

  FirebaseAuth get _auth {
    if (!_ready) throw const AuthFailure("Sign-in isn't set up yet. Add the Firebase config file to the app (see README).");
    return FirebaseAuth.instance;
  }

  static AppUser _toAppUser(User u) => AppUser(
        id: u.uid,
        email: u.email ?? '',
        name: u.displayName,
        photoUrl: u.photoURL,
        emailVerified: u.emailVerified,
        google: u.providerData.any((p) => p.providerId == GoogleAuthProvider.PROVIDER_ID),
        hasPassword: u.providerData.any((p) => p.providerId == EmailAuthProvider.PROVIDER_ID),
      );

  @override
  AppUser? get user {
    if (!_ready) return null;
    final u = FirebaseAuth.instance.currentUser;
    return u == null ? null : _toAppUser(u);
  }

  @override
  Future<String?> idToken() async => _ready ? FirebaseAuth.instance.currentUser?.getIdToken() : null;

  @override
  Future<AppUser> signInWithEmail(String email, String password) async {
    _checkEmail(email);
    if (password.isEmpty) throw const AuthFailure('Enter your password.');
    try {
      final cred = await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
      return _toAppUser(cred.user!);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e));
    }
  }

  @override
  Future<AppUser> register(String name, String email, String password) async {
    if (name.trim().isEmpty) throw const AuthFailure('Enter your name.');
    _checkEmail(email);
    if (passwordProblem(password) case final problem?) throw AuthFailure(problem);
    try {
      final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
      final u = cred.user!;
      await u.updateDisplayName(name.trim());
      // Firebase emails a link so they can confirm the address is theirs
      try {
        await u.sendEmailVerification();
      } catch (_) {}
      await u.reload();
      return _toAppUser(_auth.currentUser ?? u);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e));
    }
  }

  @override
  Future<AppUser?> signInWithGoogle() async {
    if (!isPhone) throw const AuthFailure('Google sign-in works in the phone app. On this computer, sign in with your email and password.');
    final firebase = _auth;
    try {
      await _initGoogle();
      // Forget the last account so the phone shows every Google account to choose from,
      // instead of signing straight back in with the one used before
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw const AuthFailure("Google didn't return a sign-in token. Try again.");
      final cred = await firebase.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      return _toAppUser(cred.user!);
    } on GoogleSignInException catch (e) {
      // Android reports a misconfigured app (no SHA-1 in Firebase) as "canceled" too, after the
      // account was picked; only a real close of the picker stays quiet
      final closed = e.code == GoogleSignInExceptionCode.interrupted ||
          (e.code == GoogleSignInExceptionCode.canceled && (e.description == null || e.description!.toLowerCase().contains('cancel')));
      if (closed) return null;
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.clientConfigurationError ||
          e.code == GoogleSignInExceptionCode.providerConfigurationError) {
        throw AuthFailure("Google sign-in isn't set up for this app yet. Add the app's SHA-1 fingerprint in Firebase (see README).${e.description != null ? '\n${e.description}' : ''}");
      }
      throw AuthFailure("Couldn't sign in with Google${e.description != null ? ': ${e.description}' : '.'}");
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e));
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    _checkEmail(email);
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e));
    }
  }

  @override
  Future<void> setPassword(String password) async {
    if (passwordProblem(password) case final problem?) throw AuthFailure(problem);
    final u = _auth.currentUser;
    if (u == null || u.email == null) throw const AuthFailure('Sign in first.');
    try {
      await u.linkWithCredential(EmailAuthProvider.credential(email: u.email!, password: password));
      await u.reload();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e));
    }
  }

  @override
  Future<void> resendVerification() async {
    final u = _auth.currentUser;
    if (u == null) throw const AuthFailure('Sign in first.');
    try {
      await u.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e));
    }
  }

  @override
  Future<bool> refreshVerified() async {
    try {
      await _auth.currentUser?.reload();
    } catch (_) {}
    final verified = user?.emailVerified ?? false;
    // The cloud database only lets in tokens that say email_verified, so get a fresh one now
    if (verified) {
      try {
        await _auth.currentUser?.getIdToken(true);
      } catch (_) {}
    }
    return verified;
  }

  @override
  Future<void> signOut() async {
    if (!_ready) return;
    await FirebaseAuth.instance.signOut();
    // Also after an app restart, when Google sign-in hasn't been set up yet this session
    if (isPhone) {
      try {
        await _initGoogle();
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  Future<void> _initGoogle() async {
    if (_googleReady) return;
    // The Firebase project's web client (google-services.json, client_type 3): Firebase only
    // accepts Google ID tokens issued for it
    await GoogleSignIn.instance.initialize(serverClientId: _webClientId);
    _googleReady = true;
  }

  static void _checkEmail(String email) {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) throw const AuthFailure('Enter a valid email address.');
  }

  static String _message(FirebaseAuthException e) => switch (e.code) {
        'invalid-email' => 'Enter a valid email address.',
        'user-disabled' => 'This account has been turned off.',
        // A Google account has no password, so trying one also lands here
        'user-not-found' || 'wrong-password' || 'invalid-credential' || 'INVALID_LOGIN_CREDENTIALS' =>
          'Wrong email or password. Signed up with Google? Tap "Continue with Google" instead.',
        'provider-already-linked' || 'credential-already-in-use' => 'This account already has a password.',
        'requires-recent-login' => 'For your safety, sign out, sign in again, then set your password.',
        'email-already-in-use' => 'An account already uses this email. Sign in instead.',
        'weak-password' => 'Use a stronger password: at least 8 characters, with letters and numbers.',
        'too-many-requests' => 'Too many tries. For your safety, wait a few minutes and try again.',
        'network-request-failed' => 'No internet connection.',
        'operation-not-allowed' => "This sign-in method isn't turned on in Firebase yet.",
        'account-exists-with-different-credential' => 'This email already signs in another way. Use email and password.',
        // Firebase's own messages can name internals; keep them out of the app
        _ => 'Something went wrong. Try again.',
      };
}
