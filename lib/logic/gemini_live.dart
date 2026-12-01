// Gemini Live: real-time voice conversation with KusinAI, through Firebase AI Logic. The mic
// streams 16 kHz PCM up, Gemini's voice streams 24 kHz PCM back, and Gemini can call the app's
// cooking tools (next step, timers, picking a dish). Requests go through the app's Firebase
// project and carry the signed-in user's Firebase Auth token, so no Gemini key ships in the app.
// When nobody is signed in (or Firebase isn't set up) the assistant uses the on-device brain.

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:record/record.dart' hide IosAudioCategory;

import 'intents.dart' show Viseme;
import 'lang.dart';
import 'platform.dart';

/// Override with `--dart-define=GEMINI_LIVE_MODEL=...` when Google ships a newer Live model.
const _model = String.fromEnvironment('GEMINI_LIVE_MODEL', defaultValue: 'gemini-3.8-live');

/// The Live models to try, best first; all are on the free tier and all have the same voices
/// (Aoede, Kore, Leda, Zephyr), so KusinAI sounds the same whichever one answers. When one can't
/// connect (e.g. its free-tier limit is used up), the next one is tried.
final liveModels = [
  _model,
  for (final m in ['gemini-3.8-live', 'gemini-3.8-live-extended-thinking', 'gemini-3.1-flash-live-preview', 'gemini-2.5-flash-native-audio-preview-12-2025'])
    if (m != _model) m,
];

/// A model that failed is skipped for a while, so the next session goes straight to one that works.
final _resting = <String, DateTime>{};
const _restFor = Duration(minutes: 10);

/// The models to try now: the ones not resting, in order (or all of them if every one is resting).
List<String> modelsToTry([DateTime? now]) {
  final t = now ?? DateTime.now();
  final ready = [for (final m in liveModels) if (!(_resting[m]?.isAfter(t) ?? false)) m];
  return ready.isEmpty ? liveModels : ready;
}

/// Marks [model] as failed so it's skipped for the next 10 minutes.
void restModel(String model, [DateTime? now]) => _resting[model] = (now ?? DateTime.now()).add(_restFor);

/// Forgets which models failed (for tests).
void resetModelRest() => _resting.clear();

/// What the cook's speech is transcribed with. Gemini's docs list a word list (speech biasing)
/// and language codes for transcription, but Firebase may not pass them on: each session starts
/// with the fullest setup that worked last time, dropping a level if Gemini refuses it.
enum _Hearing { tagalogWordsAndLanguages, tagalogWords, plain }

_Hearing _hearing = _Hearing.tagalogWordsAndLanguages;

class _CookTranscription extends AudioTranscriptionConfig {
  _CookTranscription(this.words, {required this.languages});
  final List<String> words;
  final bool languages;

  @override
  Map<String, Object?> toJson() => {
        // The cook speaks English or Tagalog (Filipino), nothing else
        if (languages) 'language_codes': ['en-US', 'fil-PH'],
        if (words.isNotEmpty) 'custom_vocabulary': words,
      };
}

/// A female prebuilt voice — KusinAI is a girl. Others: Kore, Leda, Zephyr.
const defaultLiveVoice = String.fromEnvironment('GEMINI_VOICE', defaultValue: 'Aoede');

/// Gemini's female voices the cook can pick from (the same voice speaks English and Tagalog).
const liveVoices = ['Aoede', 'Kore', 'Leda', 'Zephyr'];

/// Gemini Live is for signed-in users: Firebase must be set up and someone signed in.
bool get geminiLiveAvailable {
  // Gemini's voice is played through flutter_pcm_sound, which only exists on phones
  if (!isPhone) return false;
  try {
    return Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null;
  } catch (_) {
    return false; // Firebase not initialised (e.g. in tests)
  }
}

/// English and Tagalog are written in Latin letters only. Gemini's speech-to-text guesses the
/// language on its own (this SDK can't lock it), so words it heard as Hindi, Chinese, Arabic,
/// Korean... are dropped from the captions. Accents (ñ, é), numbers and punctuation are kept.
String latinOnly(String text) => text
    .replaceAll(RegExp(r'[^\p{Script=Latin}\p{Script=Common}\p{Script=Inherited}]', unicode: true), '')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

