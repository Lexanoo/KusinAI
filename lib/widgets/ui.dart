// Small building blocks that stand in for the design's CSS effects and motion.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'glass.dart';

/// A button that shrinks slightly while pressed (the design's "whileTap" scale).
class Tap extends StatefulWidget {
  const Tap({super.key, required this.child, this.onTap, this.scale = 0.95, this.label});

  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  /// Accessibility label.
  final String? label;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Fades and slides its child in when first shown.
class FadeIn extends StatefulWidget {
  const FadeIn({super.key, required this.child, this.delay = Duration.zero, this.duration = const Duration(milliseconds: 350), this.offset = Offset.zero, this.scale = 1});

  final Widget child;
  final Duration delay;
  final Duration duration;

  /// Starting offset in logical pixels.
  final Offset offset;
  final double scale;

  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _p = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _p,
      child: widget.child,
      builder: (context, child) {
        final v = _p.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: widget.offset * (1 - v),
            child: Transform.scale(scale: widget.scale + (1 - widget.scale) * v, child: child),
          ),
        );
      },
    );
  }
}

/// Runs a looping animation and rebuilds with its 0 → 1 (→ 0 when [reverse]) value.
class Looping extends StatefulWidget {
  const Looping({super.key, required this.duration, required this.builder, this.reverse = false, this.delay = Duration.zero, this.curve = Curves.easeInOut, this.child});

  final Duration duration;
  final bool reverse;
  final Duration delay;
  final Curve curve;
  final Widget? child;
  final Widget Function(BuildContext context, double t, Widget? child) builder;

  @override
  State<Looping> createState() => _LoopingState();
}

class _LoopingState extends State<Looping> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.reverse ? widget.duration ~/ 2 : widget.duration);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.repeat(reverse: widget.reverse);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => widget.builder(context, widget.curve.transform(_c.value), child),
    );
  }
}

/// A rounded box with a gradient or colour background.
class Box extends StatelessWidget {
  const Box({super.key, this.child, this.gradient, this.color, this.radius = 0, this.padding, this.width, this.height, this.shadows, this.border, this.alignment, this.clip = false});

  final Widget? child;
  final Gradient? gradient;
  final Color? color;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final List<BoxShadow>? shadows;
  final BoxBorder? border;
  final AlignmentGeometry? alignment;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: padding,
      alignment: alignment,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(color: color, gradient: gradient, borderRadius: BorderRadius.circular(radius), boxShadow: shadows, border: border),
      child: child,
    );
  }
}

/// A small rounded label.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.color, this.textColor = Colors.white, this.size = 10, this.weight = FontWeight.w700, this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 2)});

  final String text;
  final Color color;
  final Color textColor;
  final double size;
  final FontWeight weight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: textColor, fontSize: size, fontWeight: weight)),
    );
  }
}

/// Lets an open overlay (like the voice assistant) handle the Android back button before the app does.
abstract final class BackInterceptors {
  static final List<bool Function()> _handlers = [];

  static void add(bool Function() handler) => _handlers.add(handler);
  static void remove(bool Function() handler) => _handlers.remove(handler);

  /// True when something handled the back press.
  static bool handle() {
    for (final h in _handlers.reversed) {
      if (h()) return true;
    }
    return false;
  }
}

/// A plain page header: safe-area padding and the screen's title row, on the page background.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.child, this.bottom = 12});

  final Widget child;
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, bottom),
        child: child,
      );
}

/// Wraps a scrolling page so its top buttons (back, and any others like
/// share or save) float back in as soon as the user scrolls up a little,
/// once the page's own buttons are out of view. Scrolling down (or back to
/// the top) tucks them away again. No background, just the buttons.
class ScrollBackBar extends StatefulWidget {
  const ScrollBackBar({super.key, required this.child, this.onBack, this.buttons, this.showAfter = 80})
      : assert(onBack != null || buttons != null);

  /// Shows a lone back button when [buttons] isn't given.
  final VoidCallback? onBack;

