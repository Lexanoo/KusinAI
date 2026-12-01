// Registering with an email doesn't let you in until the address is verified: a made-up or someone
// else's address never gets past "Verify your email".

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/auth.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/screens/login_screen.dart';
import 'package:kusinai/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Firebase as seen by the app: sign-up makes an unverified account; [verifyInInbox] is the cook
/// opening the link in the email.
class _FakeAuth implements AuthService {
  AppUser? _user;
  int sent = 0;
  bool _clicked = false;

  void verifyInInbox() => _clicked = true;

  @override
  Future<void> init() async {}
  @override
  AppUser? get user => _user;
  @override
  Future<String?> idToken() async => null;
  @override
  Future<AppUser> signInWithEmail(String email, String password) async =>
      _user = AppUser(id: 'u1', email: email, name: 'Maria', emailVerified: _clicked);
  @override
  Future<AppUser> register(String name, String email, String password) async {
    sent++;
    return _user = AppUser(id: 'u1', email: email, name: name);
  }

  @override
  Future<AppUser?> signInWithGoogle() async => _user = const AppUser(id: 'g1', email: 'juan@gmail.com', emailVerified: true, google: true, hasPassword: false);
  @override
  Future<void> sendPasswordReset(String email) async {}
  @override
  Future<void> setPassword(String password) async {}
  @override
  Future<void> resendVerification() async => sent++;
  @override
  Future<bool> refreshVerified() async {
    final u = _user;
    if (u != null && _clicked) _user = AppUser(id: u.id, email: u.email, name: u.name, emailVerified: true);
    return _user?.emailVerified ?? false;
  }

  @override
  Future<void> signOut() async => _user = null;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Poppins');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
    }
    await loader.load();
  });

  test('only email + password accounts that are not verified are held back', () {
    expect(needsEmailVerification(null), isFalse);
    expect(needsEmailVerification(const AppUser(id: 'a', email: 'x@y.com')), isTrue);
    expect(needsEmailVerification(const AppUser(id: 'a', email: 'x@y.com', emailVerified: true)), isFalse);
    expect(needsEmailVerification(const AppUser(id: 'a', email: 'x@gmail.com', google: true)), isFalse);
  });

  testWidgets('a new email account waits at "Verify your email" until the link is opened', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    tester.view.physicalSize = const Size(360, 640) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final fake = _FakeAuth();
    final real = auth;
    auth = fake;
    addTearDown(() => auth = real);

    var loggedIn = 0;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: Scaffold(body: LoginScreen(onLogin: () => loggedIn++))));
    await _settle(tester);

    // Register with an address nobody has checked yet
    await tester.tap(find.text('Register').first);
    await _settle(tester);
    await tester.enterText(find.byType(TextField).at(0), 'Maria Santos');
    await tester.enterText(find.byType(TextField).at(1), 'not-a-real-address@gmail.com');
    await tester.enterText(find.byType(TextField).at(2), 'secret456');
    await tester.tap(find.text('Create Account'));
    await _settle(tester);
    expect(loggedIn, 0, reason: 'an unverified email must not get in');
    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.textContaining('not-a-real-address@gmail.com'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping "I've verified" without opening the link: still held back
    await tester.tap(find.text("I've verified my email"));
    await _settle(tester);
    expect(loggedIn, 0);
    expect(find.textContaining('Not verified yet'), findsOneWidget);

    // Resend works
    await tester.tap(find.text('Resend email'));
    await _settle(tester);
    expect(fake.sent, 2);

    // The owner opens the link: now they're in
    fake.verifyInInbox();
    await tester.tap(find.text("I've verified my email"));
    await _settle(tester);
    expect(loggedIn, 1);
  });

  testWidgets('signing in to an unverified account also stops at "Verify your email"; another email goes back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final fake = _FakeAuth();
    final real = auth;
    auth = fake;
    addTearDown(() => auth = real);

    var loggedIn = 0;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: Scaffold(body: LoginScreen(onLogin: () => loggedIn++))));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).at(0), 'maria@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'secret123');
    await tester.tap(find.text('Sign In').last);
    await _settle(tester);
    expect(loggedIn, 0);
    expect(find.text('Verify your email'), findsOneWidget);

    await tester.tap(find.text('Use a different email'));
    await _settle(tester);
    expect(fake.user, isNull, reason: 'signed out');
    expect(find.text('Verify your email'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}
