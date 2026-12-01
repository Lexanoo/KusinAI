// KusinAI's voice: text-to-speech with word and mouth-shape callbacks, speech recognition,
// and the optional (build-time) Google Cloud voice for a native Filipino accent on any phone.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'intents.dart';
import 'lang.dart';

export 'intents.dart' show Viseme, speechText;

// ---------------------------------------------------------------------------
// Device voices — KusinAI is a girl: always prefer a female voice, then the most natural one
// ---------------------------------------------------------------------------

class DeviceVoice {
  const DeviceVoice({required this.name, required this.locale, this.quality = '', this.networked = false, this.gender = ''});
  final String name;
  final String gender;
  final String locale;
  final String quality;
  final bool networked;

  String get tag => locale.replaceAll('_', '-').toLowerCase();
}

final _femaleVoice = RegExp(r'blessica|rosa|angela|samantha|zira|aria|jenny|susan|karen|moira|tessa|fiona|victoria|allison|ava|serena|libby|sonia|natasha|clara|emma|michelle|catherine|hazel|heera|neerja|nicky|kate|female|woman', caseSensitive: false);
final _maleVoice = RegExp(r'\b(male|man)\b|david|mark|james|george|daniel|alex|fred|aaron|arthur|gordon|guy|ryan|william|ravi|rishi|oliver|thomas|angelo\b', caseSensitive: false);

/// Android's Google voices are named by code (e.g. "en-us-x-sfg-local"); these codes are the female ones.
final _googleFemaleCode = RegExp(r'-x-(sfg|iob|iog|tpc|tpf|gba|gbc|gbg|aua|auc|afh|ena|enc|ahp|cxx|fic|fie)(-|$)', caseSensitive: false);
final _googleMaleCode = RegExp(r'-x-(iol|iom|tpd|gbb|gbd|rjs|aub|aud|end|fid|fif)(-|$)', caseSensitive: false);
final _naturalVoice = RegExp(r'natural|neural|online|premium|enhanced|wavenet|studio|network', caseSensitive: false);

final FlutterTts _tts = FlutterTts();
List<DeviceVoice> _voices = [];
final Map<Lang, DeviceVoice?> _voiceCache = {};

bool _isFilipino(DeviceVoice v) => RegExp(r'^(fil|tl)\b').hasMatch(v.tag);

/// On Android every system voice comes from the phone's speech engine (usually Google's).
bool _isGoogle(DeviceVoice v) => Platform.isAndroid || v.name.toLowerCase().contains('google');
/// true = female, false = male, null = unknown.
bool? _isFemale(DeviceVoice v) {
  if (v.gender.contains('female')) return true;
  if (v.gender.contains('male')) return false;
  if (_googleFemaleCode.hasMatch(v.name) || _femaleVoice.hasMatch(v.name)) return true;
  if (_googleMaleCode.hasMatch(v.name) || _maleVoice.hasMatch(v.name)) return false;
  return null;
}

bool _isNatural(DeviceVoice v) => v.quality == 'enhanced' || v.quality == 'premium' || _naturalVoice.hasMatch(v.name);

int _scoreVoice(DeviceVoice v, Lang lang) {
  final tag = v.tag;
  int s;
  if (lang == Lang.fil) {
    if (_isFilipino(v)) {
      s = 100;
    } else if (tag == 'en-ph') {
      s = 20; // a Philippine accent reads Tagalog better than other English voices
    } else if (tag.startsWith('en')) {
      s = 5;
    } else {
      return -1;
    }
  } else {
    if (tag == 'en-ph') {
      s = 40;
    } else if (tag.startsWith('en')) {
      s = 30;
    } else {
      return -1;
    }
  }
  if (_isNatural(v)) s += 50;
  if (_isGoogle(v)) s += 30;
  // A girl's voice matters more than anything except the language itself
  final female = _isFemale(v);
  if (female == true) s += 300;
  if (female == false) s -= 300;
  if (v.networked) s += 5; // network voices are usually the more natural ones
  return s;
}

