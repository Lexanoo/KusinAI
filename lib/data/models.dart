// Recipes come from three places: built into the app, published by an admin in the cloud, or written
// by Gemini on request. All of them share these classes, and cloud / AI recipes travel as JSON.

class Ingredient {
  const Ingredient({required this.id, required this.name, required this.amount, required this.image, this.alternative, this.alternativeImage});

  final String id;
  final String name;
  final String amount;

  /// Asset path or https URL of the photo; empty when there is none (an icon is shown instead).
  final String image;
  final String? alternative;

  /// A photo an admin chose for the [alternative]; null uses the automatic one for its name.
  final String? alternativeImage;

  Ingredient copyWith({String? image, String? alternativeImage}) => Ingredient(
        id: id,
        name: name,
        amount: amount,
        image: image ?? this.image,
        alternative: alternative,
        alternativeImage: alternativeImage ?? this.alternativeImage,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'amount': amount,
        'image': image,
        if (alternative != null) 'alternative': alternative,
        if (alternativeImage != null) 'alternativeImage': alternativeImage,
      };

  factory Ingredient.fromJson(Map<String, dynamic> j) => Ingredient(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        amount: '${j['amount'] ?? ''}',
        image: '${j['image'] ?? ''}',
        alternative: _nonEmpty(j['alternative']),
        alternativeImage: _nonEmpty(j['alternativeImage']),
      );
}

/// Estimated nutrition per serving.
typedef Nutrition = ({int kcal, int protein, int carbs, int fat});

/// Where a recipe came from.
enum RecipeSource {
  /// Shipped inside the app.
  builtIn,

  /// Published (or edited) by an admin: reviewed by a person.
  official,

  /// Written by Gemini and not reviewed yet. Only the cook who asked for it sees it, until an admin
  /// approves it.
  ai,
}

/// Where an AI recipe is in review: kept privately, or sent to the admins.
enum ReviewStatus { private, pending }

class Recipe {
  const Recipe({
    required this.id,
    required this.name,
    this.tagalog,
    required this.image,
    required this.category,
    required this.difficulty,
    required this.prepTime,
    required this.cookTime,
    required this.servings,
    required this.description,
    required this.ingredients,
    required this.steps,
    required this.tips,
    required this.tags,
    required this.region,
    required this.island,
    this.source = RecipeSource.builtIn,
    this.review = ReviewStatus.private,
    this.nutrition,
    this.fil,
    this.aliases = const [],
  });

  final String id;
  final String name;
  final String? tagalog;

  /// Asset path or https URL; empty when there is no photo yet.
  final String image;
  final String category;

  /// "Beginner", "Intermediate" or "Advanced".
  final String difficulty;
  final int prepTime;
  final int cookTime;
  final int servings;
  final String description;
  final List<Ingredient> ingredients;
  final List<String> steps;
  final List<String> tips;
  final List<String> tags;

  /// Where the dish comes from, e.g. "Pampanga" or "Nationwide".
  final String region;

  /// "Luzon", "Visayas" or "Mindanao".
  final String island;

  final RecipeSource source;

  /// For [RecipeSource.ai] recipes: kept privately, or waiting for an admin.
  final ReviewStatus review;

  /// For cloud and AI recipes (built-in ones are in recipeNutrition).
  final Nutrition? nutrition;

  /// The Filipino version of the steps, tips and ingredients (built-in ones are in recipesFil).
  final RecipeFil? fil;

  /// Extra spoken names (built-in ones are in recipeAliases).
  final List<String> aliases;

  int get totalMinutes => prepTime + cookTime;

  bool get isAi => source == RecipeSource.ai;

  Recipe copyWith({String? id, String? image, RecipeSource? source, ReviewStatus? review, List<Ingredient>? ingredients}) => Recipe(
        id: id ?? this.id,
        name: name,
        tagalog: tagalog,
        image: image ?? this.image,
        category: category,
        difficulty: difficulty,
        prepTime: prepTime,
        cookTime: cookTime,
        servings: servings,
        description: description,
        ingredients: ingredients ?? this.ingredients,
        steps: steps,
        tips: tips,
        tags: tags,
        region: region,
        island: island,
        source: source ?? this.source,
        review: review ?? this.review,
        nutrition: nutrition,
        fil: fil,
        aliases: aliases,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        if (tagalog != null) 'tagalog': tagalog,
        'image': image,
        'category': category,
        'difficulty': difficulty,
        'prepTime': prepTime,
        'cookTime': cookTime,
        'servings': servings,
        'description': description,
        'ingredients': [for (final i in ingredients) i.toJson()],
        'steps': steps,
        'tips': tips,
        'tags': tags,
        'region': region,
        'island': island,
        'source': source.name,
        'review': review.name,
        if (nutrition case final n?) 'nutrition': {'kcal': n.kcal, 'protein': n.protein, 'carbs': n.carbs, 'fat': n.fat},
        if (fil case final f?) 'fil': f.toJson(),
        if (aliases.isNotEmpty) 'aliases': aliases,
      };

