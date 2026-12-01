// The one recipe list the whole app reads (`recipes`): the built-in recipes, overlaid with the
// cloud's (recipes an admin added or edited, and built-in ones an admin removed), plus the cook's own
// AI recipes. The cloud's list and the cook's AI recipes are cached on the phone, so they work offline.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../logic/lang.dart';
import 'models.dart';
import 'recipe_data.dart';
import 'recipe_data_fil.dart';

abstract final class RecipeStore {
  static const _cloudKey = 'kusinai-cloud-recipes';
  static String _mineKey(String account) => 'kusinai-ai-recipes-$account';

  /// Bumps whenever the list changes, so screens can rebuild.
  static final changes = ValueNotifier<int>(0);

  static List<Recipe> _official = const [];
  static Set<String> _hidden = const {};
  static List<Recipe> _mine = const [];
  static String _account = 'guest';
  static List<Recipe>? _all;

  /// Every recipe this cook can see: built-in and official first, then their AI recipes.
  static List<Recipe> get all => _all ??= _build();

  static List<Recipe> _build() {
    final edits = {for (final r in _official) r.id: r};
    final out = [
      for (final r in builtInRecipes)
        if (!_hidden.contains(r.id)) edits.remove(r.id) ?? r,
      ...edits.values,
    ];
    final taken = {for (final r in out) r.id};
    final every = [...out, for (final r in _mine) if (!taken.contains(r.id)) r];
    return List.unmodifiable(sharePhotos(every, _official));
  }

  /// Photos an admin uploaded for an ingredient or a substitute, used for that same ingredient in
  /// every other recipe too: an admin's own photo is more accurate than the built-in stock one.
  /// A recipe's own uploaded photo always wins over a shared one. An ingredient with no photo at all
  /// gets the app's photo of the ingredient with the same name (photoForIngredient).
  @visibleForTesting
  static List<Recipe> sharePhotos(List<Recipe> every, List<Recipe> official) {
    final uploaded = <String, String>{};
    for (final r in official) {
      for (final i in r.ingredients) {
        if (_isUpload(i.image)) uploaded[ingredientKey(i.name)] = i.image;
        final alt = i.alternative, altImage = i.alternativeImage;
        if (alt != null && altImage != null && _isUpload(altImage)) uploaded[ingredientKey(alt)] = altImage;
      }
    }
    uploaded.remove('');
    if (uploaded.isEmpty && !every.any((r) => r.ingredients.any((i) => i.image.isEmpty))) return every;
    return [
      for (final r in every)
        r.copyWith(ingredients: [
          for (final i in r.ingredients)
            i.copyWith(
              image: _isUpload(i.image) ? null : uploaded[ingredientKey(i.name)] ?? (i.image.isEmpty ? _sameName(i.name) : null),
              alternativeImage: i.alternative == null || _isUpload(i.alternativeImage ?? '') ? null : uploaded[ingredientKey(i.alternative!)],
            ),
        ]),
    ];
  }

  static bool _isUpload(String image) => image.startsWith('http');

  static String? _sameName(String name) => switch (photoForIngredient(name)) { '' => null, final photo => photo };

  /// The same ingredient, however it's written: "Garlic", "garlic (bawang)" and "Garlic, minced" match;
  /// "Garlic cloves" doesn't (a wrong photo is worse than none).
  static String ingredientKey(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'\(.*?\)'), ' ').split(',').first.replaceAll(RegExp(r'[^a-z ]'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');

  static void _changed() {
    _all = null;
    changes.value++;
  }

  static Recipe? byId(String id) => all.where((r) => r.id == id).firstOrNull;

  /// The cook's AI recipes (kept privately or waiting for review).
  static List<Recipe> get mine => _mine;

  /// Built-in recipes an admin removed.
  static Set<String> get hidden => _hidden;

  /// Loads the cached cloud recipes and [account]'s AI recipes (call after Prefs load and on sign-in).
  static void load(String account) {
    _account = account;
    _official = _decode(Prefs.string(_cloudKey));
    _hidden = {for (final id in (_tryJson(Prefs.string('$_cloudKey-hidden')) as List? ?? const [])) '$id'};
    _mine = _decode(Prefs.string(_mineKey(account)));
    _changed();
  }

  /// The cloud's recipes, freshly downloaded: official ones, and built-in ids that are removed.
  static void setCloud(List<Recipe> official, Set<String> hidden) {
    _official = official;
    _hidden = hidden;
    Prefs.setString(_cloudKey, jsonEncode([for (final r in official) r.toJson()]));
    Prefs.setString('$_cloudKey-hidden', jsonEncode(hidden.toList()));
    _changed();
  }

  /// The cook's AI recipes from the cloud (merged with the ones only this phone has).
  static void setMine(List<Recipe> fromCloud) {
    final ids = {for (final r in fromCloud) r.id};
    _saveMine([...fromCloud, for (final r in _mine) if (!ids.contains(r.id)) r]);
  }

  /// Keeps an AI recipe for this cook (or updates it).
  static void keep(Recipe r) => _saveMine([for (final m in _mine) if (m.id != r.id) m, r]);

  static void forget(String id) => _saveMine([for (final m in _mine) if (m.id != id) m]);

  /// An admin approved or edited a recipe: show it as official right away.
  static void putOfficial(Recipe r) {
    _official = [for (final o in _official) if (o.id != r.id) o, r];
    _hidden = {..._hidden}..remove(r.id);
    _mine = [for (final m in _mine) if (m.id != r.id) m];
    setCloud(_official, _hidden);
    _saveMine(_mine);
  }

  /// An admin removed a recipe (a built-in one is hidden; a cloud one is deleted).
  static void removeOfficial(String id) {
    _official = [for (final o in _official) if (o.id != id) o];
    if (builtInRecipes.any((r) => r.id == id)) _hidden = {..._hidden, id};
    setCloud(_official, _hidden);
  }

  static void _saveMine(List<Recipe> list) {
    _mine = list;
    Prefs.setString(_mineKey(_account), jsonEncode([for (final r in list) r.toJson()]));
    _changed();
  }

  static Object? _tryJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static List<Recipe> _decode(String? raw) {
    final list = _tryJson(raw);
    if (list is! List) return const [];
    return [
      for (final j in list)
        if (j is Map) Recipe.fromJson(Map<String, dynamic>.from(j)),
    ];
  }
}

/// The recipe's Filipino version: its own (cloud and AI recipes), else the built-in translation.
RecipeFil? filFor(Recipe r) => r.fil ?? (r.source == RecipeSource.builtIn ? recipesFil[r.id] : null);

/// The names a cook might say for the recipe.
List<String> aliasesFor(Recipe r) => [
      ...?recipeAliases[r.id],
      r.name,
      if (r.tagalog != null) r.tagalog!,
      ...r.aliases,
    ];

/// Estimated nutrition per serving, or null when unknown.
Nutrition? nutritionOf(Recipe r) => r.nutrition ?? (r.source == RecipeSource.builtIn ? recipeNutrition[r.id] : null);

/// A number that stays the same for a recipe id ("12" → 12; cloud ids are hashed).
int stableNumber(String id) => int.tryParse(id) ?? id.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3fffffff);