DeviceVoice? _pickVoice(Lang lang) {
  // The voice the user picked wins
  final chosen = Prefs.voiceName(lang);
  if (chosen != null) {
    for (final v in _voices) {
      if (v.name == chosen) return v;
    }
  }
  if (_voiceCache.containsKey(lang)) return _voiceCache[lang];
  DeviceVoice? best;
  var bestScore = -1;
  for (final v in _voices) {
    final s = _scoreVoice(v, lang);
    if (s > bestScore) {
      best = v;
      bestScore = s;
    }
  }
  _voiceCache[lang] = best;
  return best;
}

/// The phone's voices for [lang], best first (known girl voices, then the most natural).
/// For Filipino, only Filipino voices when the phone has any.
List<DeviceVoice> voicesFor(Lang lang) {
  var list = [for (final v in _voices) if (_scoreVoice(v, lang) >= 0) v];
  if (lang == Lang.fil && list.any(_isFilipino)) list = list.where(_isFilipino).toList();
  list.sort((a, b) => _scoreVoice(b, lang).compareTo(_scoreVoice(a, lang)));
  return list.take(16).toList();
}

/// true = known girl voice, false = known male voice, null = the phone doesn't say.
bool? isFemaleVoice(DeviceVoice v) => _isFemale(v);

/// Whether the voice sounds natural (enhanced / neural / online).
bool isNaturalVoice(DeviceVoice v) => _isNatural(v);

/// The voice KusinAI speaks [lang] with right now.
DeviceVoice? currentVoice(Lang lang) => _pickVoice(lang);

/// Remembers [voice] for [lang]; null goes back to choosing automatically.
void chooseVoice(Lang lang, DeviceVoice? voice) {
  Prefs.setVoiceName(lang, voice?.name);
  _voiceCache.remove(lang);
}

/// Sets up the speech engine and loads the device's voices (call once at startup).
Future<void> initVoices() async {
  try {
    if (Platform.isIOS) {
      await _tts.setSharedInstance(true);
      await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playAndRecord, [
        IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
        IosTextToSpeechAudioCategoryOptions.allowBluetooth,
        IosTextToSpeechAudioCategoryOptions.mixWithOthers,
      ]);
    }
    await _tts.awaitSpeakCompletion(false);
    _tts.setStartHandler(() => _current?.onStart());
    _tts.setProgressHandler((text, start, end, word) => _current?.onBoundary(start));
    _tts.setCompletionHandler(() => _current?.finish());
    _tts.setErrorHandler((_) => _current?.finish());
    // Cancel events are ignored: stopSpeaking() finishes the utterance itself, and a late
    // cancel from the engine would otherwise end the *next* utterance.

    final raw = await _tts.getVoices;
    _voices = [
      if (raw is List)
        for (final v in raw)
          if (v is Map)
            DeviceVoice(
              name: '${v['name'] ?? ''}',
              locale: '${v['locale'] ?? ''}',
              quality: '${v['quality'] ?? ''}'.toLowerCase(),
              networked: '${v['network_required'] ?? ''}' == '1' || '${v['name']}'.contains('network'),
              gender: '${v['gender'] ?? ''}'.toLowerCase(),
            ),
    ];
  } catch (_) {
    _voices = [];
  }
  _voiceCache.clear();
}

// ---------------------------------------------------------------------------
// Google Cloud Text-to-Speech — native Filipino voices on any phone (optional)
// ---------------------------------------------------------------------------

/// Female voices to try, best first. Filipino uses native fil-PH voices for a real Filipino accent.
const _cloudVoices = {
  Lang.fil: (languageCode: 'fil-PH', names: ['fil-PH-Wavenet-A', 'fil-PH-Wavenet-B', 'fil-PH-Standard-A']),
  Lang.en: (languageCode: 'en-US', names: ['en-US-Neural2-F', 'en-US-Wavenet-F', 'en-US-Standard-F']),
};

