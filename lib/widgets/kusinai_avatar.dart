// KusinAI herself: a cook in a bandana whose mouth follows the words she speaks.
// Drawn with a CustomPainter from the original SVG artwork.

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../logic/intents.dart';

enum AvatarMood { listening, thinking, speaking, idle }

const _skin = Color(0xFFE8B48A);
const _skinShade = Color(0xFFD49A6E);
const _hair = Color(0xFF3D2418);
const _hairRim = Color(0xFF8A5638); // warm outline so dark hair reads against the dark screen
const _accent = Color(0xFFF25C5C); // coral bandana

typedef _Mouth = ({double w, double u, double l, double c, double teeth, double tongue});

// Mouth geometry per viseme: width, upper-lip lift, lower-lip drop, corner lift, teeth & tongue visibility
const Map<Viseme, _Mouth> _mouths = {
  Viseme.rest: (w: 10, u: -1.5, l: 3.5, c: 1.5, teeth: 0, tongue: 0),
  Viseme.a: (w: 9.5, u: 5, l: 11, c: 0, teeth: 0.7, tongue: 1),
  Viseme.e: (w: 12, u: 3, l: 5.5, c: 1, teeth: 1, tongue: 0),
  Viseme.o: (w: 6.5, u: 6, l: 8.5, c: 0, teeth: 0, tongue: 0.4),
  Viseme.u: (w: 4.5, u: 3.5, l: 4.5, c: 0, teeth: 0, tongue: 0),
  Viseme.m: (w: 9.5, u: 0.6, l: 1.2, c: 0.5, teeth: 0, tongue: 0),
  Viseme.f: (w: 10, u: 2.5, l: 3, c: 0.5, teeth: 1, tongue: 0),
  Viseme.l: (w: 9, u: 3.5, l: 6.5, c: 0.5, teeth: 0.5, tongue: 1),
  Viseme.s: (w: 11, u: 2, l: 3, c: 0.8, teeth: 1, tongue: 0),
};

_Mouth _lerpMouth(_Mouth a, _Mouth b, double t) => (
      w: ui.lerpDouble(a.w, b.w, t)!,
      u: ui.lerpDouble(a.u, b.u, t)!,
      l: ui.lerpDouble(a.l, b.l, t)!,
      c: ui.lerpDouble(a.c, b.c, t)!,
      teeth: ui.lerpDouble(a.teeth, b.teeth, t)!,
      tongue: ui.lerpDouble(a.tongue, b.tongue, t)!,
    );

const _moodPose = {
  AvatarMood.idle: (rotate: 0.0, brow: 0.0, gaze: Offset.zero),
  AvatarMood.listening: (rotate: -4.0, brow: -2.5, gaze: Offset.zero),
  AvatarMood.thinking: (rotate: 3.0, brow: -1.5, gaze: Offset(2.5, -2.5)),
  AvatarMood.speaking: (rotate: 0.0, brow: -0.5, gaze: Offset.zero),
};

class KusinAIAvatar extends StatefulWidget {
  const KusinAIAvatar({super.key, required this.mood, required this.viseme, required this.level, this.size = 220});

  final AvatarMood mood;

  /// Her current mouth shape.
  final ValueListenable<Viseme> viseme;

  /// Voice / mic loudness 0–1 — gently lifts her head.
  final ValueListenable<double> level;
  final double size;

  @override
  State<KusinAIAvatar> createState() => _KusinAIAvatarState();
}

class _KusinAIAvatarState extends State<KusinAIAvatar> with TickerProviderStateMixin {
  final _repaint = _Repaint();
  late final Ticker _ticker;
  _Mouth _mouth = _mouths[Viseme.rest]!;
  _Mouth _mouthFrom = _mouths[Viseme.rest]!;
  _Mouth _mouthTo = _mouths[Viseme.rest]!;
  Duration _mouthStart = Duration.zero;
  Duration _now = Duration.zero;
  double _rotate = 0;
  double _rotateVelocity = 0;
  double _brow = 0;
  Offset _gaze = Offset.zero;
  bool _blink = false;
  Timer? _blinkTimer;
  Timer? _openTimer;

