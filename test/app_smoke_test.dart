// Walks through every screen of the real app at phone sizes, failing on any exception or layout overflow.
// (Speech plugins aren't available in tests, so voice falls back the way it does on a phone without them.)

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/logic/auth.dart';
import 'package:kusinai/logic/cooking_session.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/main.dart';
import 'package:kusinai/screens/home_screen.dart';
import 'package:kusinai/widgets/glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester, [int ms = 1200]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).first);
  await tester.pump();
  await tester.tap(find.text(text).first);
  await _settle(tester);
}

/// Loads the app font so text widths in the test match a phone (the default test font is much wider).
Future<void> _loadFont() async {
  // The app's font (Poppins, bundled in assets/fonts), so text widths match a phone
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
}

/// Firebase can't run in widget tests; this stands in for a Google account sign-in.
class _FakeAuth implements AuthService {
  AppUser? _user;
  @override
  Future<void> init() async {}
  @override
  AppUser? get user => _user;
  @override
  Future<String?> idToken() async => null;
  @override
  Future<AppUser> signInWithEmail(String email, String password) async => throw const AuthFailure('Wrong email or password.');
  @override
  Future<AppUser> register(String name, String email, String password) async => throw const AuthFailure('Enter your name.');
  @override
  Future<AppUser?> signInWithGoogle() async => _user = const AppUser(id: 'juan-uid', email: 'juan@gmail.com', name: 'Juan dela Cruz', emailVerified: true, google: true, hasPassword: false);
  @override
  Future<void> sendPasswordReset(String email) async {}
  @override
  Future<void> setPassword(String password) async {}
  @override
  Future<void> resendVerification() async {}
  @override
  Future<bool> refreshVerified() async => _user?.emailVerified ?? false;
  @override
  Future<void> signOut() async => _user = null;
}

