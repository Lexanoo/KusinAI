// Understanding what the cook said: numbers, durations and cooking intents in
// English, Tagalog and Taglish. Pure Dart — no Flutter, no platform code.

import 'lang.dart';

// ---------------------------------------------------------------------------
// Spoken text
// ---------------------------------------------------------------------------

final _emoji = RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}]', unicode: true);
final _spaces2 = RegExp(r'\s{2,}');

String _stripEmoji(String text) => text.replaceAll(_emoji, '').replaceAll(_spaces2, ' ').trim();

/// The exact text that gets spoken (and shown in the synced caption): no emoji,
/// and kitchen abbreviations, fractions and decimals spelled out the way people say them.
String speechText(String text, Lang lang) {
  final fil = lang == Lang.fil;
  return _stripEmoji(text)
      .replaceAll(RegExp(r'½\s*'), fil ? 'kalahating ' : 'half ')
      .replaceAll(RegExp(r'¼\s*'), fil ? 'sangkapat na ' : 'a quarter ')
      .replaceAll(RegExp(r'⅛\s*'), fil ? 'one-eighth na ' : 'one-eighth ')
      .replaceAllMapped(RegExp(r'(\d)\s*°C'), (m) => '${m[1]} degrees Celsius')
      .replaceAllMapped(RegExp(r'(\d)\s*°F'), (m) => '${m[1]} degrees Fahrenheit')
      .replaceAllMapped(RegExp(r'(\d)\s*kg\b'), (m) => '${m[1]} kilo')
      .replaceAllMapped(RegExp(r'(\d)\s*g\b'), (m) => fil ? '${m[1]} gramo' : '${m[1]} grams')
      .replaceAll(RegExp(r'\b1\.5 (?=kilo|oras)'), fil ? "isa't kalahating " : '1.5 ')
      .replaceAll(RegExp(r'\b1\.5\b'), fil ? "isa't kalahati" : 'one and a half')
      .replaceAll(RegExp(r'\btbsp\b'), 'tablespoon')
      .replaceAll(RegExp(r'\btsp\b'), 'teaspoon')
      .replaceAll(_spaces2, ' ')
      .trim();
}

// ---------------------------------------------------------------------------
// Lip sync — mouth shapes (visemes)
// ---------------------------------------------------------------------------

enum Viseme { rest, a, e, o, u, m, f, l, s }

Viseme letterViseme(String ch) {
  final c = ch.toLowerCase();
  if (c == 'a') return Viseme.a;
  if ('eiy'.contains(c)) return Viseme.e;
  if (c == 'o') return Viseme.o;
  if ('uwq'.contains(c)) return Viseme.u;
  if ('mbp'.contains(c)) return Viseme.m;
  if ('fv'.contains(c)) return Viseme.f;
  if ('ltdn'.contains(c)) return Viseme.l;
  if ('szckgjxhr'.contains(c)) return Viseme.s;
  if (RegExp(r'\d').hasMatch(c)) return Viseme.e;
  return Viseme.rest;
}

// ---------------------------------------------------------------------------
// "Hello KusinAI" wake word
// ---------------------------------------------------------------------------

/// "Hello KusinAI" and how speech recognition tends to hear her name.
const _wakeName = r'(?:kusin\s*a\s*i|kusinai|kusinay|kusina|kosina\s*i|cousin\s*a\s*i|cousin\s*a|cousin\s*eye|cuisine\s*a\s*i?)';
const _wakeGreeting = r'(?:hello|hellow|helo|halo|hallo|hey|hi|okay|ok|hoy|uy|oy)';
final _wake = RegExp(r'\b(?:' + _wakeGreeting + r'[\s,]*)?' + _wakeName + r'\b[\s,.!?]*', caseSensitive: false);
final _wakeWithGreeting = RegExp(r'\b' + _wakeGreeting + r'[\s,]*' + _wakeName + r'\b[\s,.!?]*', caseSensitive: false);

/// Returns the text spoken after the wake word ("Hello KusinAI, is pork safe pink?" → "is pork safe
/// pink?"), or null if no wake word was heard. With [greeting], her name alone doesn't count: it must
/// be "hello / hey / hi KusinAI", so her own voice saying "I'm KusinAI" can't wake her.
String? matchWakeWord(String transcript, {bool greeting = false}) {
  final m = (greeting ? _wakeWithGreeting : _wake).firstMatch(transcript);
  if (m == null) return null;
  return transcript.substring(m.end).trim();
}

// ---------------------------------------------------------------------------
// Numbers & durations (English, Tagalog, and Spanish-derived Filipino numbers)
// ---------------------------------------------------------------------------

