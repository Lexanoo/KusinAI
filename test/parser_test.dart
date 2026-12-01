// Checks the Dart language logic against results recorded from the original web app's parser
// (test/fixtures/original_parser.json), so the port understands cooks exactly the same way.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/intents.dart';
import 'package:kusinai/logic/lang.dart';

const _typeNames = {
  IntentType.next: 'next',
  IntentType.prev: 'prev',
  IntentType.repeat: 'repeat',
  IntentType.status: 'status',
  IntentType.goto: 'goto',
  IntentType.timerSet: 'timer-set',
  IntentType.timerCheck: 'timer-check',
  IntentType.timerCancel: 'timer-cancel',
  IntentType.ingredients: 'ingredients',
  IntentType.ingredientAmount: 'ingredient-amount',
  IntentType.substitute: 'substitute',
  IntentType.doneness: 'doneness',
  IntentType.duration: 'duration',
  IntentType.tip: 'tip',
  IntentType.thanks: 'thanks',
  IntentType.help: 'help',
  IntentType.unknown: 'unknown',
};

/// Phrases the port deliberately understands better than the web prototype did
/// (it misread English contractions such as "don't").
const _fixedInPort = <String, Map<String, dynamic>>{
  "I don't have vinegar": {'type': 'substitute', 'query': 'vinegar'},
};

void main() {
  final fixture = jsonDecode(File('test/fixtures/original_parser.json').readAsStringSync()) as Map<String, dynamic>;

  group('cooking intents match the original', () {
    for (final c in (fixture['intents'] as List).cast<Map<String, dynamic>>()) {
      test(c['phrase'], () {
        final phrase = c['phrase'] as String;
        final want = _fixedInPort[phrase] ?? c['intent'] as Map<String, dynamic>;
        final got = parseCookingIntent(phrase);
        expect(_typeNames[got.type], want['type']);
        if (want.containsKey('step')) expect(got.step, want['step']);
        if (want.containsKey('seconds')) expect(got.seconds, want['seconds']);
        if (want.containsKey('query')) expect(got.query, want['query']);
        expect(parseDuration(phrase), c['duration']);
      });
    }
  });

  test('timer lengths read from recipe steps match the original', () {
    for (final c in (fixture['stepDurations'] as List).cast<Map<String, dynamic>>()) {
      expect(inferStepDuration(c['step'] as String), c['seconds'], reason: c['step'] as String);
    }
  });

  test('spoken durations match the original', () {
    for (final c in (fixture['formats'] as List).cast<Map<String, dynamic>>()) {
      expect(formatDuration(c['s'] as int), c['en']);
      expect(formatDuration(c['s'] as int, Lang.fil), c['fil']);
    }
  });

  test('spoken text matches the original', () {
    for (final c in (fixture['speech'] as List).cast<Map<String, dynamic>>()) {
      expect(speechText(c['text'] as String, Lang.en), c['en'], reason: c['text'] as String);
      expect(speechText(c['text'] as String, Lang.fil), c['fil'], reason: c['text'] as String);
    }
  });

  test('wake word', () {
    expect(matchWakeWord('Hey KusinAI next step'), 'next step');
    expect(matchWakeWord('hoy kusina set a timer'), 'set a timer');
    expect(matchWakeWord('just talking'), isNull);
  });

  test('"Hello KusinAI" wakes her, with the question in the same breath', () {
    expect(matchWakeWord('Hello KusinAI'), '');
    expect(matchWakeWord('hello kusinai is pork safe pink'), 'is pork safe pink');
    // How speech recognition tends to hear her name
    expect(matchWakeWord('Hello Kusina I how long do I simmer this'), 'how long do I simmer this');
    expect(matchWakeWord('hello cousin eye'), '');
    expect(matchWakeWord('hey cousin AI next step'), 'next step');
    expect(matchWakeWord('hello there'), isNull);
  });

  test('only "Hello KusinAI" interrupts her, not her own voice saying her name', () {
    expect(matchWakeWord('Hello KusinAI stop', greeting: true), 'stop');
    expect(matchWakeWord("Hi! I'm KusinAI, your cooking buddy", greeting: true), isNull);
    expect(matchWakeWord('kusinai', greeting: true), isNull);
  });
}
