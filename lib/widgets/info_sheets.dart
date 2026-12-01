// Help & FAQ and the Cooking Guide for Beginners, shown from the profile.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';

import '../theme.dart';
import 'skeleton.dart';
import 'ui.dart';

typedef InfoItem = ({String title, String body});

const helpFaq = <InfoItem>[
  (
    title: 'How do I talk to KusinAI?',
    body: 'Open AI Cooking Mode (the Cook tab, or "Start Cooking" on a recipe), then just talk. If the mic is off, tap it. '
        'You can also tap "Type instead" or one of the suggestion chips.',
  ),
  (
    title: 'What can I ask her?',
    body: 'Anything about Filipino cooking: "next step", "repeat that", "set a timer for 10 minutes", '
        '"what can I use instead of tamarind?", "is the chicken cooked?", or "let\'s cook something else". '
        'She only talks about Filipino food.',
  ),
  (
    title: 'Can she speak Tagalog?',
    body: 'Yes. Tap EN / FIL at the top of the cooking assistant. '
        'She answers in Tagalog / Taglish and understands it too.',
  ),
  (
    title: 'Her voice sounds like a man or a robot',
    body: 'Profile → KusinAI\'s voice lets you hear every voice on your phone and pick the girl voice you like, '
        'for English and Filipino separately. For more voices, install "Filipino" in your phone\'s '
        'Settings → Text-to-speech → Google → Install voice data.',
  ),
  (
    title: 'What is hands-free mode?',
    body: 'In Cooking Mode the microphone stays on, so you never have to touch the phone with messy hands. '
        'Say "Hello KusinAI" any time, even while she\'s talking: she stops and listens. You can ask right away '
        '("Hello KusinAI, how long do I simmer this?"). Kitchen noise and other people talking won\'t cut her off.',
  ),
  (
    title: 'Do timers work when I leave the app?',
    body: 'Yes. When a timer finishes while KusinAI is in the background, your phone shows a notification. '
        'Turn this on or off with Notifications in your profile.',
  ),
  (
    title: 'How do I earn badges and level up?',
    body: 'Finish a dish in AI Cooking Mode (go through to the last step). Every dish you finish counts toward your streak '
        'and badges, and each different dish moves your level up. The levels grow with the app: the more dishes there are, '
        'the more you cook to reach Master. Tap a badge to see how to earn it.',
  ),
  (
    title: 'The mic doesn\'t work',
    body: 'Allow microphone access for KusinAI in your phone\'s Settings → Apps → KusinAI → Permissions. '
        'You can always type instead.',
  ),
  (
    title: 'I forgot my password',
    body: 'Sign out, then tap "Forgot password?" on the sign-in screen. We\'ll email you a reset link.',
  ),
];

const beginnerGuide = <InfoItem>[
  (
    title: '🧄 Gisa: the start of almost every ulam',
    body: 'Sauté garlic first in medium heat until light golden, then onion until soft, then tomato if the dish uses it. '
        'Burnt garlic turns bitter, so lower the heat if it browns too fast.',
  ),
  (
    title: '🥄 Measuring without measuring cups',
    body: '1 tablespoon ≈ 3 teaspoons. A regular kutsara is about 1 tablespoon, a kutsarita about 1 teaspoon. '
        '1 cup ≈ 250 ml, roughly one regular drinking glass.',
  ),
  (
    title: '🍲 Simmer vs. boil',
    body: 'Boiling is big, rolling bubbles. Simmering is small, lazy bubbles. Most Filipino stews (adobo, sinigang, bulalo) '
        'get tender from a long, gentle simmer, not a hard boil.',
  ),
  (
    title: '🧂 Season little by little',
    body: 'Patis, toyo and bagoong are salty. Add a little, taste, then add more. You can always add salt, but you can\'t take it out.',
  ),
  (
    title: '🍗 Is the meat cooked?',
    body: 'Chicken: juices run clear and the thickest part reaches 74°C (165°F). Pork and beef for stews: a fork slides in easily. '
        'When in doubt, cook a few minutes more.',
  ),
  (
    title: '🔪 Kitchen safety',
    body: 'Curl your fingertips in when slicing. Turn pot handles away from the edge. Dry meat before frying and lower it in '
        'away from you, since water makes hot oil splatter.',
  ),
  (
    title: '🧊 Food safety',
    body: 'Keep raw meat away from vegetables, and use a separate board if you can. Don\'t leave cooked food out for more than '
        '2 hours, and keep leftovers in the fridge for up to 3–4 days.',
  ),
  (
    title: '🛒 Pantry staples for Filipino cooking',
    body: 'Garlic, onion, soy sauce (toyo), vinegar (suka), fish sauce (patis), black peppercorns, bay leaves (laurel), '
        'cooking oil and rice. With these you can already cook adobo, sinangag and more.',
  ),
  (
    title: '🍚 Perfect rice',
    body: 'Rinse the rice 2–3 times. Use about 1 cup water per cup of rice (or the first knuckle of your finger above the rice). '
        'Cook on low once it boils, then rest 10 minutes covered before opening.',
  ),
];

