// KusinAI's cooking brain: turns what the cook said (English, Tagalog or Taglish) into a reply,
// plus the state changes to apply. Pure functions — no widgets — so the screen just applies results.

import 'dart:math';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_data_fil.dart' show commonSubstitutesFil;
import '../data/recipe_store.dart';
import 'assistant_types.dart';
import 'intents.dart';
import 'kitchen_context.dart';
import 'lang.dart';
import 'suggestions.dart';

const defaultTimerSeconds = 5 * 60;

class CookingState {
  const CookingState({this.recipe, this.step = 0, this.done = const [], this.tipIndex = 0});

  /// A fresh session for a dish (or for choosing one).
  const CookingState.start(this.recipe)
      : step = 0,
        done = const [],
        tipIndex = 0;

  final Recipe? recipe;

  /// Index of the current step.
  final int step;

  /// Indexes of finished steps.
  final List<int> done;

  /// Which tip to give next.
  final int tipIndex;

  CookingState copyWith({int? step, List<int>? done, int? tipIndex}) =>
      CookingState(recipe: recipe, step: step ?? this.step, done: done ?? this.done, tipIndex: tipIndex ?? this.tipIndex);
}

/// What to do with the cooking session after a reply.
sealed class StateChange {
  const StateChange();
}

/// Replace the whole session (switching dish or back to the menu).
class ResetState extends StateChange {
  const ResetState(this.state);
  final CookingState state;
}

/// Update parts of the current session.
class PatchState extends StateChange {
  const PatchState({this.step, this.done, this.tipIndex});
  final int? step;
  final List<int>? done;
  final int? tipIndex;

  CookingState applyTo(CookingState s) => s.copyWith(step: step, done: done, tipIndex: tipIndex);
}

class BrainResult {
  const BrainResult(this.reply, {this.state, this.timerStart, this.cancelTimer = false});

  final AssistantReply reply;
  final StateChange? state;

  /// Seconds to start a timer for.
  final int? timerStart;
  final bool cancelTimer;
}

// ---------------------------------------------------------------------------
// Wording helpers
// ---------------------------------------------------------------------------

final _random = Random();

/// Picks the English or Tagalog wording; given a list of phrasings, varies them so she doesn't sound scripted.
String say(Lang lang, Object en, Object fil) {
  final options = lang == Lang.fil ? fil : en;
  if (options is List<String>) return options[_random.nextInt(options.length)];
  return options as String;
}

String _listOf(List<String> items, String joiner) =>
    items.length <= 1 ? items.join() : '${items.sublist(0, items.length - 1).join(', ')}, $joiner ${items.last}';

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _uncapitalize(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

String _normalize(String text) => ' ${text.toLowerCase().replaceAll(RegExp(r'[^a-z\s]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()} ';

// ---------------------------------------------------------------------------
// Recipe content in the chosen language
// ---------------------------------------------------------------------------

String stepText(Recipe r, int i, Lang lang) {
  if (lang == Lang.fil) {
    final fil = filFor(r)?.steps;
    if (fil != null && i < fil.length) return fil[i];
  }
  return r.steps[i];
}

List<String> _tipsOf(Recipe r, Lang lang) => (lang == Lang.fil ? filFor(r)?.tips : null) ?? r.tips;

class _LocalIngredient {
  const _LocalIngredient({required this.name, required this.amount, required this.phrase, this.alternative, required this.searchText, required this.source});
  final String name;
  final String amount;

  /// How it's said in an ingredient list.
  final String phrase;
  final String? alternative;

  /// English + Tagalog names, for matching what the user said.
  final String searchText;
  final Ingredient source;
}