const _inRate = 16000;
const _outRate = 24000;

/// A tool Gemini can call.
class LiveTool {
  const LiveTool(this.name, this.description, [this.parameters = const {}]);
  final String name;
  final String description;

  /// The arguments, all required.
  final Map<String, Schema> parameters;

  FunctionDeclaration get declaration => FunctionDeclaration(name, description, parameters: parameters);
}

/// One live conversation. Call [start], then [close] when the assistant is dismissed.
class GeminiLiveSession {
  GeminiLiveSession({required this.systemInstruction, required this.tools, required this.onTool, this.vocabulary = const []});

  final String systemInstruction;
  final List<LiveTool> tools;

  /// Tagalog cooking words and dish names, so her hearing expects them (sibuyas, not "see bias").
  final List<String> vocabulary;

  /// The model this session is talking to, once connected.
  String? model;

  /// Runs a tool and returns its JSON result for Gemini.
  final Map<String, Object?> Function(String name, Map<String, Object?> args) onTool;

  /// What the cook is saying (grows while they talk).
  void Function(String text)? onUserText;

  /// What KusinAI is saying (grows as she talks); a new reply starts with [onReplyStart].
  void Function(String text)? onReplyText;
  void Function()? onReplyStart;

  /// true while her voice is playing.
  void Function(bool speaking)? onSpeaking;

  /// Microphone loudness, 0–1.
  void Function(double level)? onMicLevel;

  /// Mouth shape while she talks, from the loudness of her voice.
  void Function(Viseme v)? onViseme;

  /// The connection failed or ended; [message] says why.
  void Function(String message)? onError;

  LiveSession? _session;
  StreamSubscription<LiveServerResponse>? _sub;
  final AudioRecorder _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _micSub;
  bool _closed = false;
  bool _muted = false;

  String _userText = '';
  String _replyText = '';
  bool _inReply = false;

  // Playback: audio is queued ahead of the speaker, so mouth shapes are scheduled on a wall clock
  bool _speaking = false;
  bool _turnDone = false;
  bool _skipTurn = false;
  DateTime _playheadEnd = DateTime.now();
  final List<({DateTime at, Viseme v})> _mouth = [];
  Timer? _mouthClock;
  Future<void> _audioOp = Future.value();

  bool get muted => _muted;

