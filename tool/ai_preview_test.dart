// ignore_for_file: use_build_context_synchronously
// Renders AI Cooking mode (assistant, timer picker) and Home's Continue cooking card to build/ai_*.png:
//   flutter test tool/ai_preview_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/cooking_session.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/screens/ai_cooking_screen.dart';
import 'package:kusinai/screens/home_screen.dart';
import 'package:kusinai/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
  final lucide = File('${Platform.environment['LOCALAPPDATA']}/Pub/Cache/hosted/pub.dev/lucide_icons_flutter-3.1.21/assets/lucide.ttf');
  if (lucide.existsSync()) {
    await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(Future.value(ByteData.sublistView(lucide.readAsBytesSync())))).load();
  }
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/ai_$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _precache(WidgetTester tester, GlobalKey key) => tester.runAsync(() async {
      for (final r in recipes) {
        await precacheImage(AssetImage(r.image), key.currentContext!);
      }
    });

Future<void> _wait(WidgetTester tester, int ticks) async {
  for (var i = 0; i < ticks; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(_loadFonts);

  for (final withRecipe in [false, true]) {
    testWidgets('render ai ${withRecipe ? 'recipe' : 'menu'}', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await Prefs.load();
      CookingSession.instance.end();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Palette.light),
          home: Scaffold(backgroundColor: Brand.stage, body: AICookingScreen(recipe: withRecipe ? recipes.first : null, onBack: () {})),
        ),
      ));
      await _precache(tester, key);
      await _wait(tester, 90);
      await _shot(tester, key, withRecipe ? 'assistant_recipe' : 'assistant_menu');
      if (withRecipe) {
        await tester.tap(find.bySemanticsLabel('Set a timer'));
        await _wait(tester, 10);
        await _shot(tester, key, 'timer_picker');
        await tester.tap(find.textContaining('Start ·'));
        await _wait(tester, 40);
        await _shot(tester, key, 'timer_running');
      }
      await tester.pumpWidget(const SizedBox());
      CookingSession.instance.end();
      await _wait(tester, 60);
    });
  }

  testWidgets('render home continue cooking', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    final sisig = recipes.firstWhere((r) => r.name == 'Sisig');
    CookingSession.instance.update(CookingState.start(sisig).copyWith(step: 2, done: [0, 1]));
    CookingSession.instance.startTimer(25 * 60);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Palette.light),
        home: Scaffold(body: HomeScreen(onRecipeSelect: (_) {}, onNavigate: (_) {}, savedIds: const [], onToggleSave: (_) {}, onResumeCooking: () {})),
      ),
    ));
    await _precache(tester, key);
    await _wait(tester, 20);
    await _shot(tester, key, 'home_continue');
    await tester.pumpWidget(const SizedBox());
    CookingSession.instance.end();
    await _wait(tester, 60);
  });
}