  @override
  void initState() {
    super.initState();
    widget.viseme.addListener(_onViseme);
    widget.level.addListener(_repaint.ping);
    _ticker = createTicker(_tick)..start();
    _scheduleBlink();
  }

  @override
  void didUpdateWidget(KusinAIAvatar old) {
    super.didUpdateWidget(old);
    if (old.viseme != widget.viseme) {
      old.viseme.removeListener(_onViseme);
      widget.viseme.addListener(_onViseme);
    }
    if (old.level != widget.level) {
      old.level.removeListener(_repaint.ping);
      widget.level.addListener(_repaint.ping);
    }
  }

  @override
  void dispose() {
    widget.viseme.removeListener(_onViseme);
    widget.level.removeListener(_repaint.ping);
    _ticker.dispose();
    _blinkTimer?.cancel();
    _openTimer?.cancel();
    _repaint.dispose();
    super.dispose();
  }

  void _onViseme() {
    _mouthFrom = _mouth;
    _mouthTo = _mouths[widget.viseme.value]!;
    _mouthStart = _now;
  }

  /// Natural, irregular blinking.
  void _scheduleBlink() {
    _blinkTimer = Timer(Duration(milliseconds: 2200 + Random().nextInt(3000)), () {
      _blink = true;
      _openTimer = Timer(const Duration(milliseconds: 130), () => _blink = false);
      _scheduleBlink();
    });
  }

  void _tick(Duration now) {
    final dt = ((now - _now).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _now = now;

    // Mouth morphs between visemes over ~70 ms
    final p = ((now - _mouthStart).inMilliseconds / 70).clamp(0.0, 1.0);
    _mouth = _lerpMouth(_mouthFrom, _mouthTo, 1 - (1 - p) * (1 - p));

    // Head tilt per mood (a spring); a slow sway while idle
    final pose = _moodPose[widget.mood]!;
    final sec = now.inMilliseconds / 1000;
    final target = widget.mood == AvatarMood.idle ? 1.2 * sin(sec * 2 * pi / 6) : pose.rotate;
    final accel = 120 * (target - _rotate) - 14 * _rotateVelocity;
    _rotateVelocity += accel * dt;
    _rotate += _rotateVelocity * dt;

    // Brows and eyes ease towards the mood's pose
    final k = 1 - exp(-dt * 14);
    _brow += (pose.brow - _brow) * k;
    _gaze = Offset.lerp(_gaze, pose.gaze, k)!;
    _repaint.ping();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'KusinAI assistant',
      image: true,
      child: SizedBox(
        width: widget.size,
        height: widget.size * 260 / 240,
        child: CustomPaint(
          painter: _AvatarPainter(this, _repaint),
        ),
      ),
    );
  }
}

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// A tiny SVG path parser — enough for the M / L / C / Q / Z commands in the artwork.
Path svgPath(String d) {
  final tokens = RegExp(r'[MLCQZmlcqz]|-?\d*\.?\d+').allMatches(d).map((m) => m[0]!).toList();
  final path = Path();
  var i = 0;
  var cmd = 'M';
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (RegExp(r'[A-Za-z]').hasMatch(tokens[i])) cmd = tokens[i++];
    switch (cmd) {
      case 'M':
        path.moveTo(n(), n());
        cmd = 'L';
      case 'L':
        path.lineTo(n(), n());
      case 'C':
        path.cubicTo(n(), n(), n(), n(), n(), n());
      case 'Q':
        path.quadraticBezierTo(n(), n(), n(), n());
      case 'Z' || 'z':
        path.close();
    }
  }
  return path;
}

