// The full-screen voice assistant: KusinAI listens, thinks, and answers out loud with her
// mouth and the caption synced to the words. Cooking logic lives in logic/cooking_brain.dart.

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter/scheduler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../logic/assistant_text.dart';
import '../logic/assistant_types.dart';
import '../logic/cooking_brain.dart' show say;
import '../logic/gemini_live.dart';
import '../logic/intents.dart' show matchWakeWord;
import '../logic/kitchen_camera.dart';
import '../logic/lang.dart';
import '../logic/platform.dart';
import '../logic/voice.dart';
import '../theme.dart';
import 'assistant_cards.dart';
import 'assistant_visuals.dart';
import 'kusinai_avatar.dart';
import 'ui.dart';

/// Gemini Live hookup: a real-time voice conversation in place of the on-device brain.
class LiveSetup {
  const LiveSetup({required this.instructions, required this.tools, required this.onTool, this.notes, this.cards, this.vocabulary = const []});

  /// Words her hearing should expect (Tagalog cooking words, dish names).
  final List<String> vocabulary;

  /// Her system instructions, built when the session opens.
  final String Function() instructions;
  final List<LiveTool> tools;

  /// Runs a tool call; the card (if any) is shown under her caption.
  final ({Map<String, Object?> result, AssistantCard? card}) Function(String name, Map<String, Object?> args) onTool;

  /// Things the app tells her mid-conversation (e.g. a timer finished): `gemini` goes to Gemini,
  /// `spoken` is said with the phone's voice when Gemini isn't connected.
  final Stream<({String gemini, String spoken})>? notes;

  /// Cards to show that weren't the result of a tool call right away (a recipe once it's written).
  final Stream<AssistantCard>? cards;
}

class VoiceAssistant extends StatefulWidget {
  const VoiceAssistant({
    super.key,
    required this.lang,
    this.initialQuery = '',
    this.greeting,
    this.suggestions,
    required this.recipeName,
    this.stepLabel,
    required this.timer,
    required this.handsFree,
    required this.onToggleHandsFree,
    required this.onQuery,
    required this.onClose,
    this.onBack,
    this.live,
    this.onConversation,
    this.continueIn,
    this.onSeeBadges,
  });

  final Lang lang;

  /// Text heard right after the wake word — answered immediately instead of listening first.
  final String initialQuery;

  /// Spoken when the session opens (then KusinAI starts listening).
  final AssistantReply? greeting;

  /// Quick phrases shown while idle (defaults to cooking commands).
  final List<String>? suggestions;
  final String recipeName;
  final String? stepLabel;
  final TimerView timer;
  final bool handsFree;
  final VoidCallback onToggleHandsFree;
  final AssistantReply Function(String text) onQuery;
  final VoidCallback onClose;

  /// Leaves AI Cooking mode (the header's back arrow).
  final VoidCallback? onBack;

  /// When set (and the build has a Gemini key), she talks through Gemini Live.
  final LiveSetup? live;

  /// Each answer to something the cook said (typed, spoken, or through Gemini Live), so the
  /// conversation can be picked up again later.
  final ValueChanged<AssistantReply>? onConversation;

  /// After switching language: where the conversation was, said again in the new language.
  final AssistantReply Function(Lang lang)? continueIn;

  /// Opens the profile's badges, from the "dish is ready" card.
  final VoidCallback? onSeeBadges;

  @override
  State<VoiceAssistant> createState() => _VoiceAssistantState();
}

class _VoiceAssistantState extends State<VoiceAssistant> with SingleTickerProviderStateMixin {
  Phase _phase = Phase.idle;
  String _transcript = '';
  String _interim = '';
  AssistantReply? _reply;
  int _wordAt = -1;
  String? _notice;
  bool _typing = false;
  final _typed = TextEditingController();

  // Loudness: a target set by the mic or the speaking animation, eased into `level` every frame
  final _level = ValueNotifier<double>(0);
  final _viseme = ValueNotifier<Viseme>(Viseme.rest);
  double _levelTarget = 0;
  bool _micLive = false;
  late final Ticker _ticker;

  bool _alive = true;
  // Every new turn (listen / answer) bumps this so stale async work can bail out
  int _turn = 0;
  Recognizer? _rec;

  // Conversation mode (on-device brain): the mic stays on for the whole session. She listens
  // again after every answer and while she talks (so the cook can cut in by voice). Paused by
  // tapping the mic while she's listening, or by typing.
  bool _conversing = true;
  Recognizer? _barge;
  Timer? _turnEnd;
  int _recFailures = 0;
  WakeWordListener? _wake;

