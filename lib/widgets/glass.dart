// Glassmorphism pieces: frosted cards over soft colour blobs, and the 3D plates that show off each dish.

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'skeleton.dart';
import 'ui.dart';

/// A Liquid Glass card: blurs and brightens what's behind it, with a light catching its top edge.
/// [blur] 0 skips the (costly) blur, for long lists: the card is then a solid iOS surface.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 24, this.padding, this.blur = 24, this.width, this.height, this.elevation = 2, this.fill, this.liquid = false});

  /// Real liquid glass: clear, bending what's behind it at the edges with a rainbow fringe (a GPU
  /// shader). Only where the phone's renderer supports it; otherwise the usual frosted glass.
  final bool liquid;

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final double? width;
  final double? height;

  /// Shadow strength 0–4.
  final int elevation;

  /// Override the glass fill (e.g. a tinted glass).
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final r = BorderRadius.circular(radius);
    final frosted = blur > 0;
    // Liquid glass is clearer than frosted glass, so the bending shows through
    final color = fill ?? (frosted ? (liquid ? p.glass.withValues(alpha: p.glass.a * (p.isDark ? 0.75 : 0.45)) : p.glass) : p.surface);
    Widget body = CustomPaint(
      foregroundPainter: _GlassEdge(radius: radius, light: p.glassBorder, dark: p.isDark, frosted: frosted),
      child: Container(width: width, height: height, padding: padding, color: color, child: child),
    );
    if (frosted) {
      final frost = ui.ImageFilter.compose(outer: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), inner: _vibrancy);
      body = liquid
          ? _LiquidBackdrop(radius: radius, dark: p.isDark, fallback: frost, child: body)
          : BackdropFilter(filter: frost, child: body);
    }
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: elevation == 0 ? null : shadow(elevation, p.shadow)),
      child: ClipRRect(borderRadius: r, child: body),
    );
  }
}

/// The backdrop of a liquid [Glass]: the shaders/liquid_glass.frag lens over whatever is behind it.
/// The shader works in screen pixels, so this measures where the glass is after each layout. Until
/// the shader has loaded (or where it can't run, e.g. Windows) it shows [fallback], the frosted glass.
class _LiquidBackdrop extends StatefulWidget {
  const _LiquidBackdrop({required this.radius, required this.dark, required this.fallback, required this.child});

  final double radius;
  final bool dark;
  final ui.ImageFilter fallback;
  final Widget child;

  @override
  State<_LiquidBackdrop> createState() => _LiquidBackdropState();
}

class _LiquidBackdropState extends State<_LiquidBackdrop> {
  static Future<ui.FragmentProgram?>? _loading;
  static ui.FragmentProgram? _program;

  static Future<ui.FragmentProgram?> _load() => _loading ??= ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag').then<ui.FragmentProgram?>((p) => _program = p).catchError((Object e) {
        debugPrint('Liquid glass shader unavailable, using frosted glass: $e');
        return null;
      });

  ui.FragmentShader? _shader;

  /// Where the glass is on screen, in physical pixels (what the shader sees).
  Rect? _rect;

  bool get _supported => ui.ImageFilter.isShaderFilterSupported;

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    if (_program != null) {
      _shader = _program!.fragmentShader();
    } else {
      _load().then((p) {
        if (p != null && mounted) setState(() => _shader = p.fragmentShader());
      });
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  /// After layout: if the glass moved or resized, rebuild with its new place.
  void _measure(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final r = (box.localToGlobal(Offset.zero) & box.size);
    final rect = Rect.fromLTWH(r.left * dpr, r.top * dpr, r.width * dpr, r.height * dpr);
    if (rect != _rect) setState(() => _rect = rect);
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    final rect = _rect;
    if (shader == null || rect == null) return BackdropFilter(filter: widget.fallback, child: widget.child);

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final screen = MediaQuery.sizeOf(context) * dpr;
    shader
      ..setFloat(0, screen.width) // uSize (the engine may set this itself)
      ..setFloat(1, screen.height)
      ..setFloat(2, rect.left) // uRect
      ..setFloat(3, rect.top)
      ..setFloat(4, rect.width)
      ..setFloat(5, rect.height)
      ..setFloat(6, widget.radius * dpr) // uRadius
      ..setFloat(7, 16 * dpr) // uBand: the curved edge, 16 px deep
      ..setFloat(8, 14 * dpr) // uStrength: how far the edge pulls the picture
      ..setFloat(9, 0.35) // uDispersion: the rainbow fringe
      ..setFloat(10, widget.dark ? 0.04 : 0.10) // uFrost
      ..setFloat(11, widget.dark ? 1 : 0) // uDark
      ..setFloat(12, 4 * dpr); // uSoften: blur behind the labels, edge stays sharp
    return BackdropFilter(filter: ui.ImageFilter.shader(shader), child: widget.child);
  }
}

