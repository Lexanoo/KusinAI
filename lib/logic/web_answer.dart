// KusinAI's web search: a small RAG pipeline for cooking questions the app's own recipes can't
// answer ("is it safe to eat pork that's pink?", "what's a good substitute for gata?").
//
//   1. Guardrail: cooking and food questions only. Anything else is refused, and nothing is searched.
//   2. Retrieve: Gemini searches Google (Google Search grounding through Firebase AI Logic: free tier,
//      no extra API key, protected by App Check like the rest of the app).
//   3. Generate from the sources only: the answer must come from what the search found; when the
//      results don't answer it, KusinAI says so instead of guessing.
//   4. Show where it came from: the websites the answer is grounded in.
//
// The voice part is the existing assistant (Gemini Live, or the phone's speech recognition).

import 'package:firebase_ai/firebase_ai.dart';

import 'ai_recipes.dart' show aiRecipesAvailable;

/// Override with `--dart-define=GEMINI_SEARCH_MODEL=...`.
const _model = String.fromEnvironment('GEMINI_SEARCH_MODEL', defaultValue: 'gemini-flash-latest');

/// A web page the answer is based on.
typedef WebSource = ({String title, String url});

/// What the web search came back with.
sealed class WebAnswer {
  const WebAnswer();
}

/// A cooking answer, grounded in [sources].
final class WebFound extends WebAnswer {
  const WebFound(this.answer, this.sources);
  final String answer;
  final List<WebSource> sources;
}

/// The question isn't about cooking or food: refused, nothing searched.
final class WebOffTopic extends WebAnswer {
  const WebOffTopic();
}

/// A cooking question the search couldn't answer reliably.
final class WebNotFound extends WebAnswer {
  const WebNotFound();
}

const _offTopic = 'OFF_TOPIC';
const _noAnswer = 'NO_ANSWER';

const _instructions = '''
You are the web-search helper of KusinAI, a cooking assistant. A home cook asked a question out loud while cooking.

GUARDRAIL (check this first)
- You ONLY handle questions about cooking and food: dishes and recipes, ingredients and substitutes, cooking techniques, timing and doneness, food safety and storage, kitchen tools, food nutrition, and food culture.
- If the question is about anything else (news, people, sports, coding, homework, health advice that isn't about food, politics, money, other apps), reply with exactly OFF_TOPIC and nothing else. Do not search.

ANSWER ONLY FROM THE SEARCH RESULTS
- For a cooking question, use Google Search, then answer ONLY with what the search results say. Do not add facts from memory.
- If the results don't clearly answer it, reply with exactly NO_ANSWER and nothing else.
- For food safety, give the safe, conservative answer the sources give (temperatures, times).

STYLE
- It will be read aloud: 2 or 3 short sentences, plain English, no lists, no markdown, no links, no emoji.
''';

/// Searches the web for a cooking [question] (with the [dish] being cooked as context) and answers
/// from the results only. Never throws: problems come back as [WebNotFound]-style errors via
/// [WebSearchError].
Future<WebAnswer> askTheWeb(String question, {String? dish}) async {
  if (!aiRecipesAvailable) throw const WebSearchError('Sign in to let KusinAI search the web.');
  final model = FirebaseAI.googleAI().generativeModel(
    model: _model,
    systemInstruction: Content.system(_instructions),
    tools: [Tool.googleSearch()],
    generationConfig: GenerationConfig(temperature: 0.2),
  );
  final prompt = dish == null || dish.trim().isEmpty ? 'Question: $question' : 'The cook is making $dish.\nQuestion: $question';
  final GenerateContentResponse response;
  try {
    response = await model.generateContent([Content.text(prompt)]).timeout(const Duration(seconds: 30));
  } catch (e) {
    throw WebSearchError("KusinAI couldn't search the web right now. ($e)");
  }
  final candidate = response.candidates.isEmpty ? null : response.candidates.first;
  return interpretWebReply(response.text ?? '', sourcesFrom(candidate?.groundingMetadata?.groundingChunks ?? const []));
}

/// The web pages Gemini's answer is grounded in (each site once).
List<WebSource> sourcesFrom(List<GroundingChunk> chunks) {
  final seen = <String>{};
  return [
    for (final chunk in chunks)
      if (chunk.web case final web? when (web.uri ?? '').isNotEmpty)
        if (seen.add((web.title ?? web.uri)!)) (title: (web.title ?? web.uri)!.trim(), url: web.uri!),
  ];
}

/// The guardrails on Gemini's reply: off-topic is refused, and an answer only counts when it's
/// actually grounded in search results (no sources means it may be from memory, so it isn't used).
WebAnswer interpretWebReply(String text, List<WebSource> sources) {
  final t = text.trim();
  if (t.isEmpty) return const WebNotFound();
  if (t.toUpperCase().startsWith(_offTopic)) return const WebOffTopic();
  if (t.toUpperCase().startsWith(_noAnswer)) return const WebNotFound();
  if (sources.isEmpty) return const WebNotFound();
  // Plain speech: drop any markdown that slipped through
  final clean = t.replaceAll(RegExp(r'[*_#`]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return WebFound(clean, sources);
}

/// Searching the web didn't work (offline, signed out, Gemini unreachable).
class WebSearchError implements Exception {
  const WebSearchError(this.message);
  final String message;
  @override
  String toString() => message;
}