/// Set at build time with `--dart-define=GOOGLE_TTS_API_KEY=...` (optional).
const _envCloudKey = String.fromEnvironment('GOOGLE_TTS_API_KEY');

String? get _cloudKey => _envCloudKey.isEmpty ? null : _envCloudKey;

/// Set after the cloud voice fails (bad key, quota, network) so we fall back to the phone's voice.
String? _cloudError;

class _CloudSpeech {
  const _CloudSpeech(this.path, this.marks);

  /// Local MP3 file.
  final String path;

  /// Word start (char index in the spoken text) → time in seconds.
  final List<({int start, double time})> marks;
}

final Map<String, _CloudSpeech> _cloudCache = {};
var _cloudFileCounter = 0;

String _escapeXml(String s) => s.replaceAllMapped(RegExp('[<>&\'"]'), (m) => const {'<': '&lt;', '>': '&gt;', '&': '&amp;', "'": '&apos;', '"': '&quot;'}[m[0]]!);

Future<_CloudSpeech> _cloudSynthesize(String clean, Lang lang, String key) async {
  final cacheKey = '${lang.name}|$clean';
  final cached = _cloudCache[cacheKey];
  if (cached != null) return cached;

  // A <mark> before every word gives us word timings for the lip sync and the caption
  final ssml = '<speak>${RegExp(r'\S+').allMatches(clean).map((m) => '<mark name="${m.start}"/>${_escapeXml(m[0]!)}').join(' ')}</speak>';
  final voice = _cloudVoices[lang]!;
  var lastError = '';
  for (final name in voice.names) {
    final res = await http.post(
      Uri.parse('https://texttospeech.googleapis.com/v1beta1/text:synthesize?key=${Uri.encodeQueryComponent(key)}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'input': {'ssml': ssml},
        'voice': {'languageCode': voice.languageCode, 'name': name},
        'audioConfig': {'audioEncoding': 'MP3', 'speakingRate': 1.0},
        'enableTimePointing': ['SSML_MARK'],
      }),
    );
    if (res.statusCode != 200) {
      try {
        lastError = (jsonDecode(res.body) as Map)['error']?['message'] as String? ?? 'HTTP ${res.statusCode}';
      } catch (_) {
        lastError = 'HTTP ${res.statusCode}';
      }
      if (res.statusCode == 400 && lastError.toLowerCase().contains('voice')) continue; // voice not available — try the next one
      throw Exception(lastError);
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/kusinai-tts-${DateTime.now().millisecondsSinceEpoch}-${_cloudFileCounter++}.mp3');
    await file.writeAsBytes(base64Decode(data['audioContent'] as String));
    final speech = _CloudSpeech(file.path, [
      for (final tp in (data['timepoints'] as List? ?? const []))
        (start: int.parse('${tp['markName']}'), time: (tp['timeSeconds'] as num).toDouble()),
    ]);
    if (_cloudCache.length > 60) {
      final oldest = _cloudCache.keys.first;
      try {
        File(_cloudCache[oldest]!.path).deleteSync();
      } catch (_) {}
      _cloudCache.remove(oldest);
    }
    _cloudCache[cacheKey] = speech;
    return speech;
  }
  throw Exception(lastError.isEmpty ? 'No voice available' : lastError);
}

// ---------------------------------------------------------------------------
// Speaking, with lip sync — mouth shapes (visemes) timed to the spoken words
// ---------------------------------------------------------------------------

const _msPerChar = 68;

class _Utterance {
  _Utterance(this.clean, this.onWord, this.onViseme);

  final String clean;
  final void Function(int charIndex)? onWord;
  final void Function(Viseme v)? onViseme;
  final completer = Completer<void>();
  final List<Timer> letterTimers = [];
  final List<Timer> wordTimers = [];
  bool done = false;
  bool gotBoundary = false;
  void Function()? onCleanup;
  Timer? safety;

  static void _clear(List<Timer> timers) {
    for (final t in timers) {
      t.cancel();
    }
    timers.clear();
  }