const _numberWords = <String, int>{
  'a': 1, 'an': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
  'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17, 'eighteen': 18, 'nineteen': 19, 'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60,
  // Tagalog
  'isa': 1, 'dalawa': 2, 'tatlo': 3, 'apat': 4, 'lima': 5, 'anim': 6, 'pito': 7, 'walo': 8, 'siyam': 9, 'sampu': 10,
  'labingisa': 11, 'labindalawa': 12, 'labintatlo': 13, 'labingapat': 14, 'labinlima': 15, 'labinglima': 15,
  'labinganim': 16, 'labimpito': 17, 'labingpito': 17, 'labingwalo': 18, 'labinwalo': 18, 'labinsiyam': 19, 'labingsiyam': 19,
  'dalawampu': 20, 'tatlumpu': 30, 'apatnapu': 40, 'limampu': 50, 'animnapu': 60,
  // Spanish-derived — very common when Filipinos tell time ("singko minutos")
  'uno': 1, 'dos': 2, 'tres': 3, 'kuwatro': 4, 'kwatro': 4, 'singko': 5, 'sais': 6, 'siyete': 7, 'syete': 7, 'otso': 8,
  'nuwebe': 9, 'diyes': 10, 'dyes': 10, 'onse': 11, 'dose': 12, 'trese': 13, 'katorse': 14, 'kinse': 15,
  'disisais': 16, 'disisyete': 17, 'disiotso': 18, 'disinuwebe': 19, 'beinte': 20, 'bente': 20,
  'trenta': 30, 'trinta': 30, 'kuwarenta': 40, 'kwarenta': 40, 'singkuwenta': 50, 'singkwenta': 50,
};

const _ordinals = <String, int>{
  'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6, 'seventh': 7, 'eighth': 8, 'ninth': 9, 'tenth': 10,
  'una': 1, 'unang': 1, 'ikalawa': 2, 'pangalawa': 2, 'ikatlo': 3, 'pangatlo': 3, 'ikaapat': 4, 'pangapat': 4,
  'ikalima': 5, 'panlima': 5, 'ikaanim': 6, 'panganim': 6, 'ikapito': 7, 'pampito': 7, 'ikawalo': 8, 'pangwalo': 8,
};

/// Value of a single number word or digit string; understands Tagalog linkers ("limang" → 5).
double? _wordValue(String? word) {
  if (word == null) return null;
  if (RegExp(r'^\d+(\.\d+)?$').hasMatch(word)) return double.parse(word);
  if (_numberWords.containsKey(word)) return _numberWords[word]!.toDouble();
  if (word.endsWith('ng')) {
    final base = word.substring(0, word.length - 2);
    if (_numberWords.containsKey(base)) return _numberWords[base]!.toDouble();
  }
  return null;
}

int? _unitSeconds(String u) {
  if (RegExp(r'^(hours?|hrs?|oras)$').hasMatch(u)) return 3600;
  if (RegExp(r'^(minutes?|mins?|minuto|minutos)$').hasMatch(u)) return 60;
  if (RegExp(r'^(seconds?|secs?|segundo|segundos)$').hasMatch(u)) return 1;
  return null;
}