final _bodyPath = svgPath('M 36 262 C 40 216, 82 198, 120 198 C 158 198, 200 216, 204 262 Z');
final _apronPath = svgPath('M 88 262 L 92 220 C 106 226, 134 226, 148 220 L 152 262 Z');
final _strapsPath = svgPath('M 92 220 L 100 200 M 148 220 L 140 200');
final _hairBack = svgPath('M 66 110 C 60 48, 180 48, 174 110 L 182 196 C 158 212, 82 212, 58 196 Z');
final _neck = svgPath('M 106 150 L 106 200 Q 120 208 134 200 L 134 150 Z');
final _face = svgPath('M 120 60 C 152 60, 166 86, 166 112 C 166 146, 146 168, 120 168 C 94 168, 74 146, 74 112 C 74 86, 88 60, 120 60 Z');
final _bunShine = svgPath('M 110 34 Q 118 28 128 32');
final _bangs = svgPath('M 72 112 C 66 64, 100 48, 124 50 C 152 50, 176 72, 168 116 C 162 96, 150 84, 136 78 C 128 90, 104 96, 84 92 C 78 98, 75 104, 72 112 Z');
final _bangsShine = svgPath('M 96 64 C 110 56, 130 56, 146 62');
final _strands = svgPath('M 64 130 L 62 190 M 176 130 L 178 190');
final _bandana = svgPath('M 80 76 C 98 58, 142 58, 160 76 L 158 84 C 140 68, 100 68, 82 84 Z');
final _browL = svgPath('M 91 99 Q 101 93 111 97');
final _browR = svgPath('M 129 97 Q 139 93 149 99');
final _nose = svgPath('M 118 125 Q 120 131 123.5 129');

const _mx = 120.0;
const _my = 147.0;

class _AvatarPainter extends CustomPainter {
  _AvatarPainter(this.s, Listenable repaint) : super(repaint: repaint);

  final _KusinAIAvatarState s;

  Paint _fill(Color c, [double opacity = 1]) => Paint()..color = c.withValues(alpha: c.a * opacity);

