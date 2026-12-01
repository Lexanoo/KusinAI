// Ingredient photos and alternatives on the recipe page open the close-up sheet.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/data/models.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/screens/recipe_detail_screen.dart';
import 'package:kusinai/widgets/ingredient_sheet.dart';
import 'package:kusinai/widgets/skeleton.dart';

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

  test('alternatives only get a photo the app really has', () {
    expect(alternativeImage('Pork belly'), 'assets/recipes/pork-belly.jpg');
    expect(alternativeImage('Salt and soy sauce'), 'assets/recipes/salt.jpg');
    // Their own photos
    expect(alternativeImage('Spinach'), 'assets/recipes/alt-spinach.jpg');
    expect(alternativeImage('Apple cider vinegar'), 'assets/recipes/alt-apple-cider-vinegar.jpg');
    // No real photo yet: the icon, not a guess
    expect(alternativeImage('Sinigang mix'), isNull);
    expect(alternativeImage('Fresh milk'), isNull);
  });

  testWidgets("an admin's own substitute photo is kept when saved and shown instead of the automatic one", (tester) async {
    const ing = Ingredient(id: 'i1', name: 'Calamansi', amount: '6 pieces', image: 'assets/recipes/calamansi.jpg', alternative: 'Lemon', alternativeImage: 'assets/recipes/alt-lime.jpg');
    final back = Ingredient.fromJson(ing.toJson());
    expect(back.alternativeImage, 'assets/recipes/alt-lime.jpg');
    expect(Ingredient.fromJson(const Ingredient(id: 'i1', name: 'x', amount: '1', image: '').toJson()).alternativeImage, isNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => showIngredientSheet(context, ing, showAlternative: true), child: const Text('open')))),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    final shown = [for (final w in tester.widgetList<RecipeImage>(find.byType(RecipeImage))) w.image];
    expect(shown, contains('assets/recipes/alt-lime.jpg'));
    expect(shown, isNot(contains(alternativeImage('Lemon'))));
  });

  testWidgets('tapping a photo, then the alternative, flips the close-up', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final adobo = recipes.first; // Chicken pieces → Pork belly

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: Scaffold(
          body: RecipeDetailScreen(recipe: adobo, onBack: () {}, onStartCooking: (_) {}, isSaved: false, onToggleSave: (_) {}),
        ),
      ),
    );
    await _settle(tester);

    final photo = find.bySemanticsLabel('See Chicken pieces up close');
    await tester.ensureVisible(photo);
    await tester.tap(photo);
    await _settle(tester);
    expect(find.text('Ingredient'), findsOneWidget);
    expect(find.text('NO CHICKEN PIECES? USE'), findsOneWidget);

    await tester.tap(find.text('NO CHICKEN PIECES? USE'));
    await _settle(tester);
    expect(find.text('🤖 AI Alternative'), findsWidgets);
    expect(find.text('ORIGINAL'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the alternative text opens the sheet on the alternative', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final adobo = recipes.first;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: Scaffold(
          body: RecipeDetailScreen(recipe: adobo, onBack: () {}, onStartCooking: (_) {}, isSaved: false, onToggleSave: (_) {}),
        ),
      ),
    );
    await _settle(tester);

    final alt = find.bySemanticsLabel('See alternative: Pork belly');
    await tester.ensureVisible(alt);
    await tester.tap(alt);
    await _settle(tester);
    expect(find.text('ORIGINAL'), findsOneWidget);
    expect(find.textContaining('Use instead of chicken pieces'), findsOneWidget);
  });
}