List<_LocalIngredient> _localIngredients(Recipe r, Lang lang) {
  final fil = filFor(r)?.ingredients ?? const {};
  return r.ingredients.map((ing) {
    final f = fil[ing.id];
    final searchText = '${ing.name} ${f?.name ?? ''}'.toLowerCase();
    if (lang == Lang.fil && f != null) {
      final phrase = f.say ?? (RegExp(r'[\d½¼⅛]').hasMatch(f.amount) ? '${f.amount} ng ${f.name.toLowerCase()}' : '${f.name.toLowerCase()} na ${f.amount}');
      return _LocalIngredient(name: f.name, amount: f.amount, phrase: phrase, alternative: f.alternative ?? ing.alternative, searchText: searchText, source: ing);
    }
    // "salt, to taste" / "oil for frying" read after the name; "2 tbsp of soy sauce" before it
    final phrase = ing.amount.startsWith('to ')
        ? '${ing.name.toLowerCase()}, ${ing.amount}'
        : ing.amount.startsWith('for ')
            ? '${ing.name.toLowerCase()} ${ing.amount}'
            : '${ing.amount} of ${ing.name.toLowerCase()}';
    return _LocalIngredient(name: ing.name, amount: ing.amount, phrase: phrase, alternative: ing.alternative, searchText: searchText, source: ing);
  }).toList();
}

const _stopWords = ['the', 'any', 'some', 'and', 'for', 'with', 'pieces', 'piece', 'cup', 'cups', 'ng', 'ang', 'mga'];

_LocalIngredient? _findIngredient(List<_LocalIngredient> items, String query) {
  final words = query.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.length > 2 && !_stopWords.contains(w)).toList();
  _LocalIngredient? best;
  var bestScore = 0;
  for (final it in items) {
    final score = words.where((w) => it.searchText.contains(w.replaceFirst(RegExp(r'e?s$'), ''))).length;
    if (score > bestScore) {
      best = it;
      bestScore = score;
    }
  }
  return best;
}

/// Best general substitute for an ingredient (longest matching keyword wins).
String? _commonSubstitute(String englishName, Lang lang) {
  final lower = englishName.toLowerCase();
  final keys = commonSubstitutes.keys.where(lower.contains).toList()..sort((a, b) => b.length - a.length);
  if (keys.isEmpty) return null;
  final key = keys.first;
  return lang == Lang.fil ? commonSubstitutesFil[key] ?? commonSubstitutes[key] : commonSubstitutes[key];
}

/// Finds which recipe the user named, preferring the longest (most specific) alias.
Recipe? _matchRecipe(String text) {
  final t = _normalize(text);
  Recipe? best;
  var bestLen = 0;
  for (final r in recipes) {
    for (final alias in aliasesFor(r)) {
      final a = _normalize(alias);
      if (t.contains(a) && a.length > bestLen) {
        best = r;
        bestLen = a.length;
      }
    }
  }
  return best;
}

/// The "until …" / "hanggang …" part of a step — what to look for. ("3 hanggang 4" is a range, not a cue.)
String? _doneCue(String step) =>
    RegExp(r'\buntil ([^.]+)', caseSensitive: false).firstMatch(step)?[1] ?? RegExp(r'\bhanggang (?![\d-])([^.,]+)', caseSensitive: false).firstMatch(step)?[1];

// ---------------------------------------------------------------------------
// Cards and set pieces
// ---------------------------------------------------------------------------

const _difficultyFil = {'Beginner': 'Madali', 'Intermediate': 'Katamtaman', 'Advanced': 'Mahirap'};

AssistantCard _recipeCard(Recipe r, Lang lang) => RecipeCard(
      name: r.name,
      subtitle: r.tagalog != null && r.tagalog != r.name ? r.tagalog : null,
      image: r.image,
      minutes: r.totalMinutes,
      steps: r.steps.length,
      difficulty: lang == Lang.fil ? _difficultyFil[r.difficulty] ?? r.difficulty : r.difficulty,
    );

/// Every dish in the app, as tappable tiles.
AssistantCard get menuCard => MenuCard([for (final r in recipes) (name: r.name, image: r.image, minutes: r.totalMinutes)]);

