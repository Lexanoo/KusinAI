// "What should I cook now?" — suggestions for the time of day and the weather.

import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/kitchen_context.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/logic/suggestions.dart';

const _soups = {'Sinigang na Baboy', 'Bulalo', 'La Paz Batchoy', 'Tinolang Manok'};

DateTime _at(int hour, [int minute = 0]) => DateTime(2026, 10, 7, hour, minute);

void main() {
  test('a rainy evening suggests soup, and says why', () {
    const rain = Weather(tempC: 25, code: 63, isDay: false, city: 'Davao');
    final picks = suggestDishes(_at(18, 30), rain);
    expect(_soups, contains(picks.first.recipe.name));
    expect(picks.first.reasonEn, contains('raining in Davao'));
    expect(picks.first.reasonFil, contains('Umuulan'));
  });

  test('a hot, sunny noon suggests something light', () {
    const hot = Weather(tempC: 33, code: 0, isDay: true, city: 'Cebu');
    final picks = suggestDishes(_at(12, 30), hot);
    expect(['Pinakbet', 'Tinolang Manok'], contains(picks.first.recipe.name));
  });

  test('mornings suggest breakfast and afternoons suggest merienda', () {
    // Batchoy (and adobo with rice) count as breakfast and merienda too
    final morning = suggestDishes(_at(7), null).first.recipe;
    expect(morning.category == 'Breakfast' || ['Chicken Adobo', 'La Paz Batchoy'].contains(morning.name), isTrue, reason: morning.name);
    final afternoon = suggestDishes(_at(15, 30), null).first.recipe;
    expect(afternoon.category == 'Merienda' || afternoon.name == 'La Paz Batchoy', isTrue, reason: afternoon.name);
  });

  test('merienda dishes are only suggested from 1 to 4 PM, never at night', () {
    const rain = Weather(tempC: 25, code: 63, isDay: false, city: 'Davao');
    for (final hour in [7, 11, 16, 18, 20, 22, 23, 1]) {
      for (final w in [null, rain]) {
        for (final s in suggestDishes(_at(hour), w)) {
          expect(s.recipe.category, isNot('Merienda'), reason: '${s.recipe.name} at $hour:00');
          expect(s.reasonEn, isNot(contains('Merienda')), reason: '${s.recipe.name} at $hour:00');
        }
      }
    }
    expect(mealAt(_at(13)), Meal.merienda);
    expect(mealAt(_at(15, 59)), Meal.merienda);
    expect(mealAt(_at(16)), isNot(Meal.merienda));
    expect(mealAt(_at(12, 59)), isNot(Meal.merienda));
    expect(timeGreeting(_at(12, 59)), 'Magandang tanghali');
    expect(timeGreeting(_at(13)), 'Magandang hapon');
    expect(timeGreeting(_at(15, 59)), 'Magandang hapon');
    expect(timeGreeting(_at(16)), 'Magandang gabi');
  });

  test('without weather it still suggests three dishes by time of day', () {
    final picks = suggestDishes(_at(19), null);
    expect(picks, hasLength(3));
    expect(contextLine(_at(19), null, Lang.en), "It's 7:00 PM, dinner time.");
    expect(contextLine(_at(19), const Weather(tempC: 22.4, code: 3, isDay: false, city: 'Baguio'), Lang.en), "It's 7:00 PM, 22°C and cloudy in Baguio.");
  });

  test('her greeting and "what should I cook?" show the suggested dishes on screen', () {
    KitchenContext.latest = null;
    expect(greetingFor(null, Lang.en).card, isA<SuggestionCard>());
    for (final (ask, lang) in [('What should I cook?', Lang.en), ("Ano'ng masarap lutuin ngayon?", Lang.fil)]) {
      final reply = respond(ask, const CookingState.start(null), const TimerView(), lang).reply;
      expect(reply.card, isA<SuggestionCard>(), reason: ask);
    }
  });
}
