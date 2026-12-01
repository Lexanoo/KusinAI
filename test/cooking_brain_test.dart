import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/data/recipe_data_fil.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/intents.dart';
import 'package:kusinai/logic/lang.dart';

void main() {
  final adobo = recipes.first;
  const noTimer = TimerView();

  CookingState applied(CookingState s, BrainResult r) => switch (r.state) {
        ResetState c => c.state,
        PatchState c => c.applyTo(s),
        null => s,
      };

  test('Tagalog content lines up with every recipe', () {
    for (final r in recipes) {
      final fil = recipesFil[r.id]!;
      expect(fil.steps.length, r.steps.length, reason: r.name);
      expect(fil.ingredients.keys.toSet(), r.ingredients.map((i) => i.id).toSet(), reason: r.name);
    }
  });

  test('picking a dish by voice', () {
    final r = respond("let's cook sinigang", const CookingState.start(null), noTimer, Lang.en);
    expect((r.state as ResetState).state.recipe!.name, 'Sinigang na Baboy');
    expect(r.reply.card, isA<RecipeCard>());
  });

  test('walking through the steps', () {
    var s = CookingState.start(adobo);
    final start = respond('start', s, noTimer, Lang.en);
    expect((start.reply.card as StepCard).index, 0);

    final next = respond('next step', s, noTimer, Lang.en);
    s = applied(s, next);
    expect(s.step, 1);
    expect(s.done, [0]);

    final back = respond('go back', s, noTimer, Lang.en);
    expect(applied(s, back).step, 0);

    final jump = respond('step ${adobo.steps.length}', s, noTimer, Lang.en);
    s = applied(s, jump);
    expect(s.step, adobo.steps.length - 1);
    final finish = respond('next', s, noTimer, Lang.en);
    expect(finish.reply.card, isA<DoneCard>());
  });

  test('timers', () {
    final set = respond('set a timer for 10 minutes', CookingState.start(adobo), noTimer, Lang.en);
    expect(set.timerStart, 600);
    // No length said: uses the current step's time ("Marinate for at least 30 minutes")
    final inferred = respond('mag-timer', CookingState.start(adobo), noTimer, Lang.fil);
    expect(inferred.timerStart, 1800);
    final cancel = respond('cancel the timer', CookingState.start(adobo), const TimerView(seconds: 30, total: 60, active: true), Lang.en);
    expect(cancel.cancelTimer, isTrue);
  });

  test('substitutes and amounts', () {
    final sub = respond("I don't have vinegar", CookingState.start(adobo), noTimer, Lang.en);
    expect((sub.reply.card as SubstituteCard).to, 'Apple cider vinegar');
    final common = respond('walang bawang', CookingState.start(adobo), noTimer, Lang.fil);
    expect(common.reply.card, isA<SubstituteCard>());
    final amount = respond('how much soy sauce do I need', CookingState.start(adobo), noTimer, Lang.en);
    expect(amount.reply.speech, contains('half cup of soy sauce'.replaceFirst('half ', '½ ')));
  });

  test('thanks closes the assistant', () {
    expect(respond('salamat', CookingState.start(adobo), noTimer, Lang.fil).reply.close, isTrue);
  });

  test('the timer chip sets exactly the time the step says, in both languages', () {
    for (final r in recipes) {
      for (var i = 0; i < r.steps.length; i++) {
        final s = CookingState(recipe: r, step: i, done: [for (var d = 0; d < i; d++) d]);
        final expected = inferStepDuration(r.steps[i]);
        for (final lang in Lang.values) {
          final chips = cookingSuggestions(s, noTimer, lang);
          final timerChips = chips.where((c) => c == 'Set the timer' || c == 'Mag-timer').toList();
          if (expected == null) {
            expect(timerChips, isEmpty, reason: '${r.name} step ${i + 1} has no time');
            continue;
          }
          expect(timerChips, hasLength(1));
          final result = respond(timerChips.single, s, noTimer, lang);
          expect(result.timerStart, expected, reason: '${r.name} step ${i + 1} (${lang.name}): "${timerChips.single}"');
        }
      }
    }
  });

  test('while a timer runs, the chip asks how much time is left', () {
    const running = TimerView(seconds: 120, total: 300, active: true);
    final s = CookingState(recipe: adobo, step: 4, done: const [0, 1, 2, 3]);
    for (final lang in Lang.values) {
      final chip = cookingSuggestions(s, running, lang)[2];
      expect(respond(chip, s, running, lang).reply.card, isA<TimerCard>(), reason: chip);
    }
  });
}
