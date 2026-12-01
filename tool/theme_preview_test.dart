// ignore_for_file: use_build_context_synchronously
// Renders the main screens in light and dark mode (build/theme_<screen>.png) for a visual check:
//   flutter test tool/theme_preview_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/models.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/screens/admin_screen.dart';
import 'package:kusinai/screens/home_screen.dart';
import 'package:kusinai/screens/login_screen.dart';
import 'package:kusinai/screens/profile_screen.dart';
import 'package:kusinai/screens/recipe_detail_screen.dart';
import 'package:kusinai/screens/saved_recipes_screen.dart';
import 'package:kusinai/screens/top_charts_screen.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/widgets/bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
  // Icon font (so icons render instead of boxes)
  final lucide = File('${Platform.environment['LOCALAPPDATA']}/Pub/Cache/hosted/pub.dev/lucide_icons_flutter-3.1.25/assets/lucide.ttf');
  if (lucide.existsSync()) {
    await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(Future.value(ByteData.sublistView(lucide.readAsBytesSync())))).load();
  }
}

Widget _phone(Widget screen, Palette p, {bool nav = false}) => SizedBox(
      width: 390,
      height: 844,
      child: Theme(
        data: buildTheme(p),
        child: Builder(
          builder: (context) => Material(
            color: p.bg,
            child: Stack(children: [
              Positioned.fill(child: screen),
              if (nav) Positioned(left: 0, right: 0, bottom: 0, child: BottomNav(active: 'home', onNavigate: (_) {})),
            ]),
          ),
        ),
      ),
    );

void main() {
  setUpAll(_loadFonts);
  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
  });

  final screens = <String, (Widget, bool)>{
    'home': (HomeScreen(onRecipeSelect: (_) {}, onNavigate: (_) {}, savedIds: const ['1'], onToggleSave: (_) {}), true),
    'detail': (RecipeDetailScreen(recipe: recipes.firstWhere((r) => r.name == 'Chicken Adobo'), onBack: () {}, onStartCooking: (_) {}, isSaved: true, onToggleSave: (_) {}), false),
    'charts': (TopChartsScreen(onBack: () {}, savedIds: const ['1'], onToggleSave: (_) {}, onRecipeSelect: (_) {}), false),
    'saved': (SavedRecipesScreen(onBack: () {}, savedIds: const ['1', '2'], onToggleSave: (_) {}, onRecipeSelect: (_) {}), true),
    'profile': (ProfileScreen(onBack: () {}, onLogout: () {}, savedCount: 2), true),
    'login': (LoginScreen(onLogin: () {}), false),
    'admin': (const AdminScreen(), false),
    'editor': (RecipeEditorScreen(recipe: builtInRecipes.first), false),
    'ai_recipe': (
      RecipeDetailScreen(recipe: Recipe.fromJson({...builtInRecipes[3].toJson(), 'id': 'ai-preview', 'image': '', 'source': 'ai'}), onBack: () {}, onStartCooking: (_) {}, isSaved: false, onToggleSave: (_) {}),
      false,
    ),
  };

  for (final MapEntry(key: name, value: (screen, nav)) in screens.entries) {
    testWidgets('render $name', (tester) async {
      tester.view.physicalSize = const Size(390 * 2 + 20, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), padding: EdgeInsets.only(top: 24)),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: Colors.grey,
              child: Row(children: [_phone(screen, Palette.light, nav: nav), const SizedBox(width: 20), _phone(screen, Palette.dark, nav: nav)]),
            ),
          ),
        ),
      ));
      final ctx = key.currentContext!;
      await tester.runAsync(() async {
        for (final r in recipes) {
          await precacheImage(AssetImage(r.image), ctx);
          for (final i in r.ingredients) {
            await precacheImage(AssetImage(i.image), ctx);
          }
        }
      });
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/theme_$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    });
  }
}
