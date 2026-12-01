import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_store.dart';
import '../logic/ai_recipes.dart';
import '../logic/assistant_types.dart';
import '../logic/cloud.dart';
import '../logic/cooking_brain.dart';
import '../logic/cooking_session.dart';
import '../logic/lang.dart';
import '../logic/kitchen_context.dart';
import '../logic/live_cooking.dart';
import '../logic/notify.dart';
import '../logic/progress.dart';
import '../logic/suggestions.dart';
import '../logic/voice.dart';
import '../logic/web_answer.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/skeleton.dart';
import '../widgets/ui.dart';
import '../widgets/voice_assistant.dart';

class AICookingScreen extends StatefulWidget {
  const AICookingScreen({super.key, required this.recipe, required this.onBack, this.onSeeBadges});

  final Recipe? recipe;
  final VoidCallback onBack;

  /// Opens the profile's badges (from the card shown when a dish is done).
  final VoidCallback? onSeeBadges;

  @override
  State<AICookingScreen> createState() => _AICookingScreenState();
}

const _darkBg = KColors.darkBg;

class _AICookingScreenState extends State<AICookingScreen> {
  final _session = CookingSession.instance;
  late CookingState _cooking;
  final Lang _lang = Prefs.lang;

  /// What she says first: welcome back to a dish under way, the chosen dish, or (without one)
  /// what to cook for the time and weather.
  AssistantReply? _greeting;

  /// Weather is still loading (only when no dish was chosen).
  bool _checkingWeather = false;
  String _wakeQuery = '';
  // "Hello KusinAI" brings her back after the conversation is paused
  bool _handsFree = true;
  final _assistant = OverlayPortalController();

  /// App events for Gemini Live while the assistant is open (e.g. the timer finished).
  final _liveNotes = StreamController<({String gemini, String spoken})>.broadcast();

