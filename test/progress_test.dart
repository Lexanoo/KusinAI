// Cooking progress (cooked count, streak, badges, level) and the profile buttons that use it.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/widgets/assistant_cards.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/logic/progress.dart';
import 'package:kusinai/screens/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The app font, so text widths match a phone (the default test font is much wider).
Future<void> _loadFont() async {
  // The app's font (Poppins, bundled in assets/fonts), so text widths match a phone
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadFont);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
  });

  test('a new cook starts at Beginner with nothing earned', () {
    expect(CookingProgress.cooked, 0);
    expect(CookingProgress.streak, 0);
    expect(CookingProgress.level.name, 'Beginner');
    expect(CookingProgress.badges.where((b) => b.earned), isEmpty);
  });

  test('finished dishes count toward badges, streak and level', () {
    final now = DateTime.now();
    // Sinigang three days running, then three other dishes today
    for (var d = 2; d >= 0; d--) {
      CookingProgress.recordCooked('2', DateTime(now.year, now.month, now.day - d, 12));
    }
    for (final id in ['1', '3', '5']) {
      CookingProgress.recordCooked(id, now);
    }

    expect(CookingProgress.cooked, 6);
    expect(CookingProgress.distinctCooked, 4);
    expect(CookingProgress.streak, 3);
    final earned = {
      for (final b in CookingProgress.badges)
        if (b.earned) b.label,
    };
    expect(earned, {'First Cook', '5-Star Chef', 'Spice Expert', 'Sabaw Lover'});
  });

  test('the levels grow with the number of dishes in the app', () {
    expect(cookLevels(55).map((l) => (l.name, l.from)), [('Beginner', 0), ('Intermediate', 6), ('Advanced', 19), ('Master', 39)]);
    expect(cookLevels(100).map((l) => l.from), [0, 10, 35, 70], reason: 'more dishes, higher targets');
    expect(cookLevels(3).map((l) => l.from), [0, 1, 2, 3], reason: 'always climbable, even with few dishes');
    // With the app's own dishes: 4 different dishes is Beginner, part of the way to Intermediate
    for (final id in ['1', '2', '4', '6']) {
      CookingProgress.recordCooked(id);
    }
    final first = cookLevels()[1].from;
    expect(CookingProgress.level.name, 4 >= first ? 'Intermediate' : 'Beginner');
    expect(CookingProgress.nextLevel, isNotNull);
    expect(CookingProgress.levelProgress, greaterThan(0));
  });

  test('finishing a dish returns its new badges: the dish badge once, achievements when earned', () {
    final first = CookingProgress.finishDish('30'); // Tapsilog, a breakfast
    expect([for (final b in first) b.label], ['Tapsilog', 'First Cook', 'Almusal Champ']);
    final again = CookingProgress.finishDish('30');
    expect(again, isEmpty, reason: 'nothing new the second time');
    expect(CookingProgress.cookedDishes.single, (id: '30', name: 'Tapsilog', image: 'assets/recipes/dish-tapsilog.jpg', times: 2, fromAi: false));
  });

  test('a dish Gemini guided from the web counts too, and earns Web Explorer', () {
    final id = CookingProgress.guidedId('Sinigang na Hipon');
    expect(id, 'guided:sinigang-na-hipon');
    final badges = CookingProgress.finishDish(id, name: 'Sinigang na Hipon');
    expect([for (final b in badges) b.label], containsAll(['Sinigang na Hipon', 'First Cook', 'Web Explorer']));
    final dish = CookingProgress.cookedDishes.single;
    expect(dish.name, 'Sinigang na Hipon');
    expect(dish.fromAi, isTrue);
    // Synced from another phone (only the id): still has a readable name
    expect(CookingProgress.dishName('guided:pancit-habhab'), 'Pancit Habhab');
  });

  test('a recipe Gemini wrote keeps its name in the badges after it is gone', () {
    CookingProgress.finishDish('ai-123', name: 'Chicken Inasal');
    expect(CookingProgress.cookedDishes.single.name, 'Chicken Inasal');
    expect(CookingProgress.badges.firstWhere((b) => b.label == 'Web Explorer').earned, isTrue);
  });

  test('Laguna, merienda and ulam badges', () {
    for (final id in ['34', '35', '36']) {
      CookingProgress.finishDish(id);
    }
    final earned = {for (final b in CookingProgress.badges) if (b.earned) b.label};
    expect(earned, containsAll(['Taste of Laguna', 'Merienda Time']));
    expect(earned, isNot(contains('Ulam Master')));
  });

  testWidgets('profile buttons open their sheets', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: Scaffold(
          body: ProfileScreen(onBack: () {}, onLogout: () {}, savedCount: 2),
        ),
      ),
    );
    await _settle(tester);

    // No settings button in the header; Preferences is just further down the page
    expect(find.bySemanticsLabel('Settings'), findsNothing);
    await tester.ensureVisible(find.text('Timer Notifications'));
    await _settle(tester);
    expect(find.text('Timer Notifications').hitTestable(), findsOneWidget);

    await tester.ensureVisible(find.text('Help & FAQ'));
    await _settle(tester);
    await tester.tap(find.text('Help & FAQ'));
    await _settle(tester);
    expect(find.text('How do I talk to KusinAI?'), findsOneWidget);
    Navigator.of(tester.element(find.text('How do I talk to KusinAI?'))).pop();
    await _settle(tester);

    // No achievement badges grid on the profile; the dish badges are there instead
    expect(find.text('Sabaw Lover'), findsNothing);
    expect(find.text("Dishes you've cooked"), findsOneWidget);
  });

  testWidgets('the camera badge opens the profile photo options', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: Scaffold(body: ProfileScreen(onBack: () {}, onLogout: () {}, savedCount: 0))));
    await _settle(tester);

    await tester.tap(find.bySemanticsLabel('Upload a photo'));
    await _settle(tester);
    expect(find.text('Profile photo'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Remove photo'), findsNothing); // nothing uploaded yet
    expect(tester.takeException(), isNull);
  });

  testWidgets('the "dish is ready" card shows new badges and a way to them, on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var opened = false;
    const card = DoneCard('Ginataang Kalabasa at Sitaw', badges: [
      (icon: '🍽️', label: 'Ginataang Kalabasa at Sitaw'),
      (icon: '🍳', label: 'First Cook'),
      (icon: '🌐', label: 'Web Explorer'),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: ReplyCard(card: card, timer: const TimerView(), lang: Lang.en, onPick: (_) {}, onSeeBadges: () => opened = true),
        ),
      ),
    ));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('NEW BADGES'), findsOneWidget);
    expect(find.text('🌐 Web Explorer'), findsOneWidget);
    await tester.tap(find.text('See my badges'));
    expect(opened, isTrue);
  });
}