/// Lowercase, strip punctuation and Tagalog courtesy particles, join hyphenated words ("i-timer" → "itimer").
String normalizeUtterance(String raw) {
  return raw
      .toLowerCase()
      // "dalawampu't lima" → "dalawampu at lima". Tagalog 't always follows a vowel, so English
      // contractions like "don't" are left alone (the web prototype turned it into "don at").
      .replaceAllMapped(RegExp(r"([aeiou])'t\b"), (m) => '${m[1]} at')
      .replaceAllMapped(RegExp(r'([a-z])-([a-z])'), (m) => '${m[1]}${m[2]}')
      .replaceAll(RegExp(r'[?!.,;:"“”]'), ' ')
      .replaceAll(RegExp(r'\b(po|nga|naman|pala|muna)\b'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// "set a timer for 1 hour 15 minutes" / "limang minuto" / "singko minutos" → seconds. Null when no duration is mentioned.
int? parseDuration(String text) {
  final t = normalizeUtterance(text);
  if (RegExp(r'\b(an|one) hour and a half\b|\bone and a half hours?\b|\bisa(ng)? (oras )?at kalahati(ng oras)?\b').hasMatch(t)) return 90 * 60;
  if (RegExp(r'\bhalf an hour\b|\bkalahating oras\b').hasMatch(t)) return 30 * 60;

  final tokens = t.split(' ');
  double total = 0;
  var found = false;
  for (var i = 0; i < tokens.length; i++) {
    final unit = _unitSeconds(tokens[i]);
    if (unit == null) continue;
    var j = i - 1;
    if (j >= 0 && tokens[j] == 'na') j--; // "apat na minuto"
    double n = 0;
    var any = false;
    while (j >= 0) {
      final v = _wordValue(tokens[j]);
      if (v != null) {
        n += v;
        any = true;
        j--;
      } else if ((tokens[j] == 'at' || tokens[j] == 'and') && any && j > 0 && _wordValue(tokens[j - 1]) != null) {
        j--; // "dalawampu at lima", "twenty and five"
      } else {
        break;
      }
    }
    if (any) {
      total += n * unit;
      found = true;
    }
  }
  return found ? total.round() : null;
}

/// Pulls a sensible timer length out of an (English) recipe step, e.g. "simmer for 30 minutes" or "3-4 minutes".
int? inferStepDuration(String step) {
  // Ranges ("3-4 minutes", "1.5 to 2 hours") use the upper bound
  final m = RegExp(r'(\d+(?:\.\d+)?)(?:\s*(?:[-–]|to)\s*(\d+(?:\.\d+)?))?\s*(hours?|minutes?|mins?)\b', caseSensitive: false).firstMatch(step);
  if (m == null) return null;
  final n = double.parse(m[2] ?? m[1]!);
  return (m[3]!.toLowerCase().startsWith('h') ? n * 3600 : n * 60).round();
}

String formatDuration(int s, [Lang lang = Lang.en]) {
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  final parts = <String>[];
  if (lang == Lang.fil) {
    if (h > 0) parts.add('$h oras');
    if (m > 0) parts.add('$m minuto');
    if (sec > 0 || parts.isEmpty) parts.add('$sec segundo');
    return parts.join(' at ');
  }
  if (h > 0) parts.add('$h hour${h > 1 ? 's' : ''}');
  if (m > 0) parts.add('$m minute${m > 1 ? 's' : ''}');
  if (sec > 0 || parts.isEmpty) parts.add('$sec second${sec != 1 ? 's' : ''}');
  return parts.join(' and ');
}

// ---------------------------------------------------------------------------
// Cooking intents — English, Tagalog and Taglish
// ---------------------------------------------------------------------------

enum IntentType {
  next,
  prev,
  repeat,
  status,
  goto,
  timerSet,
  timerCheck,
  timerCancel,
  ingredients,
  ingredientAmount,
  substitute,
  doneness,
  duration,
  tip,
  thanks,
  help,
  unknown,
}

class CookingIntent {
  const CookingIntent(this.type, {this.step, this.seconds, this.query = '', this.text = ''});

  final IntentType type;

  /// For [IntentType.goto]: 1-based step number.
  final int? step;

  /// For [IntentType.timerSet]: the requested length, or null when none was said.
  final int? seconds;

  /// For substitute / amount questions: the ingredient asked about.
  final String query;

  /// For [IntentType.unknown]: what was said.
  final String text;
}

final _filler = RegExp(
    r'\b(ang|ng|sa|ba|ano|anong|pwede|puwede|pwedeng|puwedeng|ipalit|kong|ko|natin|ako|akong|kami|kaming|tayo|tayong|na|yung|iyong|mga|what can i use|can i use|what do i use|instead|any|some)\b');

String _cleanQuery(String q) => q.replaceAll(_filler, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

CookingIntent parseCookingIntent(String raw) {
  final t = normalizeUtterance(raw);
  bool has(String pattern) => RegExp(pattern).hasMatch(t);

  // Timers
  final mentionsTimer = has(r'\b(timer|alarm|countdown|remind me|orasan|paalala|paalalahanan|itimer|magtimer|magset ng timer)\b');
  final asksTimeLeft = has(r'\btime (is )?left\b|\btime remaining\b|\bhow long left\b|\bnatitira\b|\bilang (minuto|oras|segundo) (pa|na lang)\b|\bgaano katagal pa\b|\bilan pa\b');
  if (mentionsTimer || asksTimeLeft) {
    if (has(r'\b(cancel|stop|clear|turn off|delete|reset|end|itigil|ihinto|patayin|kanselahin|tanggalin|alisin)\b')) return const CookingIntent(IntentType.timerCancel);
    if ((asksTimeLeft || has(r'\bhow (much|long)\b|\bleft\b|\bremaining\b|\bcheck\b|\bstatus\b')) && parseDuration(t) == null) return const CookingIntent(IntentType.timerCheck);
    return CookingIntent(IntentType.timerSet, seconds: parseDuration(t));
  }
  if (RegExp(r'^(set )?\S+ (minutes?|mins?|seconds?|minuto|minutos|segundo|segundos)$').hasMatch(t) && parseDuration(t) != null) {
    return CookingIntent(IntentType.timerSet, seconds: parseDuration(t));
  }

  // Jump to a step: "step 3", "hakbang tatlo", "go to the third step", "pangatlong hakbang"
  final gotoAfter = RegExp(r'\b(?:step|hakbang) (?:number |bilang )?(\S+)').firstMatch(t);
  if (gotoAfter != null && !has(r'\b(next|previous|last|this|current|what|which)\b step')) {
    final n = _wordValue(gotoAfter[1]);
    if (n != null && n >= 1) return CookingIntent(IntentType.goto, step: n.round());
  }
  final gotoBefore = RegExp(r'\b(\S+) (?:step|hakbang)\b').firstMatch(t);
  if (gotoBefore != null) {
    final w = gotoBefore[1]!;
    final n = _ordinals[w] ?? (w.endsWith('ng') ? _ordinals[w.substring(0, w.length - 2)] : null);
    if (n != null) return CookingIntent(IntentType.goto, step: n);
  }

  if (has(r'\b(is it|is this|are they|is the \w+)\b.*\b(cooked|done|ready)\b|\bcooked enough\b|\bluto na\b|\btapos na ba\b|\bok(ay)? na ba\b|\bpu?wede na ba\b|\bmalambot na ba\b|\bhanda na ba\b')) {
    return const CookingIntent(IntentType.doneness);
  }
  if (has(r'\bhow long\b|\bgaano katagal\b|\bilang (minuto|oras)\b|\bgaano kahaba\b')) return const CookingIntent(IntentType.duration);
  if (has(r'\b(previous|go back|back|bumalik|balik|nakaraan|nakaraang)\b')) return const CookingIntent(IntentType.prev);
  if (has(r'\b(repeat|again|say that|what was that|come again|pardon|ulit|ulitin|pakiulit|isa pa|ano ulit|ano yun|ano iyon|hindi ko narinig|di ko narinig|di ko nakuha)\b')) {
    return const CookingIntent(IntentType.repeat);
  }
  if (has(r"\b(thank you|thanks|that'?s all|goodbye|bye|never ?mind|salamat|paalam|yun lang|iyon lang)\b")) return const CookingIntent(IntentType.thanks);
  if (has(r"\b(next|continue|done|finished|start|begin|ready|let'?s go|susunod|sunod|kasunod|tapos na|tapos|tuloy|ituloy|simulan|umpisahan|simula|tara|game|sige|handa na ako|ready na)\b")) {
    return const CookingIntent(IntentType.next);
  }
  if (has(r'\b(what step|which step|where am i|progress|how many steps|current step|anong step|anong hakbang|saang step|saang hakbang|nasaan na tayo|nasaan na ako|ilang step|ilang hakbang|pangilang?)\b')) {
    return const CookingIntent(IntentType.status);
  }

  final sub = RegExp(r"\b(?:substitute for|substitute|instead of|replace|replacement for|alternative (?:to|for)|don'?t have(?: any)?|do not have(?: any)?|ran out of|out of|no) (.+)").firstMatch(t) ??
      RegExp(r'\b(?:walang|wala (?:akong|kaming|tayong)|ubos na(?: ang)?|naubusan (?:ako|kami|tayo) ng|kapalit ng|pamalit sa|ipalit sa|ipapalit sa|palitan ang|alternatibo sa) (.+)').firstMatch(t);
  if (sub != null) return CookingIntent(IntentType.substitute, query: _cleanQuery(sub[1]!));

  final amount = RegExp(r'how (?:much|many) (.+?)(?: do i (?:need|use|add)| should i (?:use|add)| is needed)?$').firstMatch(t) ??
      RegExp(r'\b(?:gaano karami|gaano kadami|ilan|ilang) (?:ang |ng )?(.+?)(?: ang kailangan| kailangan ko| ilalagay)?$').firstMatch(t);
  if (amount != null) return CookingIntent(IntentType.ingredientAmount, query: _cleanQuery(amount[1]!));

  if (has(r'\b(ingredients?|what do i need|shopping list|sangkap|rekado|rekados|ano ang kailangan|anong kailangan|mga kailangan|kailangan ko)\b')) {
    return const CookingIntent(IntentType.ingredients);
  }
  if (has(r'\b(help|what can you do|commands|tulong|tulungan|ano ang kaya mo|anong kaya mo|paano)\b')) return const CookingIntent(IntentType.help);
  if (has(r'\b(tips?|advice|secret|payo|sikreto|diskarte)\b')) return const CookingIntent(IntentType.tip);

  return CookingIntent(IntentType.unknown, text: raw);
}