AssistantCard _stepCard(Recipe r, int i, Lang lang) => StepCard(index: i, total: r.steps.length, text: stepText(r, i, lang));

/// After "what shall we cook?": the dishes are on screen, so she doesn't read them all out.
String _pickPrompt(Lang lang) => say(
      lang,
      ["Just tap a dish below, or tell me what you're craving.", 'Pick one below, or just say the dish.'],
      ["I-tap mo lang ang ulam sa ibaba, o sabihin mo kung ano'ng gusto mo.", 'Pumili ka lang sa ibaba, o sabihin mo ang ulam.'],
    );

String _introFor(Recipe r, Lang lang) {
  final dur = formatDuration(r.totalMinutes * 60, lang);
  return say(
    lang,
    '${r.steps.length} steps, about $dur. Say "start" when you\'re ready.',
    '${r.steps.length} steps, mga $dur. Sabihin ang "simulan" kapag ready ka na.',
  );
}

AssistantReply greetingFor(Recipe? r, Lang lang) {
  if (r != null) {
    return AssistantReply(
      say(lang, "Let's make ${r.name}! ${_introFor(r, lang)}", 'Tara, ${r.name} tayo! ${_introFor(r, lang)}'),
      card: _recipeCard(r, lang),
    );
  }
  return suggestionReply(lang, greeting: true);
}

/// After switching EN ⇄ FIL mid-conversation: the same point, said again in the new language.
AssistantReply continueIn(CookingState s, Lang lang) {
  final r = s.recipe;
  if (r == null) return suggestionReply(lang);
  if (s.step == 0 && s.done.isEmpty) return AssistantReply('${r.name}. ${_introFor(r, lang)}', card: _recipeCard(r, lang));
  return AssistantReply('Step ${s.step + 1}: ${stepText(r, s.step, lang)}', card: _stepCard(r, s.step, lang));
}

/// Back in AI Cooking mode with a dish already under way ("Continue cooking").
AssistantReply resumeGreeting(CookingState s, Lang lang) {
  final r = s.recipe!;
  final n = s.step + 1;
  final total = r.steps.length;
  return AssistantReply(
    say(
      lang,
      'Welcome back! ${r.name}, step $n of $total: ${stepText(r, s.step, lang)}',
      'Welcome back! ${r.name}, step $n ng $total: ${stepText(r, s.step, lang)}',
    ),
    card: _stepCard(r, s.step, lang),
  );
}

/// Dishes that fit right now: the time of day and (when known) the local weather.
/// [now] and [weather] default to the clock and [KitchenContext.latest].
AssistantReply suggestionReply(Lang lang, {DateTime? now, Weather? weather, bool greeting = false}) {
  final t = now ?? DateTime.now();
  final w = weather ?? KitchenContext.latest;
  final picks = suggestDishes(t, w);
  final names = _listOf([for (final s in picks) s.recipe.name], lang == Lang.fil ? 'o' : 'or');
  final opener = greeting ? say(lang, "${timeGreeting(t)}! I'm KusinAI. ", '${timeGreeting(t)}! Ako si KusinAI. ') : '';
  final speech = say(
    lang,
    '$opener${contextLine(t, w, lang)} How about $names? ${picks.first.reason(lang)} ${_pickPrompt(lang)}',
    '$opener${contextLine(t, w, lang)} Ano kaya, $names? ${picks.first.reason(lang)} ${_pickPrompt(lang)}',
  );
  return AssistantReply(
    speech,
    card: SuggestionCard(items: [
      for (final s in picks) (name: s.recipe.name, image: s.recipe.image, minutes: s.recipe.totalMinutes, reason: s.reason(lang)),
    ]),
  );
}

final _suggestWords = RegExp(
    r"\b(suggest|recommend|what should (i|we) (cook|make|eat)|what to cook|anong masarap|ano ang masarap|ano'?ng masarap|ano kaya ang lulutuin|irekomenda|i-suggest)\b");