  /// The kitchen timer lives in the session, so it keeps running when you leave this screen.
  TimerView get _timer => _session.timer;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _session.onTimerDone = _timerDone;
    final saved = _session.resumable;
    final pick = widget.recipe;
    // Cooking mode opens straight into the voice assistant; she greets you once
    if (saved != null && (pick == null || pick.id == saved.recipe!.id)) {
      // Continue cooking where you left off
      _cooking = saved;
      _greeting = resumeGreeting(saved, _lang);
      WidgetsBinding.instance.addPostFrameCallback((_) => _openAssistant());
    } else if (pick != null) {
      _cooking = CookingState.start(pick);
      _session.update(_cooking);
      _greeting = greetingFor(pick, _lang);
      WidgetsBinding.instance.addPostFrameCallback((_) => _openAssistant());
    } else if (_session.chat case final chat?) {
      // Pick the conversation back up where it stopped
      _cooking = const CookingState.start(null);
      _greeting = AssistantReply('Welcome back! ${chat.speech}', card: chat.card);
      WidgetsBinding.instance.addPostFrameCallback((_) => _openAssistant());
    } else {
      _cooking = const CookingState.start(null);
      // Check the local weather first (a few seconds at most), so she can suggest what fits
      _checkingWeather = KitchenContext.enabled;
      KitchenContext.load(timeout: const Duration(seconds: 5)).whenComplete(() {
        if (!mounted) return;
        setState(() {
          _checkingWeather = false;
          _greeting = greetingFor(null, _lang);
        });
        // Unless the cook already picked a dish while we waited
        if (!_assistant.isShowing) _openAssistant();
      });
    }
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    if (_session.onTimerDone == _timerDone) _session.onTimerDone = null;
    _liveNotes.close();
    _liveCards.close();
    stopSpeaking();
    super.dispose();
  }

  void _onSession() {
    if (mounted) setState(() {});
  }

  Future<void> _timerDone() async {
    notifyTimerDone(_cooking.recipe?.name, _lang);
    // While the assistant is open she says it herself, so her always-on mic doesn't hear it as the cook
    if (_assistant.isShowing) {
      _liveNotes.add((gemini: "[The cook's timer just finished. Tell them it's time to check the dish.]", spoken: timerUpMessage(_lang)));
    } else {
      speak(timerUpMessage(_lang), _lang);
    }
    for (var i = 0; i < 3; i++) {
      HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  /// The recipe already logged as cooked in this session (so finishing twice counts once).
  String? _loggedDone;

  /// The cook's last question when it only got an answer (see onQuery), else null.
  String? _lastQuestion;

  AssistantReply _apply(BrainResult result) {
    final change = result.state;
    setState(() {
      if (change is ResetState) {
        _cooking = change.state;
        _loggedDone = null;
      }
      if (change is PatchState) _cooking = change.applyTo(_cooking);
    });
    if (change != null) _session.update(_cooking);
    final recipe = _cooking.recipe;
    var reply = result.reply;
    if (reply.card is DoneCard && recipe != null && _loggedDone != recipe.id) {
      _loggedDone = recipe.id;
      // Built-in and admin recipes are known by id; a recipe Gemini wrote keeps its name with the log
      final badges = CookingProgress.finishDish(recipe.id, name: recipe.source == RecipeSource.ai ? recipe.name : null);
      reply = AssistantReply(reply.speech, card: DoneCard(recipe.name, badges: badges));
    }
    if (result.cancelTimer) {
      _session.cancelTimer();
    } else if (result.timerStart != null) {
      _session.startTimer(result.timerStart!);
    }
    return reply;
  }

  /// Gemini Live talks for KusinAI; its tool calls drive the same steps, timers and cards.
  late final LiveSetup _live = LiveSetup(
    instructions: () => liveInstructions(_cooking, _timer, _lang),
    tools: liveTools,
    vocabulary: liveVocabulary(),
    onTool: (name, args) {
      if (name == 'create_recipe') return (result: _createRecipe('${args['dish'] ?? ''}'), card: null);
      if (name == 'dish_finished') return _guidedDishFinished('${args['dish'] ?? ''}'.trim());
      if (name == 'search_web') {
        final question = '${args['question'] ?? ''}'.trim();
        return (result: _searchWeb(question), card: question.isEmpty ? null : WebSourcesCard(question: question, searching: true));
      }
      final result = runLiveTool(name, args, _cooking, _timer, _lang);
      final reply = _apply(result);
      return (result: liveToolResponse(result, _cooking, _timer, _lang), card: reply.card);
    },
    notes: _liveNotes.stream,
    cards: _liveCards.stream,
  );

  /// Cards that arrive later (a recipe Gemini asked for, once it's written).
  final _liveCards = StreamController<AssistantCard>.broadcast();

  /// Dishes Gemini guided without an app recipe, already logged in this session.
  final _loggedGuided = <String>{};

  /// Gemini guided the cook through a dish with no app recipe open (from its own knowledge or the
  /// web): it counts toward their badges like any other finished dish.
  ({Map<String, Object?> result, AssistantCard? card}) _guidedDishFinished(String dish) {
    if (dish.isEmpty) return (result: {'result': 'Say which dish the cook finished.'}, card: null);
    if (_cooking.recipe != null) {
      return (result: {'result': 'An app recipe is open: finishing its last step (next_step) logs it. Do not use dish_finished for it.'}, card: null);
    }
    final id = CookingProgress.guidedId(dish);
    if (!_loggedGuided.add(id)) return (result: {'result': '$dish is already logged. Just congratulate the cook.'}, card: null);
    final badges = CookingProgress.finishDish(id, name: dish);
    return (
      result: {
        'result': '$dish is logged as cooked.${badges.isEmpty ? '' : ' New badges: ${[for (final b in badges) b.label].join(', ')}.'} Congratulate the cook briefly${badges.isEmpty ? '' : ' and mention the new badges'}.',
      },
      card: DoneCard(dish, badges: badges),
    );
  }

  /// A recipe is being written for the cook.
  bool _writing = false;

  /// Gemini asked for a recipe the app doesn't have: it's written in the background (Gemini keeps
  /// talking meanwhile), kept as the cook's AI recipe, and opened, then Gemini is told it's ready.
  Map<String, Object?> _createRecipe(String dish) {
    if (dish.trim().isEmpty) return {'result': 'Say which dish to write.'};
    if (!aiRecipesAvailable) return {'result': 'Writing recipes needs the cook to be signed in. Guide them from your own knowledge instead.'};
    if (_writing) return {'result': 'A recipe is already being written. Wait for the app to say it is ready.'};
    _writing = true;
    generateRecipe(dish).then((recipe) {
      if (!mounted) return;
      RecipeStore.keep(recipe);
      Cloud.saveMyRecipe(recipe);
      final reply = _apply(BrainResult(greetingFor(recipe, _lang), state: ResetState(CookingState.start(recipe))));
      if (reply.card case final card?) _liveCards.add(card);
      _liveNotes.add((
        gemini: "[The recipe for ${recipe.name} is ready and open on screen. It is AI-generated and not yet checked by the KusinAI team.\n"
            "${describeSession(_cooking, _timer)}\n"
            "Tell the cook it's ready in one or two sentences, mention once that KusinAI wrote it, and ask if they want the ingredients first.]",
        spoken: say(_lang, 'Your recipe for ${recipe.name} is ready.', 'Handa na ang recipe ng ${recipe.name}.'),
      ));
    }).catchError((Object e) {
      if (!mounted) return;
      final suggestion = e is AiRecipeError ? e.suggestion : null;
      _liveNotes.add((
        gemini: '[Writing the recipe for "$dish" did not work: $e. Tell the cook briefly${suggestion != null ? ' and offer $suggestion instead' : ', and offer to guide them from your own knowledge'}.]',
        spoken: '$e',
      ));
    }).whenComplete(() => _writing = false);
    return {
      'result': 'Writing the recipe for "$dish" now. It takes 10 to 20 seconds; the app will tell you when it is open on screen.',
      'session': describeSession(_cooking, _timer),
    };
  }

  /// A web search is running.
  bool _searching = false;

  /// A cooking question the app can't answer itself: searched on the web in the background
  /// (logic/web_answer.dart), with only cooking questions allowed and the answer taken only from what
  /// the search found. The result arrives as a note: Gemini Live says it in her own words, or, on the
  /// phone's own voice, it's read out as is; the card shows the sources.
  Map<String, Object?> _searchWeb(String question) {
    if (question.isEmpty) return {'result': 'Ask the cook what to look up.'};
    if (!aiRecipesAvailable) return {'result': "Searching the web needs the cook to be signed in. Say you can't look it up right now; don't guess."};
    if (_searching) return {'result': 'A web search is already running. Wait for its answer.'};
    _searching = true;
    askTheWeb(question, dish: _cooking.recipe?.name).then((answer) {
      if (!mounted) return;
      switch (answer) {
        case WebFound(:final answer, :final sources):
          _liveCards.add(WebSourcesCard(question: question, sources: sources));
          _liveNotes.add((
            gemini: '[Web search result for "$question" (from ${[for (final s in sources.take(3)) s.title].join(', ')}): $answer\n'
                "Tell the cook this in your own words, briefly, and say it's from the web. Add nothing that isn't in this result.]",
            spoken: answer,
          ));
        case WebOffTopic():
          _liveCards.add(WebSourcesCard(question: question));
          _liveNotes.add((
            gemini: '[The question "$question" is not about cooking, so it was not searched. Politely say you only help with cooking, in one sentence, and steer back to the dish.]',
            spoken: say(_lang, "I can only help with cooking questions. Let's get back to the kitchen!", 'Pagluluto lang ang kaya kong sagutin. Balik tayo sa kusina!'),
          ));
        case WebNotFound():
          _liveCards.add(WebSourcesCard(question: question));
          _liveNotes.add((
            gemini: '[The web search found no reliable answer for "$question". Tell the cook you could not find a trustworthy answer online. Do not guess.]',
            spoken: say(_lang, "I couldn't find a reliable answer to that online, so I'd rather not guess.", 'Wala akong nakitang maaasahang sagot online, kaya ayokong manghula.'),
          ));
      }
    }).catchError((Object e) {
      if (!mounted) return;
      _liveNotes.add((
        gemini: "[Searching the web didn't work: $e. Tell the cook briefly you can't look it up right now. Do not guess.]",
        spoken: say(_lang, "I can't search the web right now. Check your internet and ask me again.", 'Hindi ako makapag-search ngayon. I-check ang internet mo at itanong ulit.'),
      ));
    }).whenComplete(() => _searching = false);
    return {
      'result': 'Searching the web for "$question" now. It takes a few seconds; the app will tell you the answer in [square brackets]. Meanwhile, say in a few words that you are looking it up. Do not answer from memory.',
      'session': describeSession(_cooking, _timer),
    };
  }

  void _openAssistant([String query = '']) {
    setState(() => _wakeQuery = query);
    _assistant.show();
  }

  Widget _darkButton(Widget icon, VoidCallback onTap, String label) => Tap(
        scale: 0.9,
        label: label,
        onTap: onTap,
        child: Box(width: 40, height: 40, radius: 16, color: Colors.white.withValues(alpha: 0.1), alignment: Alignment.center, child: icon),
      );

  @override
  Widget build(BuildContext context) {
    final recipe = _cooking.recipe;

    return OverlayPortal(
      controller: _assistant,
      overlayChildBuilder: (context) => FadeIn(
        duration: const Duration(milliseconds: 250),
        child: VoiceAssistant(
          key: ValueKey(_wakeQuery),
          lang: _lang,
          initialQuery: _wakeQuery,
          greeting: _greeting,
          suggestions: recipe == null ? [for (final s in suggestDishes(DateTime.now(), KitchenContext.latest, count: 5)) s.recipe.name] : cookingSuggestions(_cooking, _timer, _lang),
          recipeName: recipe?.name ?? say(_lang, 'What are we cooking?', 'Ano ang lulutuin natin?'),
          stepLabel: recipe != null ? null : say(_lang, 'Choose a dish', 'Pumili ng ulam'),
          timer: _timer,
          handsFree: _handsFree,
          onToggleHandsFree: () => setState(() => _handsFree = !_handsFree),
          onQuery: (text) {
            // A cooking question the app has no answer for: look it up on the web instead of
            // "Sorry, I didn't get that" (the answer is read out when it arrives)
            if (needsWebAnswer(text) && aiRecipesAvailable && !_searching) {
              _lastQuestion = null;
              _searchWeb(text);
              return AssistantReply(say(_lang, 'Good question. Let me look that up for you.', 'Magandang tanong. Hahanapin ko lang.'), card: WebSourcesCard(question: text, searching: true));
            }
            final result = respond(text, _cooking, _timer, _lang);
            // A question that only answered (didn't move a step, pick a dish or touch the timer)
            // can be asked again after a language switch
            _lastQuestion = result.state == null && result.timerStart == null && !result.cancelTimer ? text : null;
            return _apply(result);
          },
          // ✕ and back both leave for Home; a started dish waits there under "Continue cooking"
          onClose: widget.onBack,
          onBack: widget.onBack,
          live: _live,
          // Talk that hasn't picked a dish yet waits on Home under "Continue with KusinAI"
          // Switching language carries on the conversation: her last answer again, or the step / dish in progress
          onSeeBadges: widget.onSeeBadges,
          continueIn: (lang) => switch (_lastQuestion) {
            final q? => respond(q, _cooking, _timer, lang).reply,
            null => continueIn(_cooking, lang),
          },
          onConversation: (reply) {
            if (_cooking.recipe == null) _session.rememberChat(reply);
          },
        ),
      ),
      // Under the assistant: the dish list while the weather loads (no dish chosen yet)
      child: recipe == null ? _chooser() : const ColoredBox(color: _darkBg, child: SizedBox.expand()),
    );
  }

  Widget _chooser() {
    final pad = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: _darkBg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, 16),
          child: Row(children: [
            _darkButton(const Icon(LucideIcons.arrowLeft, size: 20, color: Colors.white), widget.onBack, 'Back'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('AI Cooking Mode', style: ts(12, color: white60)),
                Text(say(_lang, 'What would you like to cook?', 'Ano ang gusto mong lutuin?'), style: ts(15, weight: FontWeight.w700, color: Colors.white)),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            itemCount: recipes.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              if (i == 0) return _suggestedNow();
              final r = recipes[i - 1];
              return Tap(
                scale: 0.97,
                onTap: () => _openAssistant(r.name),
                child: Box(
                  radius: 24,
                  color: Colors.white.withValues(alpha: 0.06),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(16), child: RecipeImage(r.image, width: 64, height: 64, dark: true)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.name, style: ts(15, weight: FontWeight.w700, color: Colors.white)),
                        Text('${formatCookTime(r.totalMinutes)} ·${r.steps.length} steps · ${r.difficulty}', style: ts(12, weight: FontWeight.w600, color: KColors.amber)),
                      ]),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottomNavHeight + 24 + pad.bottom),
          child: Tap(
            onTap: _openAssistant,
            child: Box(
              height: 48,
              radius: 16,
              gradient: brandGradient,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(LucideIcons.mic, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Text('Ask KusinAI', style: ts(14, weight: FontWeight.w600, color: Colors.white)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  /// "Suggested for now": the time and weather, and the dishes that fit them best.
  Widget _suggestedNow() {
    final now = DateTime.now();
    final weather = KitchenContext.latest;
    final picks = suggestDishes(now, weather);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(say(_lang, 'SUGGESTED FOR NOW', 'SWAK NGAYON'), style: ts(11, weight: FontWeight.w700, color: Brand.accentBright, spacing: 0.6)),
        const Spacer(),
        if (_checkingWeather)
          Text(say(_lang, 'Checking the weather…', 'Tinitingnan ang panahon…'), style: ts(11.5, color: white60))
        else if (weather != null)
          Flexible(child: Text('${weather.icon} ${weather.describe(_lang)}${weather.city != null ? ' · ${weather.city}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, weight: FontWeight.w600, color: Colors.white))),
      ]),
      const SizedBox(height: 4),
      Text(contextLine(now, weather, _lang), style: ts(13, color: white70)),
      const SizedBox(height: 10),
      for (final sgt in picks)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Tap(
            scale: 0.97,
            label: sgt.recipe.name,
            onTap: () => _openAssistant(sgt.recipe.name),
            child: Box(
              radius: 22,
              color: Brand.accent.withValues(alpha: 0.14),
              border: Border.all(color: Brand.accent.withValues(alpha: 0.4)),
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(16), child: RecipeImage(sgt.recipe.image, width: 60, height: 60, dark: true)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(sgt.recipe.name, style: ts(15, weight: FontWeight.w600, color: Colors.white)),
                    Text(sgt.reason(_lang), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12, color: white70, height: 1.35)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      const SizedBox(height: 6),
      Text(say(_lang, 'ALL DISHES', 'LAHAT NG ULAM'), style: ts(11, weight: FontWeight.w700, color: white60, spacing: 0.6)),
    ]);
  }
}
