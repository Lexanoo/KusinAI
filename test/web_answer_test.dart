// The web-search guardrails (logic/web_answer.dart) and which questions go to the web.

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/widgets/assistant_cards.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/web_answer.dart';

const _sources = [(title: 'foodsafety.gov', url: 'https://example.com/a')];

void main() {
  test('only cooking questions are answered', () {
    expect(interpretWebReply('OFF_TOPIC', _sources), isA<WebOffTopic>());
    expect(interpretWebReply('off_topic', const []), isA<WebOffTopic>());
  });

  test('an answer only counts when it comes from search results', () {
    // Grounded: used, read aloud without markdown
    final found = interpretWebReply('Cook pork to **63°C**, then let it rest for 3 minutes.', _sources);
    expect(found, isA<WebFound>());
    expect((found as WebFound).answer, 'Cook pork to 63°C, then let it rest for 3 minutes.');
    expect(found.sources, _sources);
    // Not grounded in any source (could be from memory): not used
    expect(interpretWebReply('Cook pork to 63°C.', const []), isA<WebNotFound>());
    // The search didn't answer it
    expect(interpretWebReply('NO_ANSWER', _sources), isA<WebNotFound>());
    expect(interpretWebReply('  ', _sources), isA<WebNotFound>());
  });

  test('sources list each website once', () {
    final chunks = [
      GroundingChunk(web: WebGroundingChunk(uri: 'https://a.example/1', title: 'panlasangpinoy.com')),
      GroundingChunk(web: WebGroundingChunk(uri: 'https://a.example/2', title: 'panlasangpinoy.com')),
      GroundingChunk(web: WebGroundingChunk(uri: 'https://b.example/1', title: 'usda.gov')),
      GroundingChunk(web: WebGroundingChunk(title: 'no link')),
    ];
    expect([for (final s in sourcesFrom(chunks)) s.title], ['panlasangpinoy.com', 'usda.gov']);
  });

  test('questions the app can answer stay on the phone; the rest go to the web', () {
    for (final q in [
      'is it safe to eat pink pork',
      'how long can I keep cooked adobo in the fridge',
      'can I freeze leftover sinigang',
      'is sisig spicy?',
      'what is the origin of laing',
    ]) {
      expect(needsWebAnswer(q), isTrue, reason: q);
    }
    for (final q in [
      'next step',
      'set a timer for 10 minutes',
      'what can I use instead of gata',
      "let's cook sisig",
      'what should I cook',
      'how long does this take',
      'ano ang mga sangkap',
      'uh huh', // a fragment, often kitchen noise
      'manok, gata, sili',
    ]) {
      expect(needsWebAnswer(q), isFalse, reason: q);
    }
  });

  testWidgets('the sources card fits a small phone, searching and with sources', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    for (final card in [
      const WebSourcesCard(question: 'how long can I keep cooked adobo in the fridge', searching: true),
      const WebSourcesCard(question: 'how long can I keep cooked adobo in the fridge', sources: [
        (title: 'panlasangpinoy.com', url: 'https://a'),
        (title: 'foodsafety.gov', url: 'https://b'),
        (title: 'a-very-long-website-name-about-filipino-cooking.com', url: 'https://c'),
      ]),
    ]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(backgroundColor: Colors.black, body: Padding(padding: const EdgeInsets.all(16), child: ReplyCard(card: card, timer: const TimerView(), lang: Lang.en, onPick: (_) {}))),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('adobo in the fridge'), findsOneWidget);
      expect(find.text(card.searching ? 'SEARCHING THE WEB' : 'FROM THE WEB'), findsOneWidget);
      if (!card.searching) expect(find.text('foodsafety.gov'), findsOneWidget);
    }
  });
}
