// ignore_for_file: use_build_context_synchronously
// Taps every button on each main screen (one at a time, on a fresh screen) and reports any that throw.
//   flutter test tool/tap_audit_test.dart

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/screens/home_screen.dart';
import 'package:kusinai/screens/profile_screen.dart';
import 'package:kusinai/screens/recipe_detail_screen.dart';
import 'package:kusinai/screens/saved_recipes_screen.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/widgets/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont() async {
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadFont);

  final screens = <String, Widget Function()>{
    'home': () => HomeScreen(onRecipeSelect: (_) {}, onNavigate: (_) {}, savedIds: const ['1'], onToggleSave: (_) {}),
    'detail': () => RecipeDetailScreen(recipe: recipes.firstWhere((r) => r.name == 'Sisig'), onBack: () {}, onStartCooking: (_) {}, isSaved: false, onToggleSave: (_) {}),
    'saved': () => SavedRecipesScreen(onBack: () {}, savedIds: const ['1', '2'], onToggleSave: (_) {}, onRecipeSelect: (_) {}),
    'profile': () => ProfileScreen(onBack: () {}, onLogout: () {}, savedCount: 2),
  };

  for (final MapEntry(key: name, value: build) in screens.entries) {
    testWidgets('tap every button on $name', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await Prefs.load();
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      Future<void> fresh() async {
        await tester.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: Scaffold(body: build())));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await fresh();
      final count = find.byType(Tap).evaluate().length;
      final failures = <String>[];
      for (var i = 0; i < count; i++) {
        await fresh();
        final taps = find.byType(Tap);
        if (i >= taps.evaluate().length) break;
        final target = taps.at(i);
        final label = (tester.widget<Tap>(target).label ?? '#$i');
        try {
          await tester.ensureVisible(target);
          await tester.pump();
          await tester.tap(target, warnIfMissed: false);
          for (var k = 0; k < 8; k++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        } catch (e) {
          failures.add('$label: $e');
        }
        final err = tester.takeException();
        if (err != null) failures.add('$label: $err');
      }
      // ignore: avoid_print
      print('$name: tapped $count buttons, ${failures.length} problems${failures.isEmpty ? '' : '\n  ${failures.join('\n  ')}'}');
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });
  }
}
