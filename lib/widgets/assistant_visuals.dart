// The voice assistant's visual pieces: mic button, edge glow, synced caption and small controls.

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'ui.dart';

enum Phase { listening, thinking, speaking, idle }

/// Caption that lights up each word as she says it.
class SyncedCaption extends StatelessWidget {
  const SyncedCaption({super.key, required this.text, required this.wordAt, required this.speaking});

  final String text;

  /// Character index of the word being spoken (-1 when none).
  final int wordAt;
  final bool speaking;

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'\S+').allMatches(text).toList();
    return Text.rich(
      TextSpan(children: [
        for (final w in words)
          () {
            final current = speaking && wordAt >= w.start && wordAt < w.end;
            final said = speaking ? wordAt >= w.end : true;
            return TextSpan(
              text: '${w[0]} ',
              style: TextStyle(
                color: current ? Brand.accentBright : (said ? Colors.white : Colors.white.withValues(alpha: 0.86)),
                shadows: current ? const [Shadow(color: Color(0xCCE5483D), blurRadius: 14)] : null,
              ),
            );
          }(),
      ]),
      textAlign: TextAlign.center,
      style: ts(19, weight: FontWeight.w600, height: 1.45, spacing: -0.2, color: Colors.white),
    );
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton({super.key, required this.child, required this.label, required this.onTap, this.active = false});

  final Widget child;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tap(
      scale: 0.9,
      label: label,
      onTap: onTap,
      child: Box(
        width: 48,
        height: 48,
        radius: 24,
        color: active ? KColors.orange.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}

/// The single microphone button — rings swell with your voice.
class MicButton extends StatelessWidget {
  const MicButton({super.key, required this.phase, required this.level, required this.onTap});

  final Phase phase;
  final ValueListenable<double> level;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final listening = phase == Phase.listening;
    return Tap(
      scale: 0.92,
      label: listening ? 'Stop listening' : 'Talk to KusinAI',
      onTap: onTap,
      child: SizedBox(
        width: 80,
        height: 80,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          if (listening)
            ValueListenableBuilder<double>(
              valueListenable: level,
              builder: (context, l, _) => Stack(alignment: Alignment.center, children: [
                Transform.scale(scale: 1 + 0.9 * l, child: Box(width: 80, height: 80, radius: 40, color: KColors.orange.withValues(alpha: 0.15))),
                Transform.scale(scale: 1 + 0.45 * l, child: Box(width: 80, height: 80, radius: 40, color: KColors.orange.withValues(alpha: 0.28))),
              ]),
            ),
          if (phase == Phase.thinking)
            Looping(
              duration: const Duration(milliseconds: 900),
              curve: Curves.linear,
              builder: (context, t, child) => Transform.rotate(angle: t * 2 * pi, child: child),
              child: const SizedBox(width: 92, height: 92, child: CircularProgressIndicator(value: 0.25, strokeWidth: 3, color: KColors.amber, backgroundColor: Color(0x1FFFFFFF))),
            ),
          Opacity(
            opacity: phase == Phase.speaking ? 0.85 : 1,
            child: Box(
              width: 80,
              height: 80,
              radius: 40,
              color: listening ? Colors.white : null,
              gradient: listening ? null : brandGradient,
              shadows: listening ? [BoxShadow(color: Colors.white.withValues(alpha: 0.35), blurRadius: 30)] : [BoxShadow(color: KColors.orange.withValues(alpha: 0.45), offset: const Offset(0, 10), blurRadius: 30)],
              alignment: Alignment.center,
              child: Icon(LucideIcons.mic, size: 34, color: listening ? KColors.orange : Colors.white),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Edge glow — the rotating colour ring around the screen edge
// ---------------------------------------------------------------------------

const _spectrum = [Brand.accentBright, Color(0xFFE8A27E), Brand.accent, Color(0xFFE8A27E), Brand.accentBright];

/// A soft glow plus a crisp line around the screen edge, brighter as she listens or talks.
class EdgeGlow extends StatefulWidget {
  const EdgeGlow({super.key, required this.phase, required this.level});

  final Phase phase;
  final ValueListenable<double> level;

  @override
  State<EdgeGlow> createState() => _EdgeGlowState();
}

class _EdgeGlowState extends State<EdgeGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  double _angle = 0;
  Duration? _last;

  double get _secondsPerTurn => widget.phase == Phase.thinking ? 1.6 : (widget.phase == Phase.idle ? 10 : 4);

  @override
  void initState() {
    super.initState();
    _spin.addListener(() {
      final now = _spin.lastElapsedDuration ?? Duration.zero;
      final dt = _last == null ? 0.0 : max(0, (now - _last!).inMicroseconds) / 1e6;
      _last = now;
      _angle = (_angle + dt / _secondsPerTurn * 2 * pi) % (2 * pi);
    });
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.phase == Phase.idle ? 0.35 : 0.85;
    return IgnorePointer(
      child: ValueListenableBuilder<double>(
        valueListenable: widget.level,
        builder: (context, l, child) => Opacity(opacity: min(1.0, base + l * 0.4), child: child),
        child: CustomPaint(painter: _EdgePainter(this), size: Size.infinite),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.state) : super(repaint: state._spin);

  final _EdgeGlowState state;

  @override
  void paint(Canvas canvas, Size size) {
    final a = state._angle;
    final shader = SweepGradient(colors: _spectrum, transform: GradientRotation(a)).createShader(Offset.zero & size);
    // Sized to the screen (designed on a 390-wide phone): thinner on small phones, fuller on big
    // ones and tablets, with corners that follow the display's rounding
    final scale = (size.shortestSide / 390).clamp(0.75, 1.6);
    final corner = (size.shortestSide * 0.1).clamp(24.0, 56.0);
    void ring(double stroke, double opacity, [double blur = 0]) {
      final rect = (Offset.zero & size).deflate(stroke / 2);
      final paint = Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = Colors.white.withValues(alpha: opacity);
      if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(max(0, corner - stroke / 2))), paint);
      canvas.restore();
    }

    ring(22 * scale, 0.9, 14 * scale);
    ring(4 * scale, 1);
  }

  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