/// Quick phrases under the assistant for where the cook is. "Set the timer" shows only on steps
/// that have a time; saying it starts a timer for exactly that time.
List<String> cookingSuggestions(CookingState s, TimerView timer, Lang lang) {
  final r = s.recipe;
  final started = s.step > 0 || s.done.isNotEmpty;
  final seconds = r == null ? null : inferStepDuration(r.steps[s.step]);
  final timerChip = timer.active
      ? say(lang, 'How much time is left on the timer?', 'Ilang minuto pa ang timer?')
      : seconds != null
          ? say(lang, 'Set the timer', 'Mag-timer')
          : null;
  return [
    if (!started) say(lang, 'Start', 'Simulan') else say(lang, 'Next step', 'Next na'),
    say(lang, 'Repeat that', 'Ulitin mo'),
    ?timerChip,
    say(lang, 'What ingredients do I need?', "Ano'ng mga sangkap?"),
    say(lang, 'Any tips?', 'May tip ka ba?'),
  ];
}

String timerUpMessage(Lang lang) => say(lang, "Time's up! Check your dish.", 'Tapos na ang timer! Silipin mo na ang niluluto mo.');

/// Answers "is it cooked?" from the current step first, then from the dish itself.
String _donenessTip(Recipe r, int stepIndex, Lang lang) {
  final chicken = say(
    lang,
    'For chicken, pierce the thickest part with a fork — the juices should run clear, and the inside should reach 74°C (165°F).',
    "Sa manok, tusukin mo 'yung pinakamakapal na parte gamit ang tinidor. Dapat malinaw na 'yung katas, at umabot sa 74°C (165°F) ang loob.",
  );
  final meat = say(lang, "The meat is ready when it's tender and a fork slides in easily.", "Luto na 'yung karne kapag malambot na, at madali nang tumutusok ang tinidor.");
  final noodles = say(lang, "Noodles are done when they're soft but still slightly chewy.", 'Luto na ang noodles kapag malambot na pero medyo chewy pa.');

  final s = r.steps[stepIndex].toLowerCase(); // the English step decides what applies
  final cue = _doneCue(stepText(r, stepIndex, lang));
  final parts = <String>[];
  if (cue != null) parts.add(say(lang, 'For this step, cook until $cue.', ["Para sa step na 'to, lutuin mo lang hanggang $cue.", 'Dito, hintayin mo lang hanggang $cue.']));
  if (s.contains('noodle')) parts.add(noodles);
  if (s.contains('chicken')) {
    parts.add(chicken);
  } else if (cue == null && RegExp(r'pork|beef|oxtail|meat').hasMatch(s)) {
    parts.add(meat);
  }
  if (parts.isNotEmpty) return parts.join(' ');

  final names = r.ingredients.map((i) => i.name.toLowerCase()).join(' ');
  if (names.contains('chicken') && !RegExp(r'pork|beef|oxtail').hasMatch(names)) return chicken;
  if (RegExp(r'pork|beef|oxtail').hasMatch(names)) return meat;
  return say(lang, 'Taste it and check the texture — it should look and smell cooked through.', 'Tikman mo, tapos tingnan ang texture. Dapat mukhang luto na at mabango.');
}

// ---------------------------------------------------------------------------
// Step navigation (also used by the Next / Back buttons)
// ---------------------------------------------------------------------------

BrainResult nextStep(CookingState s, Recipe r, Lang lang) {
  final n = r.steps.length;
  final done = s.done.contains(s.step) ? s.done : [...s.done, s.step];
  if (s.step >= n - 1) {
    return BrainResult(
      AssistantReply(
        say(lang, '🎉 Done! Your ${r.name} is ready. Kain na! 🍚', '🎉 Tapos na! Luto na ang ${r.name}. Kain na! 🍚'),
        card: DoneCard(r.name),
      ),
      state: PatchState(done: done),
    );
  }
  final next = s.step + 1;
  final text = stepText(r, next, lang);
  final k = next + 1;
  final speech = next == n - 1 ? say(lang, 'Last step! $text', 'Last step na! $text') : 'Step $k: $text';
  return BrainResult(AssistantReply(speech, card: _stepCard(r, next, lang)), state: PatchState(done: done, step: next));
}