  // Gemini Live (null when off, still connecting, or after it failed — then the on-device brain answers)
  GeminiLiveSession? _live;
  bool _liveConnecting = false;
  bool _liveSpeaking = false;

  /// The cook has said something to Gemini Live (so her replies are a conversation worth resuming).
  bool _cookSpoke = false;
  StreamSubscription<({String gemini, String spoken})>? _notesSub;
  StreamSubscription<AssistantCard>? _cardsSub;

  // The kitchen camera (Gemini Live only): she sees what the cook points it at
  KitchenCamera? _camera;
  CameraController? _preview;
  bool _cameraOpening = false;

  Lang get _lang => widget.lang;

  @override
  void initState() {
    super.initState();
    _typed.addListener(() => setState(() {}));
    _ticker = createTicker(_tickLevel)..start();
    _notesSub = widget.live?.notes?.listen((note) {
      if (_live != null) {
        _live!.sendText(note.gemini);
      } else if (!_liveConnecting) {
        _deliver(AssistantReply(note.spoken), listenAfter: _phase == Phase.listening);
      }
    });
    _cardsSub = widget.live?.cards?.listen((card) => _set(() => _reply = AssistantReply(_reply?.speech ?? '', card: card)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.live != null && geminiLiveAvailable) {
        _startLive();
      } else if (widget.initialQuery.trim().isNotEmpty) {
        _handleQuery(widget.initialQuery.trim());
      } else if (widget.greeting != null) {
        _deliver(widget.greeting!, listenAfter: true);
      } else {
        _startListening();
      }
    });
  }

  @override
  void didUpdateWidget(VoiceAssistant old) {
    super.didUpdateWidget(old);
    // Switching language: she confirms in the new language, then listens with that language's recognizer
    if (old.lang != widget.lang && _live != null) {
      final fil = widget.lang == Lang.fil;
      _live!.sendText(
          '[The cook switched the app to ${fil ? 'Filipino' : 'English'}. From now on speak ${fil ? 'Tagalog / Taglish' : 'English'}. Confirm it in a few words, then carry on from exactly where you were: say again, in the new language, the current step or what you last asked or suggested.]');
    } else if (old.lang != widget.lang && !_liveConnecting) {
      _stopListening();
      _set(() {
        _transcript = '';
        _notice = null;
      });
      // She confirms, then picks up where the conversation was, in the new language
      final next = widget.continueIn?.call(widget.lang);
      final switched = uiText(widget.lang)['switched']!;
      _deliver(next == null ? AssistantReply(switched) : AssistantReply('$switched ${next.speech}', card: next.card), listenAfter: true);
    }
    if (old.handsFree != widget.handsFree || old.lang != widget.lang) _syncWakeWord();
  }

  @override
  void dispose() {
    _alive = false;
    _notesSub?.cancel();
    _cardsSub?.cancel();
    _camera?.close();
    _camera = null;
    _live?.close();
    _live = null;
    _stopListening();
    stopSpeaking();
    _wake?.stop();
    _ticker.dispose();
    _typed.dispose();
    _level.dispose();
    _viseme.dispose();
    super.dispose();
  }

  /// setState that's safe from speech and recognition callbacks arriving after the assistant closed.
  void _set(VoidCallback fn) {
    if (mounted && _alive) setState(fn);
  }

  void _setPhase(Phase p) {
    _set(() => _phase = p);
    _syncWakeWord();
  }

  /// "Hello KusinAI" keeps working while the assistant is open and waiting.
  void _syncWakeWord() {
    // With Gemini Live the mic is open the whole time
    final want = widget.handsFree && _phase == Phase.idle && _alive && _live == null && !_liveConnecting;
    if (want && _wake == null) {
      _wake = WakeWordListener(_lang, (followUp) {
        _wake = null;
        if (followUp.isNotEmpty) {
          _handleQuery(followUp);
        } else {
          _startListening();
        }
      });
    } else if (!want && _wake != null) {
      _wake!.stop();
      _wake = null;
    } else if (want && _wake != null && _wake!.lang != _lang) {
      _wake!.stop();
      _wake = null;
      _syncWakeWord();
    }
  }

  void _stopListening() {
    _turnEnd?.cancel();
    _rec?.abort();
    _rec = null;
    _barge?.abort();
    _barge = null;
    _micLive = false;
  }

  Future<void> _deliver(AssistantReply answer, {bool listenAfter = false}) async {
    final myTurn = ++_turn;
    _set(() {
      _reply = answer;
      _wordAt = -1;
    });
    _setPhase(Phase.speaking);
    final spoken = speak(answer.speech, _lang, onWord: (i) => _set(() => _wordAt = i), onViseme: (v) {
      if (_alive) _viseme.value = v;
    });
    if (_conversing && !_typing && _live == null && !answer.close && isPhone) _listenForInterruption(myTurn, answer.speech);
    await spoken;
    if (!_alive || _turn != myTurn) return;
    _stopListening();

    if (answer.close) {
      Timer(const Duration(milliseconds: 400), () {
        if (_alive) widget.onClose();
      });
    } else if (listenAfter || (_conversing && !_typing && _live == null)) {
      _startListening();
    } else {
      _setPhase(Phase.idle);
    }
  }

  // -------------------------------------------------------------------------
  // Gemini Live
  // -------------------------------------------------------------------------

  /// When Gemini last reconnected by itself, so a connection that keeps failing doesn't loop.
  DateTime? _lastReconnect;

  /// Opens Gemini Live. With [reconnect], the connection dropped mid-conversation: she picks up
  /// where they were (on the next model if the last one ran out), without greeting again.
  Future<void> _startLive({bool reconnect = false}) async {
    final t = uiText(_lang);
    final setup = widget.live!;
    final session = GeminiLiveSession(
      systemInstruction: setup.instructions(),
      tools: setup.tools,
      vocabulary: setup.vocabulary,
      onTool: (name, args) {
        final out = setup.onTool(name, args);
        // Back to the menu clears the old dish's card, even when there's no new card to show
        if (out.card != null || name == 'back_to_menu') _set(() => _reply = AssistantReply(_reply?.speech ?? '', card: out.card));
        return out.result;
      },
    );
    session.onUserText = (text) => _set(() {
          _transcript = text;
          _notice = null;
          _cookSpoke = true;
        });
    session.onReplyStart = () => _set(() {
          _reply = AssistantReply('', card: _reply?.card);
          _wordAt = -1;
        });
    session.onReplyText = (text) {
      _set(() => _reply = AssistantReply(text, card: _reply?.card));
      // Her answers to the cook (not her opening hello) can be picked up again from Home
      if (_cookSpoke) widget.onConversation?.call(_reply!);
    };
    session.onSpeaking = (speaking) {
      _liveSpeaking = speaking;
      _syncLivePhase();
    };
    session.onMicLevel = (l) {
      _micLive = true;
      if (_phase == Phase.listening) _levelTarget = l;
    };
    session.onViseme = (v) {
      if (_alive) _viseme.value = v;
    };
    session.onError = (message) {
      if (!_alive || _live != session) return;
      // Carry on with the phone's speech recognition and the on-device brain
      _closeCamera();
      _live = null;
      _liveSpeaking = false;
      _viseme.value = Viseme.rest;
      debugPrint('Gemini Live lost: $message');
      // Reconnect once by itself (at most once a minute), on another model if this one ran out
      final last = _lastReconnect;
      if (last == null || DateTime.now().difference(last) > const Duration(minutes: 1)) {
        _lastReconnect = DateTime.now();
        _startLive(reconnect: true);
        return;
      }
      _set(() => _notice = uiText(_lang)['liveLost']);
      _setPhase(Phase.idle);
    };

    _liveConnecting = true;
    _set(() {
      _notice = t['liveConnecting'];
      final card = widget.greeting?.card;
      if (card != null && !reconnect) _reply = AssistantReply('', card: card);
    });
    _setPhase(Phase.thinking);
    try {
      await session.start();
    } catch (e) {
      _liveConnecting = false;
      session.close();
      if (!_alive) return;
      if (reconnect) {
        // Couldn't get back on: carry on with the phone's voice
        debugPrint('Gemini Live reconnect failed: $e');
        _set(() => _notice = t['liveLost']);
        _setPhase(Phase.idle);
        return;
      }
      final micBlocked = e is LiveError && e.message == 'mic';
      // Firebase App Check refused the app (e.g. the debug token isn't registered): worth saying, since
      // without Gemini Live she can't hear the cook over her own voice
      final appCheck = '$e'.contains('app_check') || '$e'.contains('attestation');
      // Otherwise falling back to the phone's voice happens quietly; a blocked mic needs the cook's help
      if (!micBlocked) debugPrint('Gemini Live failed: $e');
      _set(() {
        _notice = micBlocked
            ? t['micBlocked']
            : appCheck
                ? 'Live voice is off (App Check). Interrupting her works best with Live on.'
                : null;
        if (micBlocked) _typing = true;
      });
      if (widget.initialQuery.trim().isNotEmpty) {
        _handleQuery(widget.initialQuery.trim());
      } else if (widget.greeting != null) {
        _deliver(widget.greeting!, listenAfter: !micBlocked);
      } else {
        _setPhase(Phase.idle);
      }
      return;
    }
    _liveConnecting = false;
    if (!_alive) {
      session.close();
      return;
    }
    _live = session;
    _wake?.stop();
    _wake = null;
    _set(() => _notice = null);
    _syncLivePhase();

    final query = widget.initialQuery.trim();
    if (reconnect) {
      session.sendText("[The connection dropped for a moment and is back. Don't greet again: say in one short sentence that you're back, then carry on where you left off (see the session state).]");
    } else if (query.isNotEmpty) {
      _set(() => _transcript = query);
      session.sendText(query);
    } else {
      session.sendText(widget.greeting?.card is RecipeCard
          ? '[The cook just opened AI Cooking Mode for ${widget.recipeName}. Greet them in one or two sentences as KusinAI, then ask if they want the ingredients first or are ready to start.]'
          : widget.greeting?.card is StepCard
          ? '[The cook came back to continue cooking ${widget.recipeName}. Welcome them back in one sentence and remind them of the current step (see the session state).]'
          : '[The cook just opened AI Cooking Mode. Greet them as KusinAI in two or three short sentences: mention the time and the weather briefly (see RIGHT NOW), and suggest the dishes that fit them, with one short reason. They can tap a dish on screen or name another.]');
    }
  }

  /// Turns the kitchen camera on or off; Gemini is told, and gets a picture about once a second.
  Future<void> _toggleCamera() async {
    if (_camera != null) return _closeCamera(tell: true);
    final live = _live;
    if (live == null) return;
    final cam = KitchenCamera(onFrame: (jpeg) => _live?.sendImage(jpeg));
    _camera = cam;
    _set(() => _cameraOpening = true);
    try {
      final c = await cam.open();
      if (!_alive || _camera != cam) {
        cam.close();
        return;
      }
      _set(() {
        _preview = c;
        _cameraOpening = false;
        _notice = null;
      });
      live.sendText('[The cook turned the camera on. You now get a picture from it about once a second. In a few words, say you can see their kitchen now.]');
    } catch (_) {
      cam.close();
      if (_camera == cam) _camera = null;
      _set(() {
        _cameraOpening = false;
        _preview = null;
        _notice = say(_lang, "Couldn't open the camera. Check that KusinAI is allowed to use it.", 'Hindi mabuksan ang camera. Payagan ang KusinAI na gamitin ito.');
      });
    }
  }

  void _closeCamera({bool tell = false}) {
    final cam = _camera;
    if (cam == null) return;
    _camera = null;
    cam.close();
    _set(() {
      _preview = null;
      _cameraOpening = false;
    });
    if (tell) _live?.sendText('[The cook turned the camera off. You no longer see the kitchen.]');
  }

  /// What the camera sees, with KusinAI small in the corner (she still talks and moves her mouth).
  Widget _cameraView(CameraController c) {
    final size = c.value.previewSize ?? const Size(640, 480);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: SizedBox(
        height: 250,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(fit: StackFit.expand, children: [
            FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: size.height, height: size.width, child: CameraPreview(c))),
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Looping(
                    duration: const Duration(milliseconds: 1200),
                    reverse: true,
                    builder: (context, t, child) => Opacity(opacity: 0.4 + 0.6 * t, child: child),
                    child: const Box(width: 7, height: 7, radius: 3.5, color: Color(0xFFFF453A)),
                  ),
                  const SizedBox(width: 6),
                  Text(say(_lang, 'KusinAI can see', 'Nakikita ni KusinAI'), style: ts(11.5, weight: FontWeight.w600, color: Colors.white)),
                ]),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 4,
              child: IgnorePointer(child: KusinAIAvatar(mood: AvatarMood.values.byName(_phase.name), viseme: _viseme, level: _level, size: 92)),
            ),
          ]),
        ),
      ),
    );
  }

  void _syncLivePhase() {
    final live = _live;
    if (live == null || !_alive) return;
    _setPhase(_liveSpeaking ? Phase.speaking : (live.muted ? Phase.idle : Phase.listening));
  }

  Future<void> _handleQuery(String text) async {
    final live = _live;
    if (live != null) {
      live.stopTalking();
      _set(() {
        _transcript = text;
        _notice = null;
      });
      live.sendText(text);
      return;
    }
    if (_liveConnecting) return;
    _stopListening();
    stopSpeaking();
    final myTurn = ++_turn;
    _set(() {
      _transcript = text;
      _interim = '';
      _reply = null;
      _notice = null;
    });
    _setPhase(Phase.thinking);
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!_alive || _turn != myTurn) return;
    final answer = widget.onQuery(text);
    widget.onConversation?.call(answer);
    _deliver(answer);
  }

  void _startListening() {
    _stopListening();
    stopSpeaking();
    _wake?.stop();
    _wake = null;
    _viseme.value = Viseme.rest;
    _set(() {
      _notice = null;
      _transcript = '';
      _interim = '';
    });
    // In conversation mode one long dictation session covers the quiet stretches (fewer restarts
    // and start beeps); the cook's turn ends as soon as they pause (see _endTurnSoon)
    final rec = Recognizer(continuous: _conversing, interim: true, lang: _lang);
    _listenWith(rec);
    rec.start();
  }

  /// Makes [rec] the cook's turn: what it hears is shown, then answered when they stop talking.
  /// [echo] holds her own words when the cook talked over her, so they're left out of the query.
  void _listenWith(Recognizer rec, {Set<String> echo = const {}}) {
    final myTurn = ++_turn;
    _rec = rec;
    _setPhase(Phase.listening);

    var finalText = '';
    // "Hello KusinAI" was said this turn (alone, she answers "Yes?" and listens for the question)
    var woke = false;
    rec.onResult = (raw, isFinal) {
      if (_rec != rec) return;
      _recFailures = 0;
      // "Hello KusinAI, is pork safe pink?" → just the question
      final afterWake = matchWakeWord(raw);
      if (afterWake != null) woke = true;
      final text = _dropEcho(afterWake ?? raw, echo);
      if (isFinal) {
        finalText = text;
        _set(() {
          _transcript = text;
          _interim = '';
        });
        rec.stop();
      } else {
        _set(() => _interim = text);
        _endTurnSoon(rec);
      }
    };
    rec.onVolume = (l) {
      _micLive = true;
      _levelTarget = l;
    };
    rec.onError = (error) {
      final t = uiText(_lang);
      if (error == 'not-allowed') {
        _conversing = false;
        _set(() {
          _typing = true;
          _notice = t['micBlocked'];
        });
      } else if (error == 'no-speech') {
        // In conversation mode a silent turn just listens again
        if (!_conversing) _set(() => _notice = t['noSpeech']);
      } else if (error == 'language-not-supported') {
        _conversing = false;
        _set(() => _notice = t['noRecognition']);
      } else {
        _recFailures++;
      }
    };
    rec.onEnd = () {
      if (_rec != rec || !_alive || _turn != myTurn) return;
      _rec = null;
      _turnEnd?.cancel();
      _micLive = false;
      // A partial result counts if the recognizer never marked it final
      final heard = finalText.trim().isNotEmpty ? finalText.trim() : _interim.trim();
      // Just "Hello KusinAI": she answers and waits for the question
      if (heard.isEmpty && woke) {
        _deliver(AssistantReply(say(_lang, 'Yes? What would you like to know?', 'Ano yun? Ano ang gusto mong malaman?')), listenAfter: true);
        return;
      }
      // A bare "stop" / "teka" only quiets her
      final onlyStop = _words(heard).every(_stopWords.contains);
      if (heard.isNotEmpty && !onlyStop) {
        _handleQuery(heard);
      } else if (_conversing && !_typing && _live == null && _recFailures < 5) {
        // Nobody spoke: keep listening (a short gap lets the recognizer reset)
        Timer(const Duration(milliseconds: 300), () {
          if (_alive && _turn == myTurn && _rec == null && _phase == Phase.listening) _startListening();
        });
      } else {
        _recFailures = 0;
        _setPhase(Phase.idle);
      }
    };
  }

  /// Ends the cook's turn once they've paused for a moment (dictation sessions don't end on their own).
  void _endTurnSoon(Recognizer rec) {
    _turnEnd?.cancel();
    _turnEnd = Timer(const Duration(milliseconds: 1400), () {
      if (_rec == rec) rec.stop();
    });
  }

  /// While she talks the mic stays on, so the cook can cut in by voice. Her own voice comes back
  /// through the mic too, so only words she isn't saying, "stop" / "teka", or her name count.
  void _listenForInterruption(int myTurn, String speech) {
    final echo = _words(speechText(speech, _lang)).toSet();
    final rec = Recognizer(continuous: true, interim: true, lang: _lang);
    _barge = rec;
    rec.onResult = (text, isFinal) {
      if (_barge != rec || _turn != myTurn || !_alive) return;
      // Only "Hello KusinAI" (or a clear "stop" / "wait") cuts her off, so kitchen noise, the TV or
      // someone else talking can't. Her own voice saying her name doesn't count (it needs the greeting).
      final heard = _words(text);
      final stop = matchWakeWord(text, greeting: true) != null || heard.any((w) => _stopWords.contains(w) && !echo.contains(w));
      if (!stop) return;
      // The cook is talking: she stops, and this session becomes their turn
      _barge = null;
      stopSpeaking();
      _viseme.value = Viseme.rest;
      _set(() {
        _notice = null;
        _transcript = '';
        _interim = '';
      });
      _listenWith(rec, echo: echo);
      rec.onResult!(text, isFinal);
    };
    rec.onEnd = () {
      if (_barge != rec) return;
      _barge = null;
      // Sessions end on silence: keep listening while she's still talking
      Timer(const Duration(milliseconds: 300), () {
        if (_alive && _turn == myTurn && _phase == Phase.speaking && _barge == null) _listenForInterruption(myTurn, speech);
      });
    };
    rec.start();
  }

  // Clear "stop" words only: everyday words ("na", "tama") would let any talking nearby cut her off
  static const _stopWords = {'stop', 'wait', 'pause', 'teka', 'sandali', 'hinto'};

  static List<String> _words(String text) => text.toLowerCase().split(RegExp(r"[^a-z0-9ñ']+")).where((w) => w.isNotEmpty).toList();

  /// Drops her words from the start of what the mic heard when the cook talked over her.
  static String _dropEcho(String text, Set<String> echo) {
    if (echo.isEmpty) return text;
    final parts = text.trim().split(RegExp(r'\s+'));
    var i = 0;
    while (i < parts.length && _words(parts[i]).every(echo.contains)) {
      i++;
    }
    return parts.skip(i).join(' ');
  }

  /// Level for the mic rings / head bob while speaking, or when no mic level is available.
  void _tickLevel(Duration elapsed) {
    final sec = elapsed.inMilliseconds / 1000;
    switch (_phase) {
      case Phase.speaking:
        _levelTarget = 0.3 + 0.2 * sin(sec * 9) * sin(sec * 2.3) + 0.1 * sin(sec * 17);
      case Phase.thinking:
        _levelTarget = 0.1;
      case Phase.listening:
        if (!_micLive) _levelTarget = 0.18 + 0.12 * sin(sec * 3).abs();
      case Phase.idle:
        _levelTarget = 0;
    }
    _level.value += (_levelTarget - _level.value) * 0.25;
  }

  void _submitTyped() {
    final text = _typed.text.trim();
    if (text.isEmpty) return;
    _handleQuery(text);
    _typed.clear();
  }

  void _onMicTap() {
    final live = _live;
    if (live != null) {
      if (_liveSpeaking) {
        live.stopTalking(); // tap to cut her off; the mic stays open
      } else {
        live.setMuted(!live.muted);
      }
      _syncLivePhase();
      return;
    }
    if (_liveConnecting) return;
    if (_phase == Phase.listening && _transcript.isEmpty && _interim.isEmpty) {
      // Nothing said yet: tapping pauses the conversation until the mic is tapped again
      _conversing = false;
      _stopListening();
      _setPhase(Phase.idle);
    } else if (_phase == Phase.listening) {
      _rec?.stop(); // finish early; the end event processes what was heard
    } else {
      _conversing = true;
      _recFailures = 0;
      _startListening(); // also interrupts her if she's talking
    }
  }

  /// Her answer (words or a card) is showing, so the cook's live words go under it, smaller.
  bool get _hasReplyOnScreen => _reply != null && (_reply!.speech.isNotEmpty || (_reply!.card != null && _reply!.card is! StepCard));

  void _toggleTyping() {
    if (_live != null || _liveConnecting) {
      _set(() => _typing = !_typing);
      return;
    }
    _stopListening();
    _set(() => _typing = !_typing);
    _setPhase(Phase.idle);
  }

  @override
  Widget build(BuildContext context) {
    final t = uiText(_lang);
    final pad = MediaQuery.paddingOf(context);
    final chips = widget.suggestions ?? defaultSuggestions(_lang);
    final phaseKey = switch (_phase) { Phase.listening => 'listening', Phase.thinking => 'thinking', Phase.speaking => 'speaking', Phase.idle => 'idle' };
    final mood = AvatarMood.values.byName(_phase.name);

    return Material(
      color: Brand.stage,
      child: Stack(children: [
        // Warm dark backdrop
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: Alignment(0, -0.44), radius: 1.2, colors: [Color(0xFF2A2522), Color(0xFF181614), Brand.stage], stops: [0, 0.55, 1]),
            ),
          ),
        ),
        Positioned.fill(child: EdgeGlow(phase: _phase, level: _level)),

        Column(children: [
          // Header
          Padding(
            padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, 0),
            child: Row(children: [
              if (widget.onBack != null) ...[
                RoundButton(label: 'Back', onTap: widget.onBack!, child: const Icon(LucideIcons.arrowLeft, size: 20, color: Colors.white)),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(widget.stepLabel == null ? t['mode']! : '${t['mode']!} · ${widget.stepLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, weight: FontWeight.w600, color: Brand.accentBright, spacing: 0.4)),
                    ),
                    // Gemini Live is connected (noise-suppressed, real-time); without it she uses the
                    // phone's own speech recognition, which copes less well with kitchen noise
                    if (_live != null && !_liveConnecting) ...[
                      const SizedBox(width: 6),
                      Semantics(
                        label: 'Gemini Live connected',
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: const Color(0xFF34C759).withValues(alpha: 0.2), borderRadius: BorderRadius.circular(999)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF34C759), shape: BoxShape.circle)),
                            const SizedBox(width: 4),
                            Text('LIVE', style: ts(10, weight: FontWeight.w700, color: const Color(0xFF34C759), spacing: 0.4)),
                          ]),
                        ),
                      ),
                    ],
                  ]),
                  Text(widget.recipeName, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16, weight: FontWeight.w600, color: Colors.white, height: 1.25)),
                ]),
              ),
              // The running countdown; timers are set by voice ("set the timer" uses the step's time)
              if (widget.timer.active)
                Semantics(
                  label: 'Timer',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: KColors.orange.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(999)),
                    child: Row(children: [
                      const Icon(LucideIcons.timer, size: 12, color: KColors.orange),
                      const SizedBox(width: 4),
                      Text(formatClock(widget.timer.seconds), style: ts(12, weight: FontWeight.w700, color: Colors.white).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    ]),
                  ),
                ),
            ]),
          ),

          // Character (or, with the camera on, what she sees)
          if (_preview case final c?)
            _cameraView(c)
          else
          SizedBox(
            height: 220,
            child: Stack(alignment: Alignment.topCenter, children: [
              ValueListenableBuilder<double>(
                valueListenable: _level,
                builder: (context, l, child) => Transform.scale(scale: 0.95 + 0.23 * l.clamp(0.0, 1.0), child: child),
                child: Container(
                  width: 230,
                  height: 230,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [KColors.orange.withValues(alpha: 0.45), KColors.amber.withValues(alpha: 0.12), KColors.amber.withValues(alpha: 0)], stops: const [0, 0.55, 0.72]),
                  ),
                ),
              ),
              Padding(padding: const EdgeInsets.only(top: 8), child: KusinAIAvatar(mood: mood, viseme: _viseme, level: _level, size: 190)),
            ]),
          ),

          // Conversation
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // What the cook said (shown above her answer once she replies)
                if (_phase != Phase.listening && _transcript.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('“$_transcript”', textAlign: TextAlign.center, style: ts(13, color: white50, style: FontStyle.italic)),
                  ),
                // Her last answer stays on screen while she listens, so the cook can still read it
                if (_reply != null && _reply!.speech.isNotEmpty)
                  SyncedCaption(text: speechText(_reply!.speech, _lang), wordAt: _wordAt, speaking: _phase == Phase.speaking && _live == null),
                // A timer card goes away once the countdown is finished or cancelled
                if (_reply?.card != null && _reply!.card is! StepCard && !(_reply!.card is TimerCard && !widget.timer.active))
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: FadeIn(
                      key: ValueKey(_reply),
                      offset: const Offset(0, 10),
                      delay: const Duration(milliseconds: 150),
                      child: ReplyCard(card: _reply!.card!, timer: widget.timer, lang: _lang, onPick: _handleQuery, onSeeBadges: widget.onSeeBadges),
                    ),
                  ),
                // While listening: the cook's words as they come in (or the "Listening…" prompt) under her answer
                if (_phase == Phase.listening)
                  Padding(
                    padding: EdgeInsets.only(top: _hasReplyOnScreen ? 18 : 0),
                    child: Text.rich(
                      TextSpan(children: [
                        if (_transcript.isEmpty && _interim.isEmpty) TextSpan(text: t['listeningPrompt'], style: TextStyle(color: Colors.white.withValues(alpha: 0.75))),
                        TextSpan(text: _transcript),
                        if (_interim.isNotEmpty) TextSpan(text: ' $_interim', style: TextStyle(color: Colors.white.withValues(alpha: 0.75))),
                      ]),
                      textAlign: TextAlign.center,
                      style: _hasReplyOnScreen
                          ? ts(15, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.9), height: 1.4, style: FontStyle.italic)
                          : ts(21, weight: FontWeight.w600, color: Colors.white, height: 1.35),
                    ),
                  ),
                if (_notice != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_notice!, textAlign: TextAlign.center, style: ts(13, color: KColors.amber, height: 1.5))),
              ]),
            ),
          ),

          // Bottom controls
          Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, pad.bottom + 24 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(children: [
              // Things to say, shown while she waits for the cook
              if ((_phase == Phase.idle || (_phase == Phase.listening && _transcript.isEmpty && _interim.isEmpty)) && !_typing)
                FadeIn(
                  offset: const Offset(0, 10),
                  duration: const Duration(milliseconds: 200),
                  child: SizedBox(
                    height: 32,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: chips.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, i) => GestureDetector(
                        onTap: () => _handleQuery(chips[i]),
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                          ),
                          child: Text('“${chips[i]}”', style: ts(12, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.85))),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_typing)
                FadeIn(
                  offset: const Offset(0, 10),
                  duration: const Duration(milliseconds: 200),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _typed,
                          autofocus: true,
                          style: ts(15, color: Colors.white),
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _submitTyped(),
                          decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: t['typePlaceholder'], hintStyle: ts(15, color: Colors.white.withValues(alpha: 0.75))),
                        ),
                      ),
                      Tap(
                        label: 'Send',
                        onTap: _submitTyped,
                        child: Box(
                          width: 36,
                          height: 36,
                          radius: 12,
                          gradient: _typed.text.trim().isNotEmpty ? brandGradient : null,
                          color: _typed.text.trim().isNotEmpty ? null : Colors.white.withValues(alpha: 0.1),
                          alignment: Alignment.center,
                          child: const Icon(LucideIcons.send, size: 16, color: Colors.white),
                        ),
                      ),
                    ]),
                  ),
                ),
              const SizedBox(height: 16),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 72,
                  child: Column(children: [
                    RoundButton(label: 'Type instead', onTap: _toggleTyping, active: _typing, child: const Icon(LucideIcons.keyboard, size: 19, color: Colors.white)),
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: widget.onToggleHandsFree,
                      child: Text(widget.handsFree ? t['handsFreeOn']! : t['handsFreeOff']!,
                          textAlign: TextAlign.center, style: ts(10, weight: FontWeight.w600, color: widget.handsFree ? const Color(0xFF81C784) : Colors.white.withValues(alpha: 0.75))),
                    ),
                  ]),
                ),
                Expanded(
                  child: Column(children: [
                    MicButton(phase: _phase, level: _level, onTap: _onMicTap),
                    const SizedBox(height: 8),
                    Text(t[phaseKey]!, style: ts(13, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.9))),
                  ]),
                ),
                // The camera (Gemini Live on a phone); otherwise balances the keyboard button so the mic stays centered
                SizedBox(
                  width: 72,
                  child: _live != null && isPhone
                      ? Column(children: [
                          RoundButton(
                            label: _camera != null ? 'Turn the camera off' : 'Show KusinAI with the camera',
                            onTap: _cameraOpening ? () {} : _toggleCamera,
                            active: _camera != null,
                            child: _cameraOpening
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : Icon(_camera != null ? LucideIcons.cameraOff : LucideIcons.camera, size: 19, color: Colors.white),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _camera != null ? say(_lang, 'Camera on', 'Bukas') : say(_lang, 'Show her', 'Ipakita'),
                            textAlign: TextAlign.center,
                            style: ts(10, weight: FontWeight.w600, color: _camera != null ? const Color(0xFF81C784) : Colors.white.withValues(alpha: 0.75)),
                          ),
                        ])
                      : null,
                ),
              ]),
            ]),
          ),
        ]),
      ]),
    );
  }
}
