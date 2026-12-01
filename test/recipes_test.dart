// The recipe collection: photos, categories, and asking for each dish by voice.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/data/recipe_data_fil.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/widgets/ingredient_sheet.dart';

void main() {
  test('every dish and ingredient photo is in the app', () {
    for (final r in recipes) {
      // A dish with no photo yet shows a placeholder; a path that's set must exist
      if (r.image.isNotEmpty) expect(File(r.image).existsSync(), isTrue, reason: r.image);
      for (final i in r.ingredients) {
        // No photo yet (e.g. cooking oil) shows an icon; a path that's set must exist
        if (i.image.isEmpty) continue;
        expect(File(i.image).existsSync(), isTrue, reason: '${r.name}: ${i.image}');
      }
    }
  });

  test('alternatives show a photo, except the few with no real photo yet', () {
    for (final path in alternativeImages.values) {
      expect(File(path).existsSync(), isTrue, reason: path);
    }
    // No honest photo found for these yet; they show the ⇄ icon instead
    const noPhoto = {'Sinigang mix', 'Sinigang mix powder', 'Pork hock (pata)', 'Ground chicken', 'Fresh milk', 'Fresh whole milk', 'Desiccated coconut'};
    for (final r in recipes) {
      for (final i in r.ingredients) {
        final alt = i.alternative;
        if (alt == null || noPhoto.contains(alt)) continue;
        expect(alternativeImage(alt), isNotNull, reason: '${r.name}: $alt');
      }
    }
  });

  test('every built-in dish has a matching Tagalog version: same steps, tips and ingredients', () {
    for (final r in builtInRecipes) {
      final fil = recipesFil[r.id];
      expect(fil, isNotNull, reason: r.name);
      expect(fil!.steps.length, r.steps.length, reason: '${r.name} steps');
      expect(fil.tips.length, r.tips.length, reason: '${r.name} tips');
      expect(fil.ingredients.keys.toSet(), {for (final i in r.ingredients) i.id}, reason: '${r.name} ingredients');
    }
    expect({for (final r in builtInRecipes) r.id}.length, builtInRecipes.length, reason: 'ids are unique');
  });

  test('every category has at least one dish', () {
    for (final c in categories.where((c) => c.id != 'all')) {
      expect(recipes.where((r) => r.category.toLowerCase() == c.id), isNotEmpty, reason: c.name);
    }
  });

  test('saying a dish name opens that recipe, in English and Tagalog', () {
    final asks = {
      "let's cook sisig": 'Sisig',
      'gusto kong magluto ng pinakbet': 'Pinakbet',
      'chicken adobo please': 'Chicken Adobo',
      'sinigang na baboy': 'Sinigang na Baboy',
      "let's make bulalo": 'Bulalo',
      'la paz batchoy': 'La Paz Batchoy',
      'magluto tayo ng tinola': 'Tinolang Manok',
      'laing': 'Laing',
    };
    for (final MapEntry(key: said, value: dish) in asks.entries) {
      for (final lang in Lang.values) {
        final result = respond(said, const CookingState.start(null), const TimerView(), lang);
        final card = result.reply.card;
        expect(card, isA<RecipeCard>(), reason: '"$said" (${lang.name})');
        expect((card! as RecipeCard).name, dish, reason: '"$said" (${lang.name})');
      }
    }
  });

  test('common words don\'t accidentally pick a new dish', () {
    for (final said in ['halos tapos na', 'ano ang pangalan mo', "I'm satisfied", 'flying fish']) {
      final card = respond(said, const CookingState.start(null), const TimerView(), Lang.fil).reply.card;
      expect(card is RecipeCard ? card.name : null, isNot('Laing'), reason: said);
    }
  });
}