  /// Animates one word's mouth shapes, spread over the word's real duration when we know it.
  void mouthWord(int start, [int? durationMs]) {
    if (done) return;
    _clear(letterTimers);
    onWord?.call(start);
    final word = start < clean.length ? RegExp(r'^\S+').stringMatch(clean.substring(start)) ?? '' : '';
    final letters = word.split('').where((ch) => RegExp(r'[a-zA-ZÀ-ɏ\d]').hasMatch(ch)).toList();
    final per = durationMs != null ? (durationMs * 0.85 / (letters.isEmpty ? 1 : letters.length)).clamp(0, _msPerChar * 1.6).round() : _msPerChar;
    for (var i = 0; i < letters.length; i++) {
      final v = letterViseme(letters[i]);
      letterTimers.add(Timer(Duration(milliseconds: i * per), () => onViseme?.call(v)));
    }
    letterTimers.add(Timer(Duration(milliseconds: letters.length * per + 30), () => onViseme?.call(Viseme.rest)));
  }

  /// Used when the voice doesn't report word boundaries.
  int runSynthetic() {
    var t = 0;
    for (final m in RegExp(r'\S+').allMatches(clean)) {
      final start = m.start;
      wordTimers.add(Timer(Duration(milliseconds: t), () => mouthWord(start)));
      t += m[0]!.length * _msPerChar + (RegExp(r'[.,!?;:]$').hasMatch(m[0]!) ? 260 : 90);
    }
    return t;
  }

  void onStart() {
    Timer(const Duration(milliseconds: 350), () {
      if (!gotBoundary && !done) runSynthetic();
    });
  }

  void onBoundary(int charIndex) {
    if (done) return;
    if (!gotBoundary) {
      gotBoundary = true;
      _clear(wordTimers);
    }
    mouthWord(charIndex);
  }

  void finish() {
    if (done) return;
    done = true;
    if (_current == this) _current = null;
    safety?.cancel();
    _clear(letterTimers);
    _clear(wordTimers);
    onCleanup?.call();
    onViseme?.call(Viseme.rest);
    onWord?.call(-1);
    completer.complete();
  }
}

/// The utterance being spoken right now (device voice or cloud audio).
_Utterance? _current;