BrainResult previousStep(CookingState s, Recipe r, Lang lang) {
  if (s.step == 0) {
    final text = stepText(r, 0, lang);
    return BrainResult(AssistantReply(say(lang, 'This is the first step: $text', 'Ito ang unang step: $text'), card: _stepCard(r, 0, lang)));
  }
  final prev = s.step - 1;
  final text = stepText(r, prev, lang);
  return BrainResult(
    AssistantReply(
      say(lang, 'Back to step ${prev + 1}: $text', 'Balik sa step ${prev + 1}: $text'),
      card: _stepCard(r, prev, lang),
    ),
    state: PatchState(step: prev),
  );
}

// ---------------------------------------------------------------------------
// The conversation
// ---------------------------------------------------------------------------

final _switchWords = RegExp(r'\b(cook|make|try|instead|switch|change|luto|lutuin|magluto|iluto|lulutuin|gawin|gumawa|gusto)\b');
final _menuWords = RegExp(
    r'\b(what (else )?can (i|we|you) (cook|make)|what dishes|other (dishes|recipes)|show (me )?(the )?(menu|recipes)|change (the )?(recipe|dish)|different (recipe|dish)|cook something else|ibang ulam|ibang recipe|iba na lang|palit ulam|palitan (ang )?ulam|anong ulam|ano ang (pu?wede|kaya) (kong|nating) lutuin|anong (pu?wedeng )?(lulutuin|lutuin)|ano ang lulutuin)\b');

/// No dish yet: everything is about picking one.
BrainResult _pickDish(String text, Lang lang) {
  final named = _matchRecipe(text);
  if (named != null) {
    return BrainResult(
      AssistantReply(
        say(
          lang,
          ["Great choice! Let's cook ${named.name}. ${_introFor(named, lang)}", 'Ooh, ${named.name} — good pick! ${_introFor(named, lang)}'],
          ['Uy, ang sarap niyan! ${named.name} tayo. ${_introFor(named, lang)}', 'Ayos! Lutuin natin ang ${named.name}. ${_introFor(named, lang)}'],
        ),
        card: _recipeCard(named, lang),
      ),
      state: ResetState(CookingState.start(named)),
    );
  }
  if (parseCookingIntent(text).type == IntentType.thanks) {
    return BrainResult(AssistantReply(say(lang, "Walang anuman! Come back when you're hungry. 🍳", 'Walang anuman! Balik ka lang kapag gutom ka na, ha. 🍳'), close: true));
  }
  return BrainResult(
    AssistantReply(
      say(lang, 'Which dish would you like to cook? ${_pickPrompt(lang)}', ["Ano'ng ulam ang gusto mong lutuin? ${_pickPrompt(lang)}", 'Sige, pili ka lang. ${_pickPrompt(lang)}']),
      card: menuCard,
    ),
  );
}

