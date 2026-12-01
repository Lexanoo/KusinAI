import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/logic/assistant_types.dart';
import 'package:kusinai/logic/cooking_brain.dart';
import 'package:kusinai/logic/cooking_session.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final session = CookingSession.instance;
  final adobo = recipes.first;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    session.end();
  });

  test('the clock reads hours:minutes:seconds', () {
    expect(formatClock(0), '00:00:00');
    expect(formatClock(59), '00:00:59');
    expect(formatClock(5 * 60), '00:05:00');
    expect(formatClock(3600 + 5 * 60 + 9), '01:05:09');
    expect(formatClock(12 * 3600), '12:00:00');
  });

  test('a dish chosen with KusinAI can be continued until it is finished', () {
    session.update(CookingState.start(adobo));
    expect(session.resumable?.step, 0);
    session.update(session.state!.copyWith(step: 2, done: [0, 1]));
    expect(session.resumable?.step, 2);
    // Finishing every step ends the offer
    session.update(session.state!.copyWith(done: [for (var i = 0; i < adobo.steps.length; i++) i]));
    expect(session.resumable, isNull);
  });

  test('switching language carries on from the same step', () {
    final s = CookingState.start(adobo).copyWith(step: 2, done: [0, 1]);
    final fil = continueIn(s, Lang.fil);
    expect(fil.speech, 'Step 3: ${stepText(adobo, 2, Lang.fil)}');
    expect((fil.card as StepCard).index, 2);
    // Not started yet: the dish again, in the new language
    expect(continueIn(CookingState.start(adobo), Lang.fil).speech, contains('simulan'));
  });

  test('a conversation without a dish can be picked up again', () {
    session.end();
    session.rememberChat(const AssistantReply('How about Sinigang? It fits the rainy weather.'));
    expect(session.chat?.speech, contains('Sinigang'));
    // Choosing a dish turns it into "Continue cooking" instead
    session.update(CookingState.start(adobo));
    expect(session.chat, isNull);
    session.forgetChat();
  });

  test('the session survives a restart, timer included', () {
    session.update(CookingState.start(adobo).copyWith(step: 3, done: [0, 1, 2]));
    session.startTimer(600);
    final saved = session.snapshot()!;
    session.end();
    expect(session.state, isNull);
    session.restore(saved);
    expect(session.state?.recipe?.id, adobo.id);
    expect(session.state?.step, 3);
    expect(session.timer.active, isTrue);
    expect(session.timer.seconds, inInclusiveRange(598, 600));
    session.end();
    expect(session.timer.active, isFalse);
  });

  test('switching dishes clears the old timer; going back to the menu ends the session', () {
    session.update(CookingState.start(adobo).copyWith(step: 1));
    session.startTimer(60);
    session.update(CookingState.start(recipes[1]));
    expect(session.timer.active, isFalse);
    session.update(const CookingState.start(null));
    expect(session.state, isNull);
  });

  test('coming back, she says where you left off', () {
    final r = resumeGreeting(CookingState.start(adobo).copyWith(step: 2), Lang.en);
    expect(r.speech, startsWith('Welcome back!'));
    expect(r.speech, contains('step 3 of ${adobo.steps.length}'));
    expect((r.card as StepCard).index, 2);
  });

  test('"set the timer" uses the step\'s own time', () {
    const idle = TimerView(seconds: 0, total: 0, active: false);
    // Step 1: "...marinate for at least 30 minutes."
    expect(respond('set the timer', CookingState.start(adobo), idle, Lang.en).timerStart, 1800);
    expect(respond('mag-timer', CookingState.start(adobo), idle, Lang.fil).timerStart, 1800);
    // A time the cook says wins
    expect(respond('set a timer for 3 minutes', CookingState.start(adobo), idle, Lang.en).timerStart, 180);
    // Step 3, "Heat 2 tbsp oil...", has no time: no timer, she asks for one
    final none = respond('set the timer', CookingState.start(adobo).copyWith(step: 2), idle, Lang.en);
    expect(none.timerStart, isNull);
    expect(none.reply.speech, contains('no set time'));
  });
}