Future<void> showInfoSheet(BuildContext context, {required String title, required IconData icon, required List<InfoItem> items}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (context) {
        final pad = MediaQuery.paddingOf(context);
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
          decoration: BoxDecoration(color: context.palette.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
          padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + pad.bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Center(child: Box(width: 40, height: 4, radius: 2, color: context.palette.border)),
            const SizedBox(height: 14),
            Row(children: [
              Box(width: 36, height: 36, radius: 12, gradient: brandGradient, alignment: Alignment.center, child: Icon(icon, size: 18, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: ts(19, weight: FontWeight.w800))),
            ]),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Box(
                      radius: 16,
                      clip: true,
                      shadows: shadow(1, context.palette.shadow),
                      child: Material(
                        color: context.palette.surface,
                        child: Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          iconColor: context.palette.primaryText,
                          collapsedIconColor: context.palette.textFaint,
                          title: Text(item.title, style: ts(14, weight: FontWeight.w700)),
                          children: [Align(alignment: Alignment.centerLeft, child: Text(item.body, style: ts(13.5, color: context.palette.textMuted, height: 1.6)))],
                        ),
                      ),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        );
      },
    );

/// Today's cooking tip (a different one each day, from the app's recipes), with a shortcut to that dish.
Future<void> showDailyTip(BuildContext context, {required ValueChanged<Recipe> onCook}) {
  final all = [for (final r in recipes) for (final t in r.tips) (recipe: r, tip: t)];
  final now = DateTime.now();
  final dayOfYear = now.difference(DateTime(now.year)).inDays;
  final pick = all[dayOfYear % all.length];
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (sheet) => Container(
      decoration: BoxDecoration(color: context.palette.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
      padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + MediaQuery.paddingOf(sheet).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Center(child: Box(width: 40, height: 4, radius: 2, color: context.palette.border)),
        const SizedBox(height: 14),
        Text("TODAY'S KUSINAI TIP", style: ts(11, weight: FontWeight.w700, color: context.palette.primaryText, spacing: 0.6)),
        const SizedBox(height: 10),
        Box(
          radius: 20,
          color: context.palette.surface,
          shadows: shadow(1, context.palette.shadow),
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('💡', style: TextStyle(fontSize: 26)),
            const SizedBox(width: 12),
            Expanded(child: Text(pick.tip, style: ts(15, color: context.palette.textMuted, height: 1.6))),
          ]),
        ),
        const SizedBox(height: 12),
        Tap(
          scale: 0.98,
          label: 'Open ${pick.recipe.name}',
          onTap: () {
            Navigator.of(sheet).pop();
            onCook(pick.recipe);
          },
          child: Box(
            radius: 16,
            color: context.palette.surface,
            shadows: shadow(1, context.palette.shadow),
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(12), child: RecipeImage(pick.recipe.image, width: 48, height: 48)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('FROM THE RECIPE', style: ts(10, weight: FontWeight.w700, color: context.palette.textSubtle, spacing: 0.4)),
                  Text(pick.recipe.name, style: ts(14, weight: FontWeight.w700)),
                ]),
              ),
              Icon(LucideIcons.chevronRight, size: 18, color: context.palette.primaryText),
            ]),
          ),
        ),
      ]),
    ),
  );
}