/// Mid-cook: switching to another dish or back to the menu. Returns null when the utterance isn't about that.
BrainResult? _switchDish(String text, CookingState s, Recipe current, Lang lang) {
  final lower = _normalize(text);
  final named = _matchRecipe(text);
  final wantsSwitch = _switchWords.hasMatch(lower) || lower.trim().split(' ').length <= 3;
  if (named != null && named.id != current.id && wantsSwitch) {
    return BrainResult(
      AssistantReply(
        say(lang, "Okay, let's switch to ${named.name}! ${_introFor(named, lang)}", ['Sige, palit tayo. ${named.name} na! ${_introFor(named, lang)}', 'Okay, ${named.name} na lang tayo! ${_introFor(named, lang)}']),
        card: _recipeCard(named, lang),
      ),
      state: ResetState(CookingState.start(named)),
    );
  }
  if (named != null && named.id == current.id && _switchWords.hasMatch(lower)) {
    final total = current.steps.length;
    return BrainResult(AssistantReply(say(
      lang,
      'We\'re already cooking ${current.name}! You\'re on step ${s.step + 1} of $total. Say "next step" or "repeat" to keep going.',
      '${current.name} na nga ang niluluto natin! Nasa step ${s.step + 1} ka na ng $total. Sabihin mo lang ang "next" o "ulitin" para tuloy-tuloy tayo.',
    )));
  }
  if (_menuWords.hasMatch(lower)) {
    return BrainResult(
      AssistantReply(say(lang, 'Sure! What would you like to cook instead? ${_pickPrompt(lang)}', "Sige! Ano'ng gusto mong lutuin? ${_pickPrompt(lang)}"), card: menuCard),
      state: const ResetState(CookingState.start(null)),
    );
  }
  return null;
}

/// A cooking question the app's own recipes and commands have no answer for ("is pink pork safe
/// to eat?"), so KusinAI should look it up on the web (logic/web_answer.dart) instead of saying she
/// didn't get it. Short fragments (often kitchen noise misheard as words) don't count.
bool needsWebAnswer(String text) {
  final t = text.trim();
  final lower = t.toLowerCase();
  if (t.split(RegExp(r'\s+')).length < 3) return false;
  if (_suggestWords.hasMatch(lower)) return false;
  if (t.contains(',')) return false; // "manok, gata, sili": what they have
  final question = t.endsWith('?') || _questionStart.hasMatch(lower);
  // Keeping, storing and food safety: the recipes don't cover these, so they always go to the web
  if (question && _storageOrSafety.hasMatch(lower)) return true;
  // "Let's cook sisig" picks a dish; "is sisig spicy?" is a question about it
  if (_matchRecipe(t) != null && !question) return false;
  return parseCookingIntent(t).type == IntentType.unknown;
}

final _questionStart = RegExp(r'^(how|what|why|when|where|which|who|can|could|is|are|was|should|does|do|will|paano|bakit|gaano|ilang|ano|saan|kailan|pwede|puwede|dapat|okay lang)\b');
final _storageOrSafety = RegExp(r'\b(fridge|ref|refrigerat\w*|freez\w*|store|storing|keep|last|leftovers?|spoil\w*|expir\w*|reheat\w*|safe|safety|raw|undercooked|pink|food poisoning|panis|sira)\b');