  /// Connects, configures the session and opens the mic. Throws if Gemini can't be reached.
  Future<void> start() async {
    if (FirebaseAuth.instance.currentUser == null) throw const LiveError('signed-out');
    if (!await _rec.hasPermission()) throw const LiveError('mic');

    // Try each model in turn (same voice on all of them); for each, the fullest hearing setup first
    final deadline = DateTime.now().add(const Duration(seconds: 40));
    Object? lastError;
    models:
    for (final name in modelsToTry()) {
      for (final hearing in _Hearing.values.skip(_hearing.index)) {
        if (_closed) throw const LiveError('closed');
        if (DateTime.now().isAfter(deadline)) break models;
        try {
          await _connect(name, hearing);
          model = name;
          _hearing = hearing;
          debugPrint('Gemini Live: $name (${hearing.name})');
          lastError = null;
          break models;
        } catch (e) {
          lastError = e;
          debugPrint('Gemini Live: $name (${hearing.name}) failed: $e');
          _dropConnection();
          if (_isAuthProblem(e)) throw LiveError('$e'); // no model will work: don't wait for each one
          if (_isLimit(e)) break; // this model's limit is used up: the next model, not another setup
        }
      }
      if (model == null) restModel(name);
    }
    if (model == null) throw LiveError('${lastError ?? 'no Live model could connect'}');

    await _audio(() async {
      await FlutterPcmSound.setLogLevel(LogLevel.error);
      await FlutterPcmSound.setup(sampleRate: _outRate, channelCount: 1, iosAudioCategory: IosAudioCategory.playAndRecord);
      await FlutterPcmSound.setFeedThreshold(0);
    });
    FlutterPcmSound.setFeedCallback(_onDrained);
    _mouthClock = Timer.periodic(const Duration(milliseconds: 30), (_) => _tickMouth());

    final mic = await _rec.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: _inRate,
      numChannels: 1,
      // Her voice comes out of the speaker; echo cancelling keeps her from hearing (and interrupting) herself
      echoCancel: true,
      noiseSuppress: true,
      autoGain: true,
      androidConfig: AndroidRecordConfig(
        audioSource: AndroidAudioSource.voiceCommunication,
        audioManagerMode: AudioManagerMode.modeInCommunication,
        speakerphone: true,
      ),
    ));
    _micSub = mic.listen(_onMic);
  }

  /// App Check or sign-in refused: every model would fail the same way.
  static bool _isAuthProblem(Object e) {
    final s = '$e'.toLowerCase();
    return s.contains('app_check') || s.contains('attestation') || s.contains('unauthenticated') || s.contains('permission_denied');
  }

  /// The free-tier limit (or quota) for this model is used up.
  static bool _isLimit(Object e) {
    final s = '$e'.toLowerCase();
    return s.contains('quota') || s.contains('resource_exhausted') || s.contains('rate limit') || s.contains('429');
  }

  /// Gives up on a connection attempt without reporting it as the session ending.
  void _dropConnection() {
    _sub?.cancel();
    _sub = null;
    _session?.close();
    _session = null;
  }

  /// Opens one connection and waits for Gemini to accept the setup.
  Future<void> _connect(String name, _Hearing hearing) async {
    // The Gemini Developer API through Firebase AI Logic. The SDK adds the signed-in user's
    // Firebase Auth ID token (and App Check token, if set up) to the connection.
    final live = FirebaseAI.googleAI().liveGenerativeModel(
      model: name,
      systemInstruction: Content.system(systemInstruction),
      tools: [Tool.functionDeclarations([for (final t in tools) t.declaration])],
      liveGenerationConfig: LiveGenerationConfig(
        responseModalities: [ResponseModalities.audio],
        // The cook's chosen voice; every model in [liveModels] has it
        speechConfig: SpeechConfig(voiceName: Prefs.liveVoice ?? defaultLiveVoice),
        inputAudioTranscription: switch (hearing) {
          _Hearing.tagalogWordsAndLanguages => _CookTranscription(vocabulary, languages: true),
          _Hearing.tagalogWords => _CookTranscription(vocabulary, languages: false),
          _Hearing.plain => AudioTranscriptionConfig(),
        },
        outputAudioTranscription: AudioTranscriptionConfig(),
        // Lets a long cooking session run past the audio context limit
        contextWindowCompression: ContextWindowCompressionConfig(slidingWindow: SlidingWindow()),
        // Tuned for a noisy kitchen: a clank, a sizzle or the TV must not count as the cook
        // talking (or cut her off), but when the cook stops talking she answers, even with the
        // noise still going on behind them
        realtimeInputConfig: RealtimeInputConfig(
          automaticActivityDetection: ActivityDetectionConfig(
            startSensitivity: Sensitivity.low, // needs clear speech to start a turn
            endSensitivity: Sensitivity.high, // a pause ends the turn despite the noise
            prefixPaddingMS: 300, // a short bang isn't speech; real speech lasts longer
            silenceDurationMS: 800, // how long a pause ends the cook's turn
          ),
        ),
      ),
    );
    final session = await live.connect().timeout(const Duration(seconds: 10));
    _session = session;

    final ready = Completer<void>();
    _listen(session, ready);
    await ready.future.timeout(const Duration(seconds: 12));
  }

  /// Text from the keyboard, a suggestion chip or the app (e.g. "the timer just finished").
  void sendText(String text) => _send((s) => s.sendTextRealtime(text));

  /// A picture from the kitchen camera, so Gemini can see the food.
  void sendImage(Uint8List jpeg) => _send((s) => s.sendVideoRealtime(InlineDataPart('image/jpeg', jpeg)));

  /// Mutes the mic; Gemini stops hearing the kitchen but can still finish talking.
  void setMuted(bool muted) {
    _muted = muted;
    if (muted) onMicLevel?.call(0);
  }

  /// Silences her current reply (the rest of this turn is dropped).
  void stopTalking() {
    if (!_inReply && !_speaking) return;
    _skipTurn = _inReply;
    _flushAudio();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _mouthClock?.cancel();
    _micSub?.cancel();
    FlutterPcmSound.setFeedCallback(null);
    onViseme?.call(Viseme.rest);
    try {
      await _rec.stop();
    } catch (_) {}
    _rec.dispose();
    _sub?.cancel();
    _session?.close();
    await _audio(FlutterPcmSound.release);
  }

  // -------------------------------------------------------------------------

  void _listen(LiveSession session, Completer<void> ready) {
    _sub = session.receive().listen(
      (response) {
        // The server's first message is "setup complete" (a type the SDK doesn't export)
        if (!ready.isCompleted) ready.complete();
        _onMessage(response.message);
      },
      onError: (Object e) {
        // The server sent a message this SDK version can't parse (e.g. an empty `{}`). The
        // socket is still open, but receive() ends on any error, so skip that message and
        // listen again (the SDK's message stream is a broadcast stream).
        if (!_closed && '$e'.contains('Unhandled format for LiveServerMessage')) {
          _sub?.cancel(); // also stops this stream's onDone from closing the session
          _listen(session, ready);
          return;
        }
        // Refused before the setup was accepted: start() tries the next setup or model
        if (!ready.isCompleted) return ready.completeError(LiveError('$e'));
        _fail('$e');
      },
      onDone: () async {
        if (!ready.isCompleted) return ready.completeError(LiveError('connection closed${await _closeReason(session)}'));
        _fail('connection closed${await _closeReason(session)}');
      },
    );
  }

  /// Why Gemini closed the socket (e.g. "quota exceeded", "invalid argument"), or ''. The SDK only
  /// says it when asked to receive on a closed socket.
  static Future<String> _closeReason(LiveSession s) async {
    try {
      await s.receive().first.timeout(const Duration(milliseconds: 300));
    } catch (e) {
      if ('$e'.contains('closeCode')) return ' ($e)';
    }
    return '';
  }

  /// Sends on the open session; a send after the socket closed is dropped (the close is reported separately).
  void _send(Future<void> Function(LiveSession s) op) {
    final s = _session;
    if (_closed || s == null) return;
    op(s).catchError((Object _) {});
  }

  void _fail(String message) {
    if (_closed) return;
    // Used up its free-tier limit mid-session: the next session starts on another model
    if (model != null && _isLimit(message)) restModel(model!);
    onError?.call(message);
    close();
  }

  /// Audio plugin calls run one at a time (a flush is a release + setup).
  Future<void> _audio(Future<void> Function() op) => _audioOp = _audioOp.then((_) => op()).catchError((Object _) {});

  void _onMic(Uint8List chunk) {
    if (_closed) return;
    final level = _rms(chunk.buffer.asByteData(chunk.offsetInBytes, chunk.lengthInBytes));
    if (!_muted) onMicLevel?.call((level * 4).clamp(0.0, 1.0));
    if (_muted) return;
    _send((s) => s.sendAudioRealtime(InlineDataPart('audio/pcm;rate=$_inRate', chunk)));
  }

  void _onMessage(LiveServerMessage msg) {
    if (msg is LiveServerToolCall) {
      final responses = [
        for (final call in msg.functionCalls ?? const <FunctionCall>[]) FunctionResponse(call.name, _runTool(call.name, call.args), id: call.id),
      ];
      _send((s) => s.sendToolResponse(responses));
      return;
    }
    // A GoingAwayNotice is followed by the socket closing, which is reported through onError
    if (msg is! LiveServerContent) return;

    final heard = msg.inputTranscription?.text;
    if (heard != null && heard.isNotEmpty) {
      if (_inReply || _speaking || _userText.isEmpty) _userText = '';
      _userText += heard;
      final shown = latinOnly(_userText);
      if (shown.isNotEmpty) onUserText?.call(shown);
    }

    if (msg.interrupted == true) {
      // The cook talked over her: drop what's still queued so she stops right away
      _flushAudio();
      _inReply = false;
      _skipTurn = false;
    }

    final parts = msg.modelTurn?.parts;
    if (parts != null && !_skipTurn) {
      for (final p in parts.whereType<InlineDataPart>()) {
        if (p.mimeType.startsWith('audio/')) _play(p.bytes);
      }
    }

    final said = msg.outputTranscription?.text;
    if (said != null && said.isNotEmpty && !_skipTurn) {
      _startReply();
      _replyText += said;
      onReplyText?.call(latinOnly(_replyText));
    }

    if (msg.turnComplete == true) {
      _inReply = false;
      _skipTurn = false;
      _turnDone = true;
      _userText = '';
      if (_mouth.isEmpty && !_speaking) _setSpeaking(false);
    }
  }

  Map<String, Object?> _runTool(String name, Map<String, Object?> args) {
    try {
      return onTool(name, args);
    } catch (e) {
      return {'error': '$e'};
    }
  }

  void _startReply() {
    if (_inReply) return;
    _inReply = true;
    _turnDone = false;
    _replyText = '';
    onReplyStart?.call();
  }

  void _play(Uint8List pcm) {
    if (_closed || pcm.isEmpty) return;
    _startReply();
    _setSpeaking(true);

    // Schedule mouth shapes for this chunk, 60 ms at a time, from when it will actually be heard
    final now = DateTime.now();
    var at = _playheadEnd.isAfter(now) ? _playheadEnd : now;
    final bytes = pcm.buffer.asByteData(pcm.offsetInBytes, pcm.lengthInBytes);
    const window = _outRate * 60 ~/ 1000;
    for (var i = 0; i < bytes.lengthInBytes ~/ 2; i += window) {
      final n = min(window, bytes.lengthInBytes ~/ 2 - i);
      final seg = ByteData.sublistView(bytes, i * 2, (i + n) * 2);
      _mouth.add((at: at, v: _visemeFor(seg)));
      at = at.add(Duration(microseconds: n * 1000000 ~/ _outRate));
    }
    _playheadEnd = at;

    _audio(() => FlutterPcmSound.feed(PcmArrayInt16(bytes: bytes)));
  }

  void _flushAudio() {
    _mouth.clear();
    _playheadEnd = DateTime.now();
    onViseme?.call(Viseme.rest);
    _setSpeaking(false);
    // Setting up again clears whatever was still queued
    _audio(() => FlutterPcmSound.setup(sampleRate: _outRate, channelCount: 1, iosAudioCategory: IosAudioCategory.playAndRecord));
  }

  void _onDrained(int remaining) {
    if (remaining > 0 || _closed) return;
    if (_turnDone || !_inReply) {
      _mouth.clear();
      onViseme?.call(Viseme.rest);
      _setSpeaking(false);
    }
  }

  void _tickMouth() {
    final now = DateTime.now();
    Viseme? latest;
    while (_mouth.isNotEmpty && !_mouth.first.at.isAfter(now)) {
      latest = _mouth.removeAt(0).v;
    }
    if (latest != null) onViseme?.call(latest);
    // Fallback in case the player's "drained" event never arrives
    if (_speaking && _mouth.isEmpty && _turnDone && now.difference(_playheadEnd).inMilliseconds > 400) {
      onViseme?.call(Viseme.rest);
      _setSpeaking(false);
    }
  }

  void _setSpeaking(bool v) {
    if (_speaking == v) return;
    _speaking = v;
    onSpeaking?.call(v);
  }

  /// Root-mean-square loudness of 16-bit little-endian samples, 0–1.
  static double _rms(ByteData d) {
    final n = d.lengthInBytes ~/ 2;
    if (n == 0) return 0;
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final s = d.getInt16(i * 2, Endian.little) / 32768;
      sum += s * s;
    }
    return sqrt(sum / n);
  }

  /// A rough mouth shape from loudness (how open) and zero crossings (bright "ee/s" vs round "oo").
  static Viseme _visemeFor(ByteData d) {
    final level = _rms(d);
    if (level < 0.02) return Viseme.rest;
    final n = d.lengthInBytes ~/ 2;
    var crossings = 0;
    var prev = 0;
    for (var i = 0; i < n; i++) {
      final s = d.getInt16(i * 2, Endian.little);
      if ((s >= 0) != (prev >= 0)) crossings++;
      prev = s;
    }
    final zcr = crossings / n;
    if (zcr > 0.25) return Viseme.s;
    if (level < 0.05) return zcr > 0.12 ? Viseme.l : Viseme.m;
    if (zcr > 0.12) return Viseme.e;
    if (level > 0.15) return Viseme.a;
    return zcr < 0.05 ? Viseme.u : Viseme.o;
  }
}

class LiveError implements Exception {
  const LiveError(this.message);
  final String message;

  @override
  String toString() => message;
}
