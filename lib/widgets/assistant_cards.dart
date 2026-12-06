// The cards shown under KusinAI's caption.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../logic/assistant_text.dart';
import '../logic/assistant_types.dart';
import '../logic/lang.dart';
import '../theme.dart';
import 'skeleton.dart';
import 'ui.dart';

BoxDecoration _glass(double radius) => BoxDecoration(
      color: Colors.white.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    );

class ReplyCard extends StatelessWidget {
  const ReplyCard({super.key, required this.card, required this.timer, required this.lang, required this.onPick, this.onSeeBadges});

  final AssistantCard card;
  final TimerView timer;
  final Lang lang;

  /// Tapping a dish in the menu card asks for it, as if the cook said its name.
  final ValueChanged<String> onPick;

  /// Opens the profile's badges (the button on the "dish is ready" card).
  final VoidCallback? onSeeBadges;

  @override
  Widget build(BuildContext context) {
    final t = uiText(lang);
    switch (card) {
      case RecipeCard c:
        return Container(
          decoration: _glass(24),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(16), child: RecipeImage(c.image, width: 80, height: 80, dark: true)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: ts(16, weight: FontWeight.w700, color: Colors.white)),
                if (c.subtitle != null) Text(c.subtitle!, style: ts(12, color: white50, style: FontStyle.italic)),
                const SizedBox(height: 4),
                Text('${formatCookTime(c.minutes)} ·${c.steps} ${t['steps']} · ${c.difficulty}', style: ts(12, weight: FontWeight.w600, color: KColors.amber)),
              ]),
            ),
          ]),
        );

      case MenuCard c:
        return LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth - 8) / 2;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final it in c.items)
              Tap(
                onTap: () => onPick(it.name),
                child: Container(
                  width: w,
                  decoration: _glass(16),
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(12), child: RecipeImage(it.image, width: 40, height: 40, dark: true)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, weight: FontWeight.w700, color: Colors.white)),
                        Text(formatCookTime(it.minutes), style: ts(11, color: white50)),
                      ]),
                    ),
                  ]),
                ),
              ),
          ]);
        });

      case SuggestionCard c:
        return Container(
          decoration: _glass(24),
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(lang == Lang.fil ? 'SWAK NGAYON' : 'SUGGESTED FOR NOW', style: ts(11, weight: FontWeight.w700, color: Brand.accentBright, spacing: 0.6)),
              const Spacer(),
              if (c.headline != null)
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                    child: Text(c.headline!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, weight: FontWeight.w600, color: Colors.white)),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            for (final it in c.items)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Tap(
                  scale: 0.98,
                  label: it.name,
                  onTap: () => onPick(it.name),
                  child: Container(
                    decoration: _glass(16),
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(12), child: RecipeImage(it.image, width: 54, height: 54, dark: true)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w600, color: Colors.white)),
                          Text(it.reason, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(11.5, color: white70, height: 1.35)),
                        ]),
                      ),
                      const SizedBox(width: 6),
                      Icon(LucideIcons.chevronRight, size: 18, color: Colors.white.withValues(alpha: 0.7)),
                    ]),
                  ),
                ),
              ),
          ]),
        );

      // Steps are spoken and captioned only; no step card or progress bar
      case StepCard _:
        return const SizedBox.shrink();

      case TimerCard _:
        final pct = timer.total > 0 ? timer.seconds / timer.total : 0.0;
        return Container(
          decoration: _glass(24),
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            SizedBox(
              width: 72,
              height: 72,
              child: Stack(alignment: Alignment.center, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: pct),
                  duration: const Duration(seconds: 1),
                  builder: (context, v, _) => CustomPaint(size: const Size(72, 72), painter: _RingPainter(v)),
                ),
                const Icon(LucideIcons.timer, size: 20, color: KColors.amber),
              ]),
            ),
            const SizedBox(width: 16),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(timer.active ? t['timerRunning']! : t['timerIdle']!, style: ts(12, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.55))),
              Text(formatClock(timer.seconds), style: ts(32, weight: FontWeight.w700, color: Colors.white, spacing: -0.5).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ]),
        );

      case IngredientsCard c:
        return Container(
          decoration: _glass(24),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(children: [
            for (var i = 0; i < c.items.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: i > 0 ? Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))) : null),
                child: Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: c.items[i].image.isNotEmpty
                        ? RecipeImage(c.items[i].image, width: 44, height: 44, dark: true)
                        : Container(width: 44, height: 44, color: Colors.white.withValues(alpha: 0.08), child: Icon(LucideIcons.carrot, size: 18, color: white50)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(c.items[i].name, style: ts(14, color: Colors.white))),
                  Text(c.items[i].amount, style: ts(13, weight: FontWeight.w700, color: KColors.amber)),
                ]),
              ),
          ]),
        );

      case SubstituteCard c:
        return Container(
          decoration: _glass(24),
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: Box(
                radius: 16,
                color: Colors.white.withValues(alpha: 0.06),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t['insteadOf']!, style: ts(10, weight: FontWeight.w700, color: white50, spacing: 0.5)),
                  Text(c.from, style: ts(14, color: white70, decoration: TextDecoration.lineThrough)),
                ]),
              ),
            ),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Icon(LucideIcons.arrowRight, size: 18, color: KColors.amber)),
            Expanded(
              child: Box(
                radius: 16,
                color: KColors.orange.withValues(alpha: 0.18),
                border: Border.all(color: KColors.orange.withValues(alpha: 0.35)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t['use']!, style: ts(10, weight: FontWeight.w700, color: Brand.accentBright, spacing: 0.5)),
                  Text(c.to, style: ts(14, weight: FontWeight.w600, color: Colors.white)),
                ]),
              ),
            ),
          ]),
        );

      case WebSourcesCard c:
        return Container(
          width: double.infinity,
          decoration: _glass(24),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(c.searching ? LucideIcons.search : LucideIcons.globe, size: 14, color: KColors.amber),
              const SizedBox(width: 6),
              Text(c.searching ? 'SEARCHING THE WEB' : 'FROM THE WEB', style: ts(10, weight: FontWeight.w700, color: Brand.accentBright, spacing: 0.5)),
              if (c.searching) ...[
                const SizedBox(width: 8),
                const SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: KColors.amber)),
              ],
            ]),
            const SizedBox(height: 6),
            Text('“${c.question}”', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w600, color: Colors.white, height: 1.3)),
            if (c.sources.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Sources', style: ts(10, weight: FontWeight.w700, color: white50, spacing: 0.5)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final s in c.sources.take(4))
                  Box(
                    radius: 999,
                    color: Colors.white.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, color: white70)),
                  ),
              ]),
            ],
          ]),
        );

      case DoneCard c:
        return Container(
          width: double.infinity,
          decoration: _glass(24),
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            const Text('🎉', style: TextStyle(fontSize: 40)),
            const SizedBox(height: 4),
            Text(fill(t['dishReady']!, {'name': c.recipe}), textAlign: TextAlign.center, style: ts(17, weight: FontWeight.w700, color: Colors.white)),
            Text('Kain na! 🍚', style: ts(13, color: white60)),
            if (c.badges.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(lang == Lang.fil ? 'BAGONG BADGE' : (c.badges.length == 1 ? 'NEW BADGE' : 'NEW BADGES'), style: ts(11, weight: FontWeight.w700, color: Brand.accentBright, spacing: 0.6)),
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                for (final b in c.badges)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                    child: Text('${b.icon} ${b.label}', style: ts(13, weight: FontWeight.w600, color: Colors.white)),
                  ),
              ]),
            ],
            if (onSeeBadges != null) ...[
              const SizedBox(height: 14),
              Tap(
                onTap: onSeeBadges,
                label: lang == Lang.fil ? 'Tingnan ang mga badge ko' : 'See my badges',
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(color: Brand.accent, borderRadius: BorderRadius.circular(999)),
                  child: Text(lang == Lang.fil ? 'Tingnan ang mga badge ko' : 'See my badges', style: ts(14, weight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            ],
          ]),
        );
    }
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.pct);

  final double pct;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: 30);
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    final arc = Paint()
      ..color = KColors.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(rect.center, 30, track);
    if (pct > 0) canvas.drawArc(rect, -pi / 2, 2 * pi * pct, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.pct != pct;
}