/// Everything KusinAI can answer — shared by voice, typing and suggestion chips.
BrainResult respond(String text, CookingState s, TimerView timer, Lang lang) {
  // "What should I cook?" → dishes for the time and weather
  if (_suggestWords.hasMatch(text.toLowerCase())) return BrainResult(suggestionReply(lang));
  final r = s.recipe;
  if (r == null) return _pickDish(text, lang);
  final dish = _switchDish(text, s, r, lang);
  if (dish != null) return dish;

  final n = r.steps.length;
  final k = s.step + 1;
  final step = stepText(r, s.step, lang);
  final lower = _normalize(text);
  final items = _localIngredients(r, lang);
  final allItemsCard = IngredientsCard([for (final i in items) (name: i.name, amount: i.amount, image: i.source.image)]);
  final intent = parseCookingIntent(text);
  BrainResult reply(String speech, [AssistantCard? card]) => BrainResult(AssistantReply(speech, card: card));

  switch (intent.type) {
    case IntentType.next:
      if (RegExp(r'\b(start|begin|simulan|umpisahan|simula|tara)\b').hasMatch(lower) && s.done.isEmpty && s.step == 0) {
        return reply('Step 1: $step', _stepCard(r, 0, lang));
      }
      return nextStep(s, r, lang);

    case IntentType.prev:
      return previousStep(s, r, lang);

    case IntentType.repeat:
      return reply('Step $k: $step', _stepCard(r, s.step, lang));

    case IntentType.status:
      return reply(
        say(lang, 'Step $k of $n: $step', 'Step $k ng $n: $step'),
        _stepCard(r, s.step, lang),
      );

    case IntentType.goto:
      final target = intent.step!;
      if (target > n) return reply(say(lang, '${r.name} only has $n steps.', '$n steps lang ang ${r.name}, ha.'));
      final targetText = stepText(r, target - 1, lang);
      return BrainResult(
        AssistantReply(say(lang, 'Step $target: $targetText', 'Okay, step $target. $targetText'), card: _stepCard(r, target - 1, lang)),
        state: PatchState(step: target - 1),
      );

    case IntentType.timerSet:
      // "Set the timer" uses the time the current step gives; a time the cook says wins
      final seconds = intent.seconds ?? inferStepDuration(r.steps[s.step]);
      if (seconds == null) {
        return reply(say(
          lang,
          'Step $k has no set time. Say a time, like "set a timer for 10 minutes".',
          'Walang oras ang step $k. Sabihin ang oras, halimbawa "mag-timer ng 10 minuto".',
        ));
      }
      return BrainResult(
        AssistantReply(say(lang, 'Timer set: ${formatDuration(seconds, lang)}. ⏱️', 'Naka-timer na: ${formatDuration(seconds, lang)}. ⏱️'), card: const TimerCard()),
        timerStart: seconds,
      );

    case IntentType.timerCheck:
      return timer.active
          ? reply(say(lang, '${formatDuration(timer.seconds, lang)} left.', '${formatDuration(timer.seconds, lang)} pa.'), const TimerCard())
          : reply(say(lang, 'No timer running.', 'Walang timer na naka-on.'));

    case IntentType.timerCancel:
      if (!timer.active) return reply(say(lang, 'No timer running.', 'Walang timer na naka-on.'));
      return BrainResult(AssistantReply(say(lang, 'Timer stopped.', 'Itinigil ko na ang timer.')), cancelTimer: true);

    case IntentType.duration:
      if (RegExp(r'\b(whole|total|entire|overall|recipe|in all|lahat|buong|kabuuan)\b').hasMatch(lower)) {
        final dur = formatDuration(r.totalMinutes * 60, lang);
        return reply(say(
          lang,
          '${r.name} takes about $dur in total: ${r.prepTime} minutes of prep and ${r.cookTime} minutes of cooking.',
          'Mga $dur lahat-lahat ang ${r.name}: ${r.prepTime} minuto sa paghahanda, tapos ${r.cookTime} minuto sa pagluluto.',
        ));
      }
      final secs = inferStepDuration(r.steps[s.step]);
      final cue = _doneCue(step);
      if (secs != null) {
        final dur = formatDuration(secs, lang);
        return reply(say(
          lang,
          'Step $k takes about $dur${cue != null ? ', until $cue' : ''}. Say "set the timer" to start it.',
          'Mga $dur ang step $k${cue != null ? ', hanggang $cue' : ''}. Sabihin ang "mag-timer" para simulan.',
        ));
      }
      return reply(cue != null
          ? say(lang, "There's no set time for step $k. Just cook until $cue.", "Walang eksaktong oras 'tong step $k. Basta lutuin mo lang hanggang $cue.")
          : say(lang, 'There\'s no set time for step $k. Say "next step" when you\'re done.', 'Walang eksaktong oras \'tong step $k. Sabihin mo lang ang "next" pag tapos ka na.'));

    case IntentType.ingredients:
      final phrases = [for (final i in items) i.phrase];
      return reply(
        say(lang, "For ${r.name} you'll need ${_listOf(phrases, 'and')}.", 'Para sa ${r.name}, ito ang kailangan mo: ${_listOf(phrases, 'at')}.'),
        allItemsCard,
      );

    case IntentType.ingredientAmount:
      final ing = _findIngredient(items, intent.query);
      if (ing != null) {
        return reply(say(lang, "You'll need ${ing.phrase}.", 'Kailangan mo ng ${ing.phrase}.'), IngredientsCard([(name: ing.name, amount: ing.amount, image: ing.source.image)]));
      }
      return reply(
        say(lang, "${r.name} doesn't call for ${intent.query}. Here's everything you need.", 'Wala namang ${intent.query} sa ${r.name}. Heto lahat ng kailangan mo.'),
        allItemsCard,
      );

    case IntentType.substitute:
      final ing = _findIngredient(items, intent.query);
      if (ing == null) {
        return reply(say(lang, "${r.name} doesn't use ${intent.query}, so you're all good!", 'Hindi naman gumagamit ng ${intent.query} ang ${r.name}, kaya okay lang!'));
      }
      final alt = ing.alternative ?? _commonSubstitute(ing.source.name, lang);
      if (alt == null) {
        return reply(say(
          lang,
          "${ing.name} is pretty important in ${r.name}, so I'd pick some up at the palengke.",
          'Importante ang ${ing.name.toLowerCase()} sa ${r.name}, kaya mas okay kung bibili ka sa palengke.',
        ));
      }
      final name = ing.name.toLowerCase();
      return reply(
        say(
          lang,
          'No $name? No problem — you can use ${_uncapitalize(alt)}.',
          ["Walang $name? Okay lang 'yan! Puwede mong ipalit ang ${_uncapitalize(alt)}.", 'Ay, walang $name? Walang problema. Puwede mong ipalit ang ${_uncapitalize(alt)}.'],
        ),
        SubstituteCard(from: ing.name, to: _capitalize(alt)),
      );

    case IntentType.doneness:
      return reply(_donenessTip(r, s.step, lang));

    case IntentType.tip:
      final tips = _tipsOf(r, lang);
      if (tips.isEmpty) return reply(say(lang, 'Just follow each step carefully and taste as you go!', 'Sundan mo lang bawat step, at tikman mo habang nagluluto!'));
      final tip = tips[s.tipIndex % tips.length];
      return BrainResult(
        AssistantReply(say(lang, "Here's a tip for ${r.name}: $tip", ["Tip ko sa'yo: $tip", 'Eto, may tip ako: $tip'])),
        state: PatchState(tipIndex: s.tipIndex + 1),
      );

    case IntentType.thanks:
      return BrainResult(AssistantReply(say(lang, 'Walang anuman! Happy cooking. 🍳', ['Walang anuman! Enjoy sa pagluluto. 🍳', 'Walang anuman! Kain tayo mamaya, ha. 🍳']), close: true));

    case IntentType.help:
      return reply(say(
        lang,
        'You can say "next step", "go back", "repeat that", "set a timer for 10 minutes", "what ingredients do I need?", "how long does this take?", "any tips?", or "let\'s cook something else".',
        'Puwede mong sabihin ang "next", "balik", "ulitin", "mag-timer ng 10 minuto", "ano\'ng mga sangkap?", "gaano katagal \'to?", "may tip ka ba?", o "iba na lang na ulam."',
      ));

    case IntentType.unknown:
      return reply(say(
        lang,
        'Sorry, I didn\'t quite get "$text". You can say "next step", "set a timer", "any tips?", or ask what to use instead of an ingredient.',
        [
          'Pasensya na, hindi ko masyadong nakuha \'yung "$text". Puwede mong sabihin ang "next", "mag-timer", o itanong kung ano\'ng puwedeng ipalit sa isang sangkap.',
          'Ay, sorry, hindi ko na-gets \'yun. Subukan mo ang "next", "ulitin", o "may tip ka ba?"',
        ],
      ));
  }
}
