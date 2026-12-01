// Gemini writes recipes: for a Filipino dish the app doesn't have yet (any signed-in cook), or as a
// first draft an admin checks before publishing. The answer is structured JSON in the app's own
// recipe shape, so the recipe page, AI Cooking Mode, timers and the Filipino translation all just work.
// AI recipes are marked as such and stay private until an admin approves them.

import 'dart:convert';
import 'dart:math';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';

/// Override with `--dart-define=GEMINI_TEXT_MODEL=...`.
const _model = String.fromEnvironment('GEMINI_TEXT_MODEL', defaultValue: 'gemini-flash-latest');

/// Gemini is reached through Firebase AI Logic with the cook's sign-in, so they must be signed in,
/// with a verified email (an unverified sign-up could be a made-up address).
bool get aiRecipesAvailable {
  try {
    return Firebase.apps.isNotEmpty && (FirebaseAuth.instance.currentUser?.emailVerified ?? false);
  } catch (_) {
    return false; // Firebase not initialised (e.g. in tests)
  }
}

/// Why a recipe couldn't be written, in words for the cook.
class AiRecipeError implements Exception {
  const AiRecipeError(this.message, {this.suggestion});
  final String message;

  /// For a non-Filipino dish: the closest Filipino dish, to offer instead.
  final String? suggestion;

  @override
  String toString() => message;
}

const _instructions = '''
You write Filipino recipes for KusinAI, a cooking app for home cooks in the Philippines.

ACCURACY AND SAFETY COME FIRST
- Write the dish the way Filipino home cooks actually make it. Use real, commonly available Filipino ingredients and the usual local names.
- Amounts must be realistic for the stated servings. Use units cooks know: cups, tablespoons, teaspoons, grams, kilograms, pieces, cloves, thumbs of ginger.
- Times must be realistic. Every step that needs time says how long AND what to look for ("simmer for 40 minutes, until the pork is tender").
- Cook meat, chicken, seafood and eggs fully, and say how to tell (no pink in chicken, juices run clear, shrimp turns pink and opaque). Mention hot-oil safety when deep-frying.
- If the dish is not Filipino, set isFilipinoDish to false, fill closestFilipinoDish, and keep the other fields minimal.

FORMAT
- 6 to 12 steps. One clear action per step, in plain English, under 45 words.
- steps_fil, tips_fil and every ingredient's name_fil / amount_fil are natural Tagalog or Taglish, the same meaning, the same count and order as the English.
- 2 to 4 tips: practical things a lola would tell you.
- Nutrition is a sensible estimate per serving, without rice.
- aliases: other names people say for the dish, lowercase (including common misspellings).
''';

final _recipeSchema = Schema.object(
  properties: {
    'isFilipinoDish': Schema.boolean(),
    'closestFilipinoDish': Schema.string(description: 'Only for non-Filipino dishes; else empty.'),
    'name': Schema.string(description: 'The usual English or Filipino name, e.g. "Chicken Inasal".'),
    'tagalog': Schema.string(description: 'Tagalog name, e.g. "Inasal na Manok".'),
    'description': Schema.string(description: 'One or two sentences about the dish and where it is from.'),
    'category': Schema.enumString(enumValues: ['Breakfast', 'Lunch', 'Dinner', 'Soup', 'Merienda', 'Dessert']),
    'difficulty': Schema.enumString(enumValues: ['Beginner', 'Intermediate', 'Advanced']),
    'prepTime': Schema.integer(description: 'Minutes'),
    'cookTime': Schema.integer(description: 'Minutes'),
    'servings': Schema.integer(),
    'region': Schema.string(description: 'Province or city it comes from, or "Nationwide".'),
    'island': Schema.enumString(enumValues: ['Luzon', 'Visayas', 'Mindanao']),
    'ingredients': Schema.array(
      items: Schema.object(
        properties: {
          'name': Schema.string(),
          'amount': Schema.string(),
          'alternative': Schema.string(description: 'A common substitute, or empty.'),
          'name_fil': Schema.string(),
          'amount_fil': Schema.string(),
        },
        optionalProperties: ['alternative'],
      ),
    ),
    'steps': Schema.array(items: Schema.string()),
    'steps_fil': Schema.array(items: Schema.string()),
    'tips': Schema.array(items: Schema.string()),
    'tips_fil': Schema.array(items: Schema.string()),
    'tags': Schema.array(items: Schema.string()),
    'aliases': Schema.array(items: Schema.string()),
    'nutrition': Schema.object(properties: {'kcal': Schema.integer(), 'protein': Schema.integer(), 'carbs': Schema.integer(), 'fat': Schema.integer()}),
  },
);