/// Speaks text aloud with word + mouth-shape callbacks. Completes when finished.
/// [voice] forces one phone voice (for previewing voices in the picker).
Future<void> speak(String text, Lang lang, {void Function(int charIndex)? onWord, void Function(Viseme v)? onViseme, DeviceVoice? voice}) {
  stopSpeaking();
  final u = _Utterance(speechText(text, lang), onWord, onViseme);
  _current = u;

  Future<void> speakWithDevice() async {
    if (u.done) return;
    final picked = voice ?? _pickVoice(lang);
    final natural = picked != null && _isNatural(picked);
    // If the phone has no voice we know is female, lift the pitch so she still sounds like a girl.
    // A voice the user picked (or is previewing) is trusted as-is.
    final female = picked != null && (_isFemale(picked) == true || voice != null || Prefs.voiceName(lang) == picked.name);
    try {
      if (picked != null) {
        await _tts.setVoice({'name': picked.name, 'locale': picked.locale});
      } else {
        await _tts.setLanguage(lang == Lang.fil ? 'fil-PH' : 'en-PH');
      }
      // 0.5 is normal speed
      await _tts.setSpeechRate(natural ? 0.5 : 0.485);
      await _tts.setPitch(female ? (natural ? 1.05 : 1.1) : 1.3);
      if (u.done) return;
      await _tts.speak(u.clean);
    } catch (_) {
      u.onStart();
    }
    // Safety net in case the engine never reports the end
    u.safety?.cancel();
    u.safety = Timer(Duration(milliseconds: u.clean.length * _msPerChar * 5 ~/ 2 + 4000), u.finish);
  }

  // A phone voice the user picked (or is previewing) wins over the cloud voice
  final key = _cloudError == null && voice == null && Prefs.voiceName(lang) == null ? _cloudKey : null;
  if (key == null) {
    speakWithDevice();
    return u.completer.future;
  }

  _cloudSynthesize(u.clean, lang, key).then((speech) async {
    if (u.done) return;
    _cloudError = null;
    final player = AudioPlayer();
    Timer? clock;
    StreamSubscription<void>? completeSub;
    u.onCleanup = () {
      clock?.cancel();
      completeSub?.cancel();
      player.stop().whenComplete(player.dispose);
    };
    completeSub = player.onPlayerComplete.listen((_) => u.finish());
    try {
      await player.play(DeviceFileSource(speech.path));
    } catch (_) {
      // The audio couldn't play — use the device voice instead
      u.onCleanup?.call();
      u.onCleanup = null;
      speakWithDevice();
      return;
    }
    final duration = (await player.getDuration())?.inMilliseconds;
    u.safety = Timer(Duration(milliseconds: (duration ?? u.clean.length * 150) + 3000), u.finish);
    if (speech.marks.isEmpty) {
      u.runSynthetic();
      return;
    }
    // Follow the audio clock so each word's mouth shapes land exactly when she says it
    var next = 0;
    clock = Timer.periodic(const Duration(milliseconds: 30), (_) async {
      if (u.done) return;
      final pos = await player.getCurrentPosition();
      if (pos == null || u.done) return;
      final t = pos.inMilliseconds / 1000;
      while (next < speech.marks.length && speech.marks[next].time <= t) {
        final mark = speech.marks[next];
        final end = next + 1 < speech.marks.length ? speech.marks[next + 1].time : (duration != null ? duration / 1000 : mark.time + 0.4);
        u.mouthWord(mark.start, ((end - mark.time) * 1000).round().clamp(80, 100000));
        next++;
      }
    });
  }).catchError((Object err) {
    // Bad key, quota or offline — fall back to the device voice
    _cloudError = err.toString().replaceFirst('Exception: ', '');
    speakWithDevice();
  });
  return u.completer.future;
}

void stopSpeaking() {
  final u = _current;
  _current = null;
  _tts.stop().catchError((Object _) => null); // no speech engine (or it failed): nothing to stop
  u?.finish();
}

// ---------------------------------------------------------------------------
// Speech recognition
// ---------------------------------------------------------------------------

final SpeechToText _stt = SpeechToText();
bool? _sttReady;
String? _filLocale;
String? _enLocale;

/// Only one recognition session can run at a time — platform events go to this one.
Recognizer? _activeRecognizer;

Future<bool> _ensureStt() async {
  if (_sttReady == true) return true;
  try {
    _sttReady = await _stt.initialize(
      onStatus: (status) => _activeRecognizer?._status(status),
      onError: (SpeechRecognitionError e) => _activeRecognizer?._error(e),
    );
    if (_sttReady == true) {
      final locales = (await _stt.locales()).map((l) => l.localeId).toList();
      String? find(List<String> wanted) {
        for (final w in wanted) {
          for (final l in locales) {
            if (l.replaceAll('-', '_').toLowerCase() == w) return l;
          }
        }
        return null;
      }

      _filLocale = find(['fil_ph', 'tl_ph', 'fil', 'tl']);
      _enLocale = find(['en_ph', 'en_us', 'en_gb']);
    }
  } catch (_) {
    _sttReady = false;
  }
  return _sttReady == true;
}

/// One listening session. Mirrors the web Speech API: results, then an end event.
class Recognizer {
  Recognizer({required this.continuous, required this.interim, required this.lang});

  final bool continuous;
  final bool interim;
  final Lang lang;

  /// Text heard so far in this utterance; isFinal once the phrase is complete.
  void Function(String transcript, bool isFinal)? onResult;

  /// "not-allowed", "no-speech", "language-not-supported" or "unknown".
  void Function(String error)? onError;
  void Function()? onEnd;

  /// Microphone loudness, 0–1.
  void Function(double level)? onVolume;