/// iOS "vibrancy": what shows through glass is a little more colourful.
final _vibrancy = () {
  const s = 1.6;
  const lr = 0.2126 * (1 - s), lg = 0.7152 * (1 - s), lb = 0.0722 * (1 - s);
  return ui.ColorFilter.matrix(<double>[lr + s, lg, lb, 0, 0, lr, lg + s, lb, 0, 0, lr, lg, lb + s, 0, 0, 0, 0, 0, 1, 0]);
}();

/// The glass's rim: bright where the light hits the top, fading to a hairline at the bottom.
class _GlassEdge extends CustomPainter {
  const _GlassEdge({required this.radius, required this.light, required this.dark, required this.frosted});

  final double radius;
  final Color light;
  final bool dark;
  final bool frosted;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(radius));
    final top = dark ? Colors.white.withValues(alpha: frosted ? 0.28 : 0.10) : Colors.white.withValues(alpha: frosted ? 0.95 : 0);
    final bottom = dark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: frosted ? 0.04 : 0.05);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassEdge old) => old.radius != radius || old.light != light || old.dark != dark || old.frosted != frosted;
}

/// The page background: the iOS system grey with a warm glow of sili red and mango at the top.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final size = MediaQuery.sizeOf(context);
    Widget glow(Color c, double d) => IgnorePointer(
          child: Container(
            width: d,
            height: d,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [c, c.withValues(alpha: 0)])),
          ),
        );
    return ColoredBox(
      color: p.bg,
      child: Stack(
        children: [
          Positioned(top: -size.width * 0.6, left: -size.width * 0.3, child: glow(p.blobs[0], size.width * 1.3)),
          Positioned(top: -size.width * 0.5, right: -size.width * 0.5, child: glow(p.blobs[1], size.width * 1.2)),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

/// A dish on a plate, seen from above with depth: rim, inner shading, highlight and a floor shadow.
/// [tilt] (-1…1 on each axis) leans it in 3D; [spin] turns the food (radians).
class Plate extends StatelessWidget {
  const Plate({super.key, required this.image, required this.size, this.tilt = Offset.zero, this.spin = 0, this.lift = 0, this.rim = true});

  final String image;
  final double size;
  final Offset tilt;
  final double spin;

  /// 0–1: raises the plate off the table (bigger, softer shadow).
  final double lift;
  final bool rim;

  @override
  Widget build(BuildContext context) {
    // A wide, restaurant-style rim; the food sits as a portion in the middle
    final rimWidth = rim ? size * 0.12 : 0.0;
    final food = size - rimWidth * 2;
    final portion = rim ? food * 0.94 : food;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..rotateX(-tilt.dy * 0.45)
      ..rotateY(tilt.dx * 0.45);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // Floor shadow: moves opposite the tilt and spreads as the plate lifts
          Positioned(
            left: size * 0.08 - tilt.dx * size * 0.06,
            right: size * 0.08 + tilt.dx * size * 0.06,
            top: size * (0.18 + 0.06 * lift) - tilt.dy * size * 0.05,
            bottom: -size * (0.10 + 0.08 * lift) - tilt.dy * size * 0.05,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28 - 0.08 * lift),
                      blurRadius: size * (0.12 + 0.08 * lift),
                      spreadRadius: -size * 0.04,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (rim) ...[
                    // Plate thickness (a darker disc just below) and the glazed rim
                    Transform.translate(
                      offset: Offset(0, size * 0.018),
                      child: Container(
                        width: size,
                        height: size,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFD9D6DE)),
                      ),
                    ),
                    Container(
                      width: size,
                      height: size,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(center: Alignment(-0.35, -0.4), radius: 0.95, colors: [Color(0xFFFFFFFF), Color(0xFFF3F1F5), Color(0xFFE2DFE6)], stops: [0, 0.7, 1]),
                      ),
                    ),
                    // A fine line where the rim meets the well, like fine china
                    Container(
                      width: food + rimWidth * 0.5,
                      height: food + rimWidth * 0.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFCFC8C0), width: max(1, size * 0.004)),
                      ),
                    ),
                    // The well of the plate
                    Container(
                      width: food + rimWidth * 0.3,
                      height: food + rimWidth * 0.3,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFF4F1EE),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: rimWidth * 0.5, spreadRadius: -rimWidth * 0.2)],
                      ),
                    ),
                    // The portion's contact shadow on the plate
                    Container(
                      width: portion,
                      height: portion,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: portion * 0.06, offset: Offset(0, portion * 0.025))],
                      ),
                    ),
                  ],
                  // The food: color-graded to look fresh and warm, with a soft edge so it sits on the plate
                  ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => const RadialGradient(colors: [Colors.white, Colors.white, Colors.transparent], stops: [0, 0.86, 1]).createShader(r),
                    child: ClipOval(
                      child: SizedBox(
                        width: portion,
                        height: portion,
                        child: Transform.rotate(
                          angle: spin,
                          child: Transform.scale(
                            scale: 1.18,
                            child: ColorFiltered(
                              colorFilter: _foodGrade,
                              child: RecipeImage(image, width: portion, height: portion),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // A touch of depth at the edge of the portion
                  IgnorePointer(
                    child: Container(
                      width: portion,
                      height: portion,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [Colors.transparent, Colors.black.withValues(alpha: 0.12)], stops: const [0.7, 1]),
                      ),
                    ),
                  ),
                  // Light from the top-left
                  IgnorePointer(
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: Alignment(-0.45 + tilt.dx * 0.3, -0.5 + tilt.dy * 0.3),
                          radius: 0.7,
                          colors: [Colors.white.withValues(alpha: 0.32), Colors.white.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Food styling for dish photos: a bit more color, a little contrast, slightly warm.
final ColorFilter _foodGrade = () {
  const sat = 1.18, con = 1.06, warm = 6.0;
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  const t = (1 - con) * 128;
  double s(double w, bool own) => ((1 - sat) * w + (own ? sat : 0)) * con;
  return ColorFilter.matrix([
    s(lr, true),
    s(lg, false),
    s(lb, false),
    0,
    t + warm,
    s(lr, false),
    s(lg, true),
    s(lb, false),
    0,
    t + warm * 0.3,
    s(lr, false),
    s(lg, false),
    s(lb, true),
    0,
    t - warm,
    0,
    0,
    0,
    1,
    0,
  ]);
}();

/// The recipe's showcase plate: floats, turns slowly, and tilts in 3D when dragged (springs back).
class PlateShowcase extends StatefulWidget {
  const PlateShowcase({super.key, required this.image, required this.size});

  final String image;
  final double size;

  @override
  State<PlateShowcase> createState() => _PlateShowcaseState();
}

class _PlateShowcaseState extends State<PlateShowcase> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 40))..repeat();
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat(reverse: true);
  late final AnimationController _back = AnimationController.unbounded(vsync: this);
  Offset _tilt = Offset.zero;
  Offset _releasedAt = Offset.zero;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _back.addListener(() => setState(() => _tilt = _releasedAt * _back.value));
  }

  @override
  void dispose() {
    _spin.dispose();
    _float.dispose();
    _back.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) {
    _back.stop();
    setState(() {
      _dragging = true;
      _tilt = Offset((_tilt.dx + d.delta.dx / 120).clamp(-1.0, 1.0), (_tilt.dy + d.delta.dy / 120).clamp(-1.0, 1.0));
    });
  }

  void _release(DragEndDetails _) {
    _dragging = false;
    _releasedAt = _tilt;
    // A soft spring back to level
    _back
      ..value = 1
      ..animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 120, damping: 9), 1, 0, 0));
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Dish preview. Drag to tilt.',
      child: GestureDetector(
        onPanUpdate: _drag,
        onPanEnd: _release,
        child: AnimatedBuilder(
          animation: Listenable.merge([_spin, _float]),
          builder: (context, _) {
            final bob = Curves.easeInOut.transform(_float.value);
            final idle = _dragging || _back.isAnimating ? Offset.zero : Offset(sin(_spin.value * 2 * pi * 4) * 0.08, cos(_spin.value * 2 * pi * 3) * 0.06);
            return Transform.translate(
              offset: Offset(0, -6 * bob),
              child: Plate(image: widget.image, size: widget.size, tilt: _tilt + idle, spin: _spin.value * 2 * pi, lift: 0.4 + 0.3 * bob),
            );
          },
        ),
      ),
    );
  }
}