/// Asks Gemini for a recipe for [dish]. [notes] can steer it ("4 servings", "no pork", the admin's
/// own notes). Throws [AiRecipeError].
Future<Recipe> generateRecipe(String dish, {String? notes}) async {
  if (!aiRecipesAvailable) throw const AiRecipeError('Sign in to have KusinAI write new recipes.');
  final model = FirebaseAI.googleAI().generativeModel(
    model: _model,
    systemInstruction: Content.system(_instructions),
    generationConfig: GenerationConfig(responseMimeType: 'application/json', responseSchema: _recipeSchema, temperature: 0.4),
  );
  final prompt = 'Write the recipe for: $dish${notes == null || notes.trim().isEmpty ? '' : '\nNotes: ${notes.trim()}'}';
  final String text;
  try {
    final response = await model.generateContent([Content.text(prompt)]).timeout(const Duration(seconds: 60));
    text = response.text ?? '';
  } catch (e) {
    throw AiRecipeError("KusinAI couldn't reach Gemini. Check your connection and try again. ($e)");
  }
  final Map<String, dynamic> j;
  try {
    j = jsonDecode(text) as Map<String, dynamic>;
  } catch (_) {
    throw const AiRecipeError('KusinAI wrote something that isn\'t a recipe. Try again.');
  }
  return recipeFromGemini(j);
}

/// Turns Gemini's JSON into a recipe (exposed for tests).
Recipe recipeFromGemini(Map<String, dynamic> j) {
  if (j['isFilipinoDish'] == false) {
    final closest = '${j['closestFilipinoDish'] ?? ''}'.trim();
    throw AiRecipeError(
      closest.isEmpty ? 'KusinAI only writes Filipino recipes.' : 'KusinAI only writes Filipino recipes. How about $closest?',
      suggestion: closest.isEmpty ? null : closest,
    );
  }
  List<String> list(String key) => [for (final s in (j[key] as List? ?? const [])) if ('$s'.trim().isNotEmpty) '$s'.trim()];
  final raw = [for (final i in (j['ingredients'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
  final steps = list('steps');
  if (steps.isEmpty || raw.isEmpty) throw const AiRecipeError('The recipe came back incomplete. Try again.');

  final ingredients = [
    for (final (n, i) in raw.indexed)
      Ingredient(
        id: 'i${n + 1}',
        name: '${i['name'] ?? ''}',
        amount: '${i['amount'] ?? ''}',
        image: photoForIngredient('${i['name'] ?? ''}'),
        alternative: '${i['alternative'] ?? ''}'.trim().isEmpty ? null : '${i['alternative']}'.trim(),
      ),
  ];
  final stepsFil = list('steps_fil');
  final tipsFil = list('tips_fil');
  final tips = list('tips');
  final n = j['nutrition'];
  return Recipe(
    id: 'ai-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 20)}',
    name: '${j['name'] ?? ''}'.trim(),
    tagalog: '${j['tagalog'] ?? ''}'.trim().isEmpty ? null : '${j['tagalog']}'.trim(),
    image: '',
    category: '${j['category'] ?? 'Lunch'}',
    difficulty: '${j['difficulty'] ?? 'Beginner'}',
    prepTime: (j['prepTime'] as num?)?.round() ?? 15,
    cookTime: (j['cookTime'] as num?)?.round() ?? 30,
    servings: ((j['servings'] as num?)?.round() ?? 4).clamp(1, 20),
    description: '${j['description'] ?? ''}'.trim(),
    ingredients: ingredients,
    steps: steps,
    tips: tips,
    tags: list('tags').take(4).toList(),
    region: '${j['region'] ?? 'Nationwide'}'.trim(),
    island: '${j['island'] ?? 'Luzon'}',
    source: RecipeSource.ai,
    nutrition: n is Map ? (kcal: (n['kcal'] as num?)?.round() ?? 0, protein: (n['protein'] as num?)?.round() ?? 0, carbs: (n['carbs'] as num?)?.round() ?? 0, fat: (n['fat'] as num?)?.round() ?? 0) : null,
    // The Filipino version only when it lines up with the English, step for step
    fil: stepsFil.length == steps.length
        ? RecipeFil(
            steps: stepsFil,
            tips: tipsFil.length == tips.length ? tipsFil : const [],
            ingredients: {
              for (final (k, i) in raw.indexed)
                if ('${i['name_fil'] ?? ''}'.trim().isNotEmpty) 'i${k + 1}': IngredientFil(name: '${i['name_fil']}'.trim(), amount: '${i['amount_fil'] ?? i['amount'] ?? ''}'.trim()),
            },
          )
        : null,
    aliases: [for (final a in list('aliases')) a.toLowerCase()],
  );
}

