// Cloud / AI recipes, the admin's overlay of the built-in list, "what can I cook", and camera frames.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kusinai/data/models.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/data/recipe_store.dart';
import 'package:kusinai/logic/ai_recipes.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/kitchen_camera.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/logic/pantry.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _gemini({bool filipino = true, int stepsFil = 3}) => {
      'isFilipinoDish': filipino,
      'closestFilipinoDish': filipino ? '' : 'Pancit Canton',
      'name': 'Chicken Inasal',
      'tagalog': 'Inasal na Manok',
      'description': 'Bacolod grilled chicken.',
      'category': 'Dinner',
      'difficulty': 'Intermediate',
      'prepTime': 20,
      'cookTime': 40,
      'servings': 4,
      'region': 'Bacolod, Negros Occidental',
      'island': 'Visayas',
      'ingredients': [
        {'name': 'Chicken leg quarters', 'amount': '1 kg', 'name_fil': 'Hita ng manok', 'amount_fil': '1 kilo'},
        {'name': 'Garlic', 'amount': '1 head', 'alternative': 'Garlic powder', 'name_fil': 'Bawang', 'amount_fil': '1 ulo'},
      ],
      'steps': ['Marinate the chicken for 2 hours.', 'Grill for 20 minutes per side, until the juices run clear.', 'Baste with annatto oil and serve.'],
      'steps_fil': [for (var i = 0; i < stepsFil; i++) 'Hakbang ${i + 1}'],
      'tips': ['Use charcoal.'],
      'tips_fil': ['Gumamit ng uling.'],
      'tags': ['Ilonggo', 'Grilled'],
      'aliases': ['Inasal', 'chicken inasal bacolod'],
      'nutrition': {'kcal': 430, 'protein': 36, 'carbs': 4, 'fat': 30},
    };

void main() {
  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    RecipeStore.load('test@kusinai.app');
  });

  test('a recipe survives the trip to JSON and back', () {
    final r = recipeFromGemini(_gemini());
    final back = Recipe.fromJson(r.toJson());
    expect(back.name, r.name);
    expect(back.source, RecipeSource.ai);
    expect(back.ingredients.map((i) => i.name), r.ingredients.map((i) => i.name));
    expect(back.ingredients[1].alternative, 'Garlic powder');
    expect(back.steps, r.steps);
    expect(back.nutrition, r.nutrition);
    expect(back.fil?.steps, r.fil?.steps);
    expect(back.fil?.ingredients['i2']?.name, 'Bawang');
  });

  test("Gemini's recipe becomes an AI recipe, with the app's own ingredient photos", () {
    final r = recipeFromGemini(_gemini());
    expect(r.isAi, isTrue);
    expect(r.id, startsWith('ai-'));
    expect(r.image, isEmpty);
    expect(r.ingredients[1].image, isNotEmpty, reason: 'garlic has a photo in the app');
    expect(r.aliases, contains('inasal'));
    expect(nutritionOf(r)?.kcal, 430);
    // Filipino steps are read in Filipino mode
    expect(stepText(r, 0, Lang.fil), 'Hakbang 1');
    expect(stepText(r, 0, Lang.en), startsWith('Marinate'));
  });

  test('a Filipino version that does not line up with the steps is dropped', () {
    final r = recipeFromGemini(_gemini(stepsFil: 2));
    expect(r.fil, isNull);
    expect(stepText(r, 0, Lang.fil), startsWith('Marinate'));
  });

  test('a non-Filipino dish is refused, with a Filipino one offered instead', () {
    expect(
      () => recipeFromGemini(_gemini(filipino: false)),
      throwsA(isA<AiRecipeError>().having((e) => e.suggestion, 'suggestion', 'Pancit Canton')),
    );
  });

  test("the cloud overlays the built-in list: admin edits, removals, and the cook's AI recipes", () {
    final adobo = builtInRecipes.first;
    final edited = Recipe.fromJson({...adobo.toJson(), 'name': 'Chicken Adobo (Lola style)', 'source': 'official'});
    final added = Recipe.fromJson({...recipeFromGemini(_gemini()).toJson(), 'id': 'c-1', 'source': 'official'});
    RecipeStore.setCloud([edited, added], {builtInRecipes[1].id});
    RecipeStore.keep(recipeFromGemini(_gemini()));

    expect(recipes.first.name, 'Chicken Adobo (Lola style)');
    expect(recipes.any((r) => r.id == builtInRecipes[1].id), isFalse, reason: 'removed by an admin');
    expect(recipes.where((r) => r.id == 'c-1'), hasLength(1));
    expect(recipes.last.isAi, isTrue);
    expect(recipes.length, builtInRecipes.length - 1 + 1 + 1);
    // Voice still finds the edited built-in by its usual names
    final card = respond('adobo', const CookingState.start(null), const TimerView(), Lang.en).reply.card;
    expect((card! as RecipeCard).name, 'Chicken Adobo (Lola style)');

    RecipeStore.setCloud(const [], const {});
    expect(recipes.first.name, adobo.name);
  });

  test('the AI recipe list is per account', () {
    RecipeStore.keep(recipeFromGemini(_gemini()));
    expect(RecipeStore.mine, hasLength(1));
    RecipeStore.load('someone-else@kusinai.app');
    expect(RecipeStore.mine, isEmpty);
    RecipeStore.load('test@kusinai.app');
    expect(RecipeStore.mine, hasLength(1));
  });

  test('"what can I cook" ranks recipes by what the cook has', () {
    expect(looksLikePantry('manok, gata, sili'), isTrue);
    expect(looksLikePantry('may manok at gata ako'), isTrue);
    expect(looksLikePantry('sinigang'), isFalse);
    final found = recipesWith(pantryTerms('pork, coconut milk, chili'));
    expect(found, isNotEmpty);
    expect(found.first.recipe.name, anyOf('Bicol Express', 'Laing'));
    expect(found.first.uses.length, greaterThanOrEqualTo(2));
    // Staples are assumed, not listed as missing
    expect(found.first.missing.map((m) => m.toLowerCase()), isNot(contains('garlic')));
  });

  test('camera frames (Android NV21 and iPhone BGRA) become upright JPEGs', () {
    const w = 64, h = 48;
    final nv21 = Uint8List(w * h * 3 ~/ 2)..fillRange(0, w * h, 200)..fillRange(w * h, w * h * 3 ~/ 2, 128);
    final a = frameToJpeg((bytes: nv21, width: w, height: h, stride: w, bgra: false, rotation: 90), maxSide: 32)!;
    final decoded = img.decodeJpg(a)!;
    expect((decoded.width, decoded.height), (24, 32), reason: 'rotated to portrait and scaled down');
    expect(decoded.getPixel(5, 5).r, closeTo(200, 6), reason: 'grey stays grey');

    final bgra = Uint8List(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      bgra.setAll(i * 4, [0, 0, 255, 255]); // red
    }
    final b = img.decodeJpg(frameToJpeg((bytes: bgra, width: w, height: h, stride: w * 4, bgra: true, rotation: 0))!)!;
    expect(b.getPixel(3, 3).r, greaterThan(200));
    expect(b.getPixel(3, 3).b, lessThan(60));
  });
}