  bool _started = false;
  bool _ended = false;
  bool _cancelled = false;

  bool get _mine => _activeRecognizer == this && !_ended;

  void _end() {
    if (_ended) return;
    _ended = true;
    if (_activeRecognizer == this) _activeRecognizer = null;
    onEnd?.call();
  }

  void _status(String status) {
    if (!_mine) return;
    if (status == SpeechToText.listeningStatus) _started = true;
    // Ignore the previous session's late "done"
    if (status == SpeechToText.doneStatus && _started) _end();
  }

  void _error(SpeechRecognitionError e) {
    if (!_mine) return;
    final msg = e.errorMsg;
    final code = msg.contains('permission')
        ? 'not-allowed'
        : msg.contains('no_match') || msg.contains('speech_timeout')
            ? 'no-speech'
            : msg.contains('language')
                ? 'language-not-supported'
                : 'unknown';
    onError?.call(code);
    // Make sure the session ends even if the platform doesn't report "done" after an error
    Timer(const Duration(milliseconds: 400), _end);
  }

  Future<void> start() async {
    _cancelled = false;
    final ready = await _ensureStt();
    if (_cancelled) return;
    if (!ready) {
      onError?.call('not-allowed');
      _end();
      return;
    }
    final previous = _activeRecognizer;
    if (previous != null && previous != this) previous.abort();
    _activeRecognizer = this;
    final locale = lang == Lang.fil ? (_filLocale ?? _enLocale) : _enLocale;
    try {
      await _stt.listen(
        onResult: (r) {
          if (_mine) onResult?.call(r.recognizedWords, r.finalResult);
        },
        // Platform range is roughly -2 (silence) to 10 (loud)
        onSoundLevelChange: (level) {
          if (_mine) onVolume?.call(((level + 2) / 12).clamp(0.0, 1.0));
        },
        listenOptions: SpeechListenOptions(
          localeId: locale,
          partialResults: interim,
          listenMode: continuous ? ListenMode.dictation : ListenMode.confirmation,
          cancelOnError: true,
          listenFor: continuous ? const Duration(minutes: 5) : const Duration(seconds: 30),
          // A short pause ends the cook's turn, so the conversation flows without tapping
          pauseFor: continuous ? const Duration(seconds: 30) : const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      onError?.call('unknown');
      _end();
    }
  }

  /// Finish early; the end event still delivers what was heard.
  void stop() {
    if (_activeRecognizer == this) _stt.stop();
  }

  void abort() {
    _cancelled = true;
    if (_activeRecognizer == this) {
      _activeRecognizer = null;
      _stt.cancel();
    }
    _ended = true;
  }
}

// ---------------------------------------------------------------------------
// "Hello KusinAI" wake word — continuous background listening
// ---------------------------------------------------------------------------

/// Keeps listening for "Hello KusinAI" until [stop] is called; [onWake] gets what was said after it.
class WakeWordListener {
  WakeWordListener(this.lang, this.onWake) {
    _listen();
  }

  final Lang lang;
  final void Function(String followUp) onWake;
  bool _stopped = false;
  Recognizer? _rec;
  Timer? _restart;

  void _listen() {
    if (_stopped) return;
    final rec = Recognizer(continuous: true, interim: false, lang: lang);
    _rec = rec;
    rec.onResult = (transcript, isFinal) {
      if (!isFinal || _stopped) return;
      final followUp = matchWakeWord(transcript);
      if (followUp != null) {
        _stopped = true;
        rec.abort();
        onWake(followUp);
      }
    };
    rec.onError = (error) {
      if (error == 'not-allowed') _stopped = true;
    };
    // Recognition sessions end on their own after a while — keep it alive
    rec.onEnd = () {
      if (!_stopped) _restart = Timer(const Duration(milliseconds: 300), _listen);
    };
    rec.start();
  }

  void stop() {
    _stopped = true;
    _restart?.cancel();
    _rec?.abort();
  }
}
