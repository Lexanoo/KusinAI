// The dish being cooked right now, kept outside AI Cooking mode so you can leave and come back
// ("Continue cooking" on Home), even after closing the app. It also runs the kitchen timer, so a
// timer keeps counting (and alerts you) while you're on another screen.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/recipe_data.dart';
import 'assistant_types.dart';
import 'auth.dart';
import 'cloud.dart';
import 'cooking_brain.dart';
import 'lang.dart';
import 'notify.dart';

class CookingSession extends ChangeNotifier {
  CookingSession._();
  static final instance = CookingSession._();

  /// Each account on the phone has its own dish in progress.
  static String get _key => 'kusinai-session-${auth.user?.email ?? 'guest'}';

  CookingState? _state;
  DateTime? _timerEnd;
  int _timerTotal = 0;
  Timer? _tick;

  /// AI Cooking mode handles a finished timer itself (she says it out loud) while it's open.
  void Function()? onTimerDone;

  CookingState? get state => _state;

  /// The countdown, as the cooking brain and the cards see it.
  TimerView get timer {
    final end = _timerEnd;
    if (end == null) return TimerView(total: _timerTotal);
    final left = (end.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    return left > 0 ? TimerView(seconds: left, total: _timerTotal, active: true) : TimerView(total: _timerTotal);
  }

  /// The dish to offer under "Continue cooking": one chosen with KusinAI and not finished yet.
  CookingState? get resumable {
    final s = _state;
    final r = s?.recipe;
    if (s == null || r == null) return null;
    return s.done.length >= r.steps.length ? null : s;
  }

  AssistantReply? _chat;

  /// The last thing KusinAI said in a conversation that hasn't picked a dish yet, so Home can
  /// offer to carry on talking ("Continue with KusinAI"). Kept while the app is open.
  AssistantReply? get chat => _state?.recipe == null ? _chat : null;

  void rememberChat(AssistantReply reply) {
    if (reply.speech.trim().isEmpty) return;
    _chat = reply;
    notifyListeners();
  }

  void forgetChat() {
    _chat = null;
    notifyListeners();
  }

  /// Records where the cook is. A session without a dish (back to choosing) ends it.
  void update(CookingState s) {
    if (s.recipe == null) {
      end();
      return;
    }
    final switched = _state?.recipe?.id != s.recipe!.id;
    _state = s;
    _chat = null; // the conversation became cooking a dish
    if (switched) _stopTimer();
    _save();
    notifyListeners();
  }

  void end() {
    _state = null;
    _stopTimer();
    _save();
    notifyListeners();
  }

  void startTimer(int seconds) {
    if (Prefs.notifications) requestNotificationPermission();
    clearTimerNotification(); // the last "Timer's up" is old news
    _timerEnd = DateTime.now().add(Duration(seconds: seconds));
    _timerTotal = seconds;
    _runTicker();
    _save();
    notifyListeners();
  }

  void cancelTimer() {
    _stopTimer();
    _save();
    notifyListeners();
  }

  void _stopTimer() {
    clearTimerNotification();
    _tick?.cancel();
    _tick = null;
    _timerEnd = null;
  }

  void _runTicker() {
    _tick?.cancel();
    var last = timer.seconds;
    _tick = Timer.periodic(const Duration(milliseconds: 250), (t) {
      final now = timer;
      if (now.seconds != last) {
        last = now.seconds;
        notifyListeners();
      }
      if (!now.active) {
        t.cancel();
        _timerEnd = null;
        _save();
        notifyListeners();
        _finished();
      }
    });
  }

  Future<void> _finished() async {
    final handler = onTimerDone;
    if (handler != null) {
      handler();
      return;
    }
    // Not in AI Cooking mode: a phone notification, even with the app open
    notifyTimerDone(_state?.recipe?.name, Prefs.lang, evenInForeground: true);
    for (var i = 0; i < 3; i++) {
      HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  // Saved between launches -------------------------------------------------

  void _save() {
    final s = _state;
    final saved = s?.recipe == null
        ? ''
        : jsonEncode({
            'id': s!.recipe!.id,
            'step': s.step,
            'done': s.done,
            'tip': s.tipIndex,
            'timerEnd': _timerEnd?.millisecondsSinceEpoch,
            'timerTotal': _timerTotal,
          });
    Prefs.setString(_key, saved);
    Cloud.pushSession(saved);
  }

  /// The saved session as it stands, so ending it can be undone with [restore].
  String? snapshot() => Prefs.string(_key);

  void restore(String saved) {
    Prefs.setString(_key, saved);
    Cloud.pushSession(saved);
    load();
  }

  /// Swaps to the signed-in account's own dish in progress (call after signing in or out), so one
  /// cook never sees, or syncs up, another's.
  void reloadForAccount() {
    _state = null;
    _chat = null;
    _timerTotal = 0;
    _stopTimer();
    notifyListeners();
    load();
  }

  /// Restores the last session (call once Prefs are loaded).
  void load() {
    final raw = Prefs.string(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final recipe = recipes.where((r) => r.id == m['id']).firstOrNull;
      if (recipe == null) return;
      _state = CookingState(
        recipe: recipe,
        step: (m['step'] as int).clamp(0, recipe.steps.length - 1),
        done: [for (final d in (m['done'] as List)) d as int],
        tipIndex: m['tip'] as int? ?? 0,
      );
      _timerTotal = m['timerTotal'] as int? ?? 0;
      final end = m['timerEnd'] as int?;
      if (end != null && DateTime.fromMillisecondsSinceEpoch(end).isAfter(DateTime.now())) {
        _timerEnd = DateTime.fromMillisecondsSinceEpoch(end);
        _runTicker();
      }
      notifyListeners();
    } catch (_) {
      Prefs.setString(_key, '');
    }
  }
}