void main() {
  setUpAll(_loadFont);
  setUp(() {
    auth = _FakeAuth();
  });

  for (final size in const [Size(390, 844), Size(360, 640)]) {
    testWidgets('every screen renders on a ${size.width.round()}×${size.height.round()} phone', (tester) async {
      SharedPreferences.setMockInitialValues({});
      CookingSession.instance.end();
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const KusinAIApp());
      expect(find.text('KusinAI'), findsWidgets); // splash
      await _settle(tester, 3600);

      // Login: a failed sign-in shows the error, register tab, then Google
      expect(find.text('Continue with Google'), findsOneWidget);
      await _tapText(tester, 'Sign In');
      await tester.tap(find.text('Sign In').last);
      await _settle(tester);
      expect(find.text('Wrong email or password.'), findsOneWidget);
      await _tapText(tester, 'Register');
      expect(find.text('Full Name'), findsOneWidget);
      expect(find.text('Remember me'), findsOneWidget);
      await _tapText(tester, 'Continue with Google');
      // Remember me (on by default) keeps the email for next time
      expect(Prefs.rememberMe, isTrue);
      expect(Prefs.rememberedEmail, 'juan@gmail.com');

      // Home: no search field (it's its own tab now); categories are always there
      expect(find.text("TODAY'S ULAM"), findsOneWidget);
      expect(find.byType(PhotoCard), findsWidgets);
      expect(find.byType(TextField), findsNothing);

      // The bar: Home · Search · Cook (the big middle button) · Saved · Profile
      for (final tab in ['Home', 'Search', 'Cook', 'Saved', 'Profile']) {
        expect(find.bySemanticsLabel(tab), findsWidgets, reason: tab);
      }

      // Search tab: typing narrows the dishes, ingredients find what you can cook, and a dish the
      // app doesn't have offers to write it with AI
      await tester.tap(find.bySemanticsLabel('Search').last);
      await _settle(tester);
      expect(find.text('All dishes'), findsOneWidget);
      expect(find.byType(RecipeRow), findsWidgets);
      await tester.enterText(find.byType(TextField).first, 'adobo');
      await _settle(tester);
      expect(find.byType(RecipeRow), findsOneWidget);
      expect(find.text('Chicken Adobo'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'manok, gata');
      await _settle(tester);
      expect(find.text('You can cook'), findsOneWidget);
      expect(find.byType(RecipeRow), findsWidgets);
      // One ingredient on its own finds the dishes that use it
      await tester.enterText(find.byType(TextField).first, 'gata');
      await _settle(tester);
      expect(find.text('Dishes with gata'), findsOneWidget);
      expect(find.text('Laing'), findsOneWidget);
      expect(find.text('Not in the app yet'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'pancit habhab');
      await _settle(tester);
      expect(find.text('Not in the app yet'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '');
      await _settle(tester);
      tester.testTextInput.hide();
      // The phone's back button on Search goes Home (it must not close the app)
      expect(await tester.binding.handlePopRoute(), isTrue);
      await _settle(tester);
      expect(find.text("TODAY'S ULAM"), findsOneWidget);
      // ...and the tab works too
      await tester.tap(find.bySemanticsLabel('Search').last);
      await _settle(tester);
      expect(find.text('All dishes'), findsOneWidget);
      tester.testTextInput.hide();
      await tester.tap(find.bySemanticsLabel('Home').last);
      await _settle(tester);
      expect(find.text("TODAY'S ULAM"), findsOneWidget);

      // No region filter or kitchen skills any more
      expect(find.bySemanticsLabel('Filter by region'), findsNothing);
      expect(find.text('Kitchen Skills'), findsNothing);
      await _tapText(tester, 'Lunch');
      await tester.drag(find.text('Lunch'), const Offset(400, 0));
      await _settle(tester);
      await _tapText(tester, 'All');

      // Opening a recipe from down Home and coming back keeps Home where it was
      final homeScroll = find.byKey(const PageStorageKey('home-scroll'));
      double homeOffset() => tester.state<ScrollableState>(find.descendant(of: homeScroll, matching: find.byType(Scrollable)).first).position.pixels;
      expect(find.text('Top Charts'), findsNothing); // its own page now
      expect(find.byType(RecipeRow), findsNothing);
      await tester.drag(homeScroll, const Offset(0, -300));
      await _settle(tester);
      final scrolled = homeOffset();
      expect(scrolled, greaterThan(100));
      await tester.tap(find.byType(PhotoCard).hitTestable().first);
      await _settle(tester);
      expect(find.text('Start cooking'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await _settle(tester);
      expect(homeOffset(), closeTo(scrolled, 1));

      // Explore's "See all" opens Top Charts: every dish, ranked; a recipe from it comes back to it
      await tester.ensureVisible(find.text('See all'));
      await tester.tap(find.text('See all'));
      await _settle(tester);
      expect(find.text('Top Charts'), findsOneWidget);
      expect(find.text('1'), findsOneWidget); // rank numbers
      final ranked = tester.widgetList<RecipeRow>(find.byType(RecipeRow, skipOffstage: false)).toList();
      expect(ranked.length, greaterThanOrEqualTo(4));
      await tester.tap(find.byType(RecipeRow).first);
      await _settle(tester);
      expect(find.text('Start cooking'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await _settle(tester);
      expect(find.text('Top Charts'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue); // phone's back: Home
      await _settle(tester);
      expect(find.text("TODAY'S ULAM"), findsOneWidget);
      await tester.drag(homeScroll, const Offset(0, 3000));
      await _settle(tester);

      // Recipe page: the 3D plate, then every section down the page
      await _tapText(tester, 'Sinigang na Baboy');
      expect(find.text('Start cooking'), findsOneWidget);
      expect(find.byType(PlateShowcase), findsOneWidget);
      await tester.drag(find.byType(PlateShowcase), const Offset(40, 20));
      await _settle(tester);
      // The steps aren't listed on the recipe page: KusinAI walks you through them in Cooking Mode
      expect(find.text('Directions'), findsNothing);
      for (final section in ['Ingredients', 'Tips from KusinAI']) {
        await tester.ensureVisible(find.text(section));
        await _settle(tester, 300);
      }

      // Cooking mode with the assistant open
      await _tapText(tester, 'Start cooking');
      await _settle(tester, 3000);
      expect(find.textContaining('AI COOKING MODE'), findsOneWidget);
      expect(find.bySemanticsLabel('Back'), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Type instead'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, 'what ingredients do I need?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await _settle(tester, 3000);
      expect(find.text('Tadyang ng baboy').evaluate().isNotEmpty || find.text('Pork ribs').evaluate().isNotEmpty, isTrue);
      await tester.enterText(find.byType(TextField).last, 'next step');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await _settle(tester, 3000);

      // "Set the timer" starts the step's own time; the header shows HH:MM:SS
      await tester.enterText(find.byType(TextField).last, 'set the timer');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await _settle(tester, 3000);
      expect(find.textContaining(RegExp(r'^\d\d:\d\d:\d\d$')), findsWidgets);

      // Back goes Home, where the started dish waits under "Continue cooking"
      expect(find.bySemanticsLabel('Close'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await _settle(tester);
      expect(find.text("TODAY'S ULAM"), findsOneWidget);
      expect(find.text('Continue cooking'), findsOneWidget);
      expect(find.text('Step 2/${recipes.firstWhere((r) => r.name == 'Sinigang na Baboy').steps.length}'), findsOneWidget);
      await tester.tap(find.text('Continue cooking'));
      await _settle(tester, 3000);
      // AI Cooking Mode no longer shows a step counter or step card
      expect(find.textContaining('Step 2/'), findsNothing);
      expect(find.text('Sinigang na Baboy'), findsWidgets);
      expect(find.textContaining('Welcome back', findRichText: true), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await _settle(tester);

      // Stopping it (with Undo), then stopping for real
      await tester.tap(find.bySemanticsLabel('Stop cooking'));
      await _settle(tester);
      expect(find.text('Continue cooking'), findsNothing);
      await _tapText(tester, 'Undo');
      expect(find.text('Continue cooking'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Stop cooking'));
      await _settle(tester, 4500);

      // Tabs
      for (final tab in ['Saved', 'Profile', 'Home']) {
        await tester.tap(find.bySemanticsLabel(tab).last);
        await _settle(tester);
        if (tab == 'Profile') {
          expect(find.text('Juan dela Cruz'), findsOneWidget);
          expect(find.text('juan@gmail.com'), findsOneWidget);
        }
      }

      // AI tab without a dish: suggestions for now (waits up to 5 s for the weather, which tests don't have)
      await tester.tap(find.bySemanticsLabel('Cook').last);
      await _settle(tester, 1000);
      expect(find.text('SUGGESTED FOR NOW'), findsOneWidget);
      await _settle(tester, 6000);
      await tester.tap(find.bySemanticsLabel('Back').first);
      await _settle(tester);
      // Back on Home (where it was scrolled to before, so don't look for a particular dish)
      expect(find.byType(HomeScreen), findsOneWidget);

      // Signing out and back in starts Home at the top again
      await tester.tap(find.bySemanticsLabel('Home').last);
      await _settle(tester);
      await tester.drag(homeScroll, const Offset(0, -900));
      await _settle(tester);
      expect(homeOffset(), greaterThan(100));
      await tester.tap(find.bySemanticsLabel('Profile').last);
      await _settle(tester);
      // To the very bottom, so Sign Out sits above the tab bar
      await tester.drag(find.text('Juan dela Cruz'), const Offset(0, -3000));
      await _settle(tester);
      ScaffoldMessenger.of(tester.element(find.text('Sign Out'))).clearSnackBars(); // the earlier "Stopped cooking" toast
      await _settle(tester);
      await tester.tap(find.text('Sign Out'));
      await _settle(tester);
      await _tapText(tester, 'Continue with Google');
      expect(homeOffset(), 0);

      // Leave everything idle so timers wind down
      await _settle(tester, 6000);
    });
  }
}