  /// The page's own row of top buttons, to float when scrolling up.
  final Widget? buttons;
  final Widget child;

  /// How far the page has to be scrolled before the buttons may appear.
  final double showAfter;

  @override
  State<ScrollBackBar> createState() => _ScrollBackBarState();
}

class _ScrollBackBarState extends State<ScrollBackBar> {
  bool _visible = false;

  bool _onScroll(ScrollUpdateNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final delta = n.scrollDelta ?? 0;
    var show = _visible;
    if (n.metrics.pixels < widget.showAfter) {
      show = false;
    } else if (delta < -2) {
      show = true;
    } else if (delta > 2) {
      show = false;
    }
    if (show != _visible) setState(() => _visible = show);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(children: [
      NotificationListener<ScrollUpdateNotification>(onNotification: _onScroll, child: widget.child),
      Positioned(
        top: top + 10,
        left: 20,
        right: 20,
        child: IgnorePointer(
          ignoring: !_visible,
          child: AnimatedSlide(
            offset: _visible ? Offset.zero : const Offset(0, -0.6),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: widget.buttons ??
                  Align(
                    alignment: Alignment.centerLeft,
                    child: HeaderButton(icon: LucideIcons.chevronLeft, onTap: widget.onBack, label: 'Back'),
                  ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// A round glass icon button for page headers (back, settings, notifications).
class HeaderButton extends StatelessWidget {
  const HeaderButton({super.key, required this.icon, required this.onTap, required this.label});

  final IconData icon;
  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tap(
      scale: 0.88,
      label: label,
      onTap: onTap,
      child: Glass(width: 42, height: 42, radius: 21, elevation: 1, child: Icon(icon, size: 19, color: p.text)),
    );
  }
}

/// An iOS large title: big and bold, with an optional small line above it.
class LargeTitle extends StatelessWidget {
  const LargeTitle(this.title, {super.key, this.caption});

  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (caption != null) Text(caption!.toUpperCase(), style: ts(12, weight: FontWeight.w600, color: p.textSubtle, spacing: 0.4)),
      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(32, weight: FontWeight.w700, height: 1.15, spacing: -1.1)),
    ]);
  }
}

/// An iOS segmented control: a grey track with a raised thumb that slides to the choice
/// (EN | FIL, Auto | Light | Dark).
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.values, required this.selected, required this.label, required this.onChanged, this.segmentWidth = 52});

  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final ValueChanged<T> onChanged;

  /// Width of each choice (wider for longer labels).
  final double segmentWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final segment = segmentWidth;
    final index = values.indexOf(selected).clamp(0, values.length - 1);
    return Container(
      width: segment * values.length + 4,
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: p.isDark ? const Color(0xFF3A3A3C) : const Color(0xFFE3E3E8), borderRadius: BorderRadius.circular(9)),
      child: Stack(children: [
        AnimatedPositioned(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          left: segment * index,
          top: 0,
          bottom: 0,
          width: segment,
          child: Box(
            radius: 7,
            color: p.isDark ? const Color(0xFF636366) : Colors.white,
            shadows: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 3))],
          ),
        ),
        Row(children: [
          for (final v in values)
            Semantics(
              button: true,
              selected: v == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(v),
                child: SizedBox(
                  width: segment,
                  child: Center(child: Text(label(v), style: ts(12.5, weight: v == selected ? FontWeight.w600 : FontWeight.w500, color: p.text))),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// An iOS switch: the green track (or [color]) and a white knob that slides across.
class IOSSwitch extends StatelessWidget {
  const IOSSwitch({super.key, required this.on, required this.onTap, this.color});

  final bool on;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      toggled: on,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 51,
          height: 31,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: on ? (color ?? p.success) : (p.isDark ? const Color(0xFF39393D) : const Color(0xFFE9E9EA)), borderRadius: BorderRadius.circular(16)),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            child: Box(width: 27, height: 27, radius: 13.5, color: Colors.white, shadows: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 6, offset: const Offset(0, 3))]),
          ),
        ),
      ),
    );
  }
}