  factory Recipe.fromJson(Map<String, dynamic> j) {
    final n = j['nutrition'];
    return Recipe(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      tagalog: _nonEmpty(j['tagalog']),
      image: '${j['image'] ?? ''}',
      category: '${j['category'] ?? 'Lunch'}',
      difficulty: '${j['difficulty'] ?? 'Beginner'}',
      prepTime: _int(j['prepTime']),
      cookTime: _int(j['cookTime']),
      servings: _int(j['servings'], 4).clamp(1, 50),
      description: '${j['description'] ?? ''}',
      ingredients: [for (final i in (j['ingredients'] as List? ?? const [])) Ingredient.fromJson(Map<String, dynamic>.from(i as Map))],
      steps: _strings(j['steps']),
      tips: _strings(j['tips']),
      tags: _strings(j['tags']),
      region: '${j['region'] ?? 'Nationwide'}',
      island: '${j['island'] ?? 'Luzon'}',
      source: RecipeSource.values.asNameMap()[j['source']] ?? RecipeSource.official,
      review: ReviewStatus.values.asNameMap()[j['review']] ?? ReviewStatus.private,
      nutrition: n is Map ? (kcal: _int(n['kcal']), protein: _int(n['protein']), carbs: _int(n['carbs']), fat: _int(n['fat'])) : null,
      fil: j['fil'] is Map ? RecipeFil.fromJson(Map<String, dynamic>.from(j['fil'] as Map)) : null,
      aliases: _strings(j['aliases']),
    );
  }
}

String? _nonEmpty(Object? v) => v == null || '$v'.trim().isEmpty ? null : '$v';

int _int(Object? v, [int fallback = 0]) => switch (v) { final num n => n.round(), final String s => int.tryParse(s) ?? fallback, _ => fallback };

List<String> _strings(Object? v) => [for (final s in (v as List? ?? const [])) if ('$s'.trim().isNotEmpty) '$s'];

/// A cook time for display: 45 → "45 mins", 60 → "1 hr", 90 → "1 hr 30 mins", 150 → "2 hrs 30 mins".
String formatCookTime(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  final mins = '$m min${m == 1 ? '' : 's'}';
  if (h == 0) return mins;
  final hrs = '$h hr${h == 1 ? '' : 's'}';
  return m == 0 ? hrs : '$hrs $mins';
}

class Category {
  const Category({required this.id, required this.name, required this.emoji});

  final String id;
  final String name;
  final String emoji;
}

class IngredientFil {
  const IngredientFil({required this.name, required this.amount, this.say, this.alternative});

  final String name;
  final String amount;

  /// How she says it in a list, when "`<amount>` ng `<name>`" does not sound natural.
  final String? say;
  final String? alternative;

  Map<String, Object?> toJson() => {'name': name, 'amount': amount, if (say != null) 'say': say, if (alternative != null) 'alternative': alternative};

  factory IngredientFil.fromJson(Map<String, dynamic> j) =>
      IngredientFil(name: '${j['name'] ?? ''}', amount: '${j['amount'] ?? ''}', say: _nonEmpty(j['say']), alternative: _nonEmpty(j['alternative']));
}

class RecipeFil {
  const RecipeFil({required this.ingredients, required this.steps, required this.tips});

  /// By ingredient id.
  final Map<String, IngredientFil> ingredients;
  final List<String> steps;
  final List<String> tips;

  Map<String, Object?> toJson() => {
        'ingredients': {for (final MapEntry(:key, :value) in ingredients.entries) key: value.toJson()},
        'steps': steps,
        'tips': tips,
      };

  factory RecipeFil.fromJson(Map<String, dynamic> j) => RecipeFil(
        ingredients: {
          for (final MapEntry(:key, :value) in (j['ingredients'] as Map? ?? const {}).entries) '$key': IngredientFil.fromJson(Map<String, dynamic>.from(value as Map)),
        },
        steps: _strings(j['steps']),
        tips: _strings(j['tips']),
      );
}
