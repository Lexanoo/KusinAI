// A photo an admin uploads for an ingredient (or a substitute) is used for that ingredient in every recipe.

import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/models.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/data/recipe_store.dart';

const _garlicUrl = 'https://example.com/garlic.jpg';
const _lemonUrl = 'https://example.com/lemon.jpg';

Recipe _withIngredients(Recipe r, List<Ingredient> ings) => r.copyWith(id: 'cloud-1', source: RecipeSource.official, ingredients: ings);

void main() {
  test('ingredient keys match the same ingredient however it is written', () {
    expect(RecipeStore.ingredientKey('Garlic'), 'garlic');
    expect(RecipeStore.ingredientKey('garlic (bawang)'), 'garlic');
    expect(RecipeStore.ingredientKey('Garlic, minced'), 'garlic');
    expect(RecipeStore.ingredientKey('Garlic cloves'), isNot('garlic'));
  });

  test("an admin's uploaded ingredient and substitute photos are used in other recipes", () {
    final official = _withIngredients(builtInRecipes.first, const [
      Ingredient(id: 'i1', name: 'Garlic cloves, minced', amount: '8', image: _garlicUrl),
      Ingredient(id: 'i2', name: 'Calamansi', amount: '6', image: 'assets/recipes/calamansi.jpg', alternative: 'Lemon', alternativeImage: _lemonUrl),
    ]);
    final shared = RecipeStore.sharePhotos([...builtInRecipes, official], [official]);
    Ingredient ing(String recipe, String name) => shared.firstWhere((r) => r.name == recipe && r.id != 'cloud-1').ingredients.firstWhere((i) => i.name == name);

    // Every "Garlic cloves" in the built-in recipes now shows the uploaded photo
    expect(ing('Chicken Adobo', 'Garlic cloves').image, _garlicUrl);
    expect(ing('Tapsilog', 'Garlic cloves').image, _garlicUrl);
    // ...but not a differently named ingredient
    expect(ing('Laing', 'Garlic').image, 'assets/recipes/garlic.jpg');
    // The substitute's uploaded photo is used wherever "Lemon" is the substitute
    expect(ing('Tapsilog', 'Calamansi juice').alternativeImage, _lemonUrl);
  });

  test("a recipe's own uploaded photo wins over a shared one", () {
    const own = 'https://example.com/my-garlic.jpg';
    final a = _withIngredients(builtInRecipes.first, const [Ingredient(id: 'i1', name: 'Garlic cloves', amount: '8', image: _garlicUrl)]);
    final b = _withIngredients(builtInRecipes[1], const [Ingredient(id: 'i1', name: 'Garlic cloves', amount: '4', image: own)]).copyWith(id: 'cloud-2');
    final shared = RecipeStore.sharePhotos([a, b], [a, b]);
    expect(shared[0].ingredients.single.image, _garlicUrl);
    expect(shared[1].ingredients.single.image, own);
  });

  test('an ingredient with no photo gets the photo of the ingredient with the same name', () {
    final r = _withIngredients(builtInRecipes.first, const [
      Ingredient(id: 'i1', name: 'Garlic cloves, minced', amount: '4', image: ''),
      Ingredient(id: 'i2', name: 'Pork shoulder, cubed', amount: '1 kg', image: ''),
      Ingredient(id: 'i3', name: 'Cooking oil', amount: '2 tbsp', image: ''),
    ]);
    final ings = RecipeStore.sharePhotos([r], const []).single.ingredients;
    expect(ings[0].image, 'assets/recipes/garlic.jpg');
    expect(ings[1].image, 'assets/recipes/alt-pork-shoulder.jpg');
    expect(ings[2].image, '', reason: 'no photo of cooking oil: an icon, not a guess');
  });
}