  Paint _stroke(Color c, double w, {double opacity = 1}) => Paint()
    ..color = c.withValues(alpha: c.a * opacity)
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _ellipse(Canvas canvas, double cx, double cy, double rx, double ry, Paint p) => canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), p);

  void _rotated(Canvas canvas, double deg, double cx, double cy, void Function() draw) {
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(deg * pi / 180);
    canvas.translate(-cx, -cy);
    draw();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 240;
    canvas.save();
    canvas.scale(unit);

    // Body — orange top with a cream apron
    canvas.drawPath(_bodyPath, _fill(_accent));
    canvas.drawPath(_apronPath, _fill(const Color(0xFFFFF8F0)));
    canvas.drawPath(_strapsPath, _stroke(const Color(0xFFFFF8F0), 4));
    canvas.drawCircle(const Offset(120, 240), 6, _fill(_accent, 0.85));

    // Head tilts around her neck (120, 200) and lifts a little with her voice
    canvas.save();
    canvas.translate(0, -4 * s.widget.level.value.clamp(0.0, 1.0));
    _rotated(canvas, s._rotate, 120, 200, () => _head(canvas));
    canvas.restore();

    canvas.restore();
  }

  void _head(Canvas canvas) {
    final mood = s.widget.mood;

    // Hair (back)
    canvas.drawPath(_hairBack, _fill(_hair));
    canvas.drawPath(_hairBack, _stroke(_hairRim, 2));

    // Neck
    canvas.drawPath(_neck, _fill(_skinShade));

    // Ears + earrings
    _ellipse(canvas, 76, 118, 7, 10, _fill(_skin));
    _ellipse(canvas, 164, 118, 7, 10, _fill(_skin));
    canvas.drawCircle(const Offset(76, 132), 2.6, _fill(const Color(0xFFF5A623)));
    canvas.drawCircle(const Offset(164, 132), 2.6, _fill(const Color(0xFFF5A623)));

    // Face
    canvas.drawPath(_face, _fill(_skin));

    // Hair bun + side-swept bangs
    canvas.drawCircle(const Offset(120, 44), 18, _fill(_hair));
    canvas.drawCircle(const Offset(120, 44), 18, _stroke(_hairRim, 2));
    canvas.drawPath(_bunShine, _stroke(const Color(0xFFA86A48), 2.5, opacity: 0.7));
    canvas.drawPath(_bangs, _fill(_hair));
    canvas.drawPath(_bangsShine, _stroke(const Color(0xFFA86A48), 3, opacity: 0.55));
    canvas.drawPath(_strands, _stroke(const Color(0xFF5A3626), 2, opacity: 0.8));

    // Bandana
    canvas.drawPath(_bandana, _fill(_accent));
    _rotated(canvas, -30, 164, 80, () => _ellipse(canvas, 164, 80, 6, 4, _fill(_accent)));
    _rotated(canvas, 20, 166, 88, () => _ellipse(canvas, 166, 88, 5, 3.5, _fill(const Color(0xFFC93F43))));

    // Eyebrows
    canvas.save();
    canvas.translate(0, s._brow);
    canvas.drawPath(_browL, _stroke(_hair, 2.8));
    canvas.drawPath(_browR, _stroke(_hair, 2.8));
    canvas.restore();

    // Eyes — squash vertically around the eye centre to blink
    for (final cx in const [101.0, 139.0]) {
      canvas.save();
      if (s._blink) {
        canvas.translate(0, 115);
        canvas.scale(1, 0.08);
        canvas.translate(0, -115);
      }
      _ellipse(canvas, cx, 115, 8, 8.5, _fill(Colors.white));
      canvas.save();
      canvas.translate(s._gaze.dx, s._gaze.dy);
      _ellipse(canvas, cx, 116, 5.6, 6.6, _fill(const Color(0xFF3B2416)));
      canvas.drawCircle(Offset(cx, 116.5), 3, _fill(const Color(0xFF120A06)));
      canvas.drawCircle(Offset(cx - 1.8, 113.6), 1.9, _fill(Colors.white));
      canvas.drawCircle(Offset(cx + 1.8, 118), 0.9, _fill(Colors.white));
      canvas.restore();
      canvas.drawPath(
        Path()
          ..moveTo(cx - 9.5, 112)
          ..quadraticBezierTo(cx, 104.5, cx + 9.5, 112),
        _stroke(const Color(0xFF1A0F0A), 2.4),
      );
      canvas.restore();
    }

    // Blush + nose
    final blush = mood == AvatarMood.speaking ? 0.45 : 0.32;
    _ellipse(canvas, 90, 134, 9, 5, _fill(const Color(0xFFFF7F8A), blush));
    _ellipse(canvas, 150, 134, 9, 5, _fill(const Color(0xFFFF7F8A), blush));
    canvas.drawPath(_nose, _stroke(const Color(0xFFC0845A), 1.8));

    // Mouth — morphs between visemes
    final m = s._mouth;
    final y = _my - m.c;
    final mouth = Path()
      ..moveTo(_mx - m.w, y)
      ..quadraticBezierTo(_mx, _my - 2 * m.u, _mx + m.w, y)
      ..quadraticBezierTo(_mx, _my + 2 * m.l, _mx - m.w, y)
      ..close();
    canvas.drawPath(mouth, _fill(const Color(0xFF6B1F2A)));
    canvas.save();
    canvas.clipPath(mouth);
    if (m.teeth > 0.01) canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(_mx - 13, _my - 9, 26, 6), const Radius.circular(2)), _fill(Colors.white, m.teeth));
    if (m.tongue > 0.01) _ellipse(canvas, _mx, _my + 9, 7, 5, _fill(const Color(0xFFE06A7A), m.tongue));
    canvas.restore();
    canvas.drawPath(mouth, _stroke(const Color(0xFFC4505F), 1.8));
  }

  @override
  bool shouldRepaint(_AvatarPainter old) => true;
}
