// Gemini Live captions keep only English and Tagalog (Latin letters).

import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/gemini_live.dart';
import 'package:kusinai/logic/live_cooking.dart';

void main() {
  test('Gemini 3.8 Live comes first, and a model that failed is skipped for 10 minutes', () {
    resetModelRest();
    final now = DateTime(2026, 12, 1, 12);
    expect(liveModels.first, 'gemini-3.8-live');
    expect(liveModels.toSet(), hasLength(liveModels.length), reason: 'no model listed twice');
    expect(modelsToTry(now), liveModels);

    restModel('gemini-3.8-live', now);
    expect(modelsToTry(now).first, 'gemini-3.8-live-extended-thinking');
    expect(modelsToTry(now.add(const Duration(minutes: 11))).first, 'gemini-3.8-live');

    // Every model resting: try them all anyway rather than give up
    for (final m in liveModels) {
      restModel(m, now);
    }
    expect(modelsToTry(now), liveModels);
    resetModelRest();
  });

  test('her hearing expects Tagalog cooking words and the dish names', () {
    final words = liveVocabulary();
    expect(words, containsAll(['sibuyas', 'bawang', 'igisa', 'Sinigang na Baboy', 'KusinAI']));
    expect(words.toSet(), hasLength(words.length), reason: 'no word listed twice');
    expect(words.length, lessThanOrEqualTo(1000), reason: "Gemini's limit");
  });

  test('English, Tagalog and Taglish captions are kept as they are', () {
    for (final s in ["Next step na, please.", "Ilang minuto pa 'yung sibuyas?", 'Set the timer for 5 minutes', 'Niño, piña, café — 180°C!']) {
      expect(latinOnly(s), s);
    }
  });

  test('words heard in other scripts are dropped', () {
    expect(latinOnly('अगला कदम'), '');
    expect(latinOnly('下一步 next step'), 'next step');
    expect(latinOnly('Sige, التالي ayan'), 'Sige, ayan');
    expect(latinOnly('다음 단계'), '');
    expect(latinOnly('Привет'), '');
  });
}