/// A plate that turns slowly on its own (holds still when the phone asks for reduced motion).
/// Unlike [PlateShowcase] it takes no drags, so it can sit inside a scrolling page.
class SpinningPlate extends StatelessWidget {
  const SpinningPlate({super.key, required this.image, required this.size});

  final String image;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return Plate(image: image, size: size, lift: 0.5);
    return Looping(
      duration: const Duration(seconds: 48),
      curve: Curves.linear,
      builder: (context, t, _) => Plate(image: image, size: size, spin: t * 2 * pi, lift: 0.5),
    );
  }
}

/// Banana-leaf green woven like a banig: Home's header and the splash screen.
class LeafBanig extends StatelessWidget {
  const LeafBanig({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Brand.leaf, Brand.leafDeep])),
        child: Stack(children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: BanigPainter(over: Colors.white.withValues(alpha: 0.06), under: Colors.black.withValues(alpha: 0.07), grain: Colors.white.withValues(alpha: 0.05))),
            ),
          ),
          child,
        ]),
      );
}

/// A banig, the Filipino woven sleeping mat: diagonal strips passing over and under each other.
class BanigPainter extends CustomPainter {
  const BanigPainter({required this.over, required this.under, required this.grain, this.strip = 22});

  /// The strips on top, the strips beneath, and the fine fibre lines across each strip.
  final Color over;
  final Color under;
  final Color grain;
  final double strip;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(pi / 4);
    final n = (size.longestSide * 0.75 / strip).ceil() + 1;
    final top = Paint()..color = over;
    final below = Paint()..color = under;
    final fibre = Paint()
      ..color = grain
      ..strokeWidth = 1;
    final gap = strip * 0.06;
    for (var i = -n; i < n; i++) {
      for (var j = -n; j < n; j++) {
        final cell = Rect.fromLTWH(i * strip, j * strip, strip, strip).deflate(gap);
        final across = (i + j).isEven;
        canvas.drawRect(cell, across ? top : below);
        // Two fibre lines, running the way the strip runs
        for (final f in const [0.35, 0.65]) {
          if (across) {
            canvas.drawLine(Offset(cell.left, cell.top + cell.height * f), Offset(cell.right, cell.top + cell.height * f), fibre);
          } else {
            canvas.drawLine(Offset(cell.left + cell.width * f, cell.top), Offset(cell.left + cell.width * f, cell.bottom), fibre);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(BanigPainter old) => old.over != over || old.under != under || old.grain != grain || old.strip != strip;
}

/// ★★★★☆ 4.6
class Stars extends StatelessWidget {
  const Stars(this.rating, {super.key, this.size = 13, this.showValue = true, this.color});

  final double rating;
  final double size;
  final bool showValue;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++) Icon(i <= rating.round() ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: p.accent),
        if (showValue) ...[
          const SizedBox(width: 4),
          Text(
            rating.toStringAsFixed(1),
            style: ts(size - 1, weight: FontWeight.w500, color: color ?? p.textSubtle),
          ),
        ],
      ],
    );
  }
}

/// A small icon + label pair: ⏱ 35 mins, 🔥 425 kcal.
class Meta extends StatelessWidget {
  const Meta(this.icon, this.label, {super.key, this.vertical = false, this.color});

  final IconData icon;
  final String label;
  final bool vertical;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.palette.textSubtle;
    final text = Text(
      label,
      maxLines: 1,
      style: ts(11.5, color: c, weight: FontWeight.w500),
    );
    // Stacked labels sit in narrow cards: shrink a long one ("1 hr 30 mins") rather than wrap it
    final children = [Icon(icon, size: vertical ? 18 : 13, color: c), SizedBox(width: vertical ? 0 : 4, height: vertical ? 4 : 0), vertical ? FittedBox(fit: BoxFit.scaleDown, child: text) : text];
    return vertical ? Column(mainAxisSize: MainAxisSize.min, children: children) : Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// Clock and flame icons used by [Meta].
const metaTime = LucideIcons.clock3;
const metaKcal = LucideIcons.flame;
