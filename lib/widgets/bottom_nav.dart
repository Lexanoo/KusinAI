import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'glass.dart';
import 'ui.dart';

const _navItems = [
  (id: 'home', icon: LucideIcons.house, label: 'Home'),
  (id: 'search', icon: LucideIcons.search, label: 'Search'),
  // The app's main feature, in the middle as a round orange button
  (id: 'ai', icon: LucideIcons.chefHat, label: 'Cook'),
  (id: 'saved', icon: LucideIcons.heart, label: 'Saved'),
  (id: 'profile', icon: LucideIcons.user, label: 'Profile'),
];

/// Height the floating bar covers (above the system inset), so screens can leave room for it.
const bottomNavHeight = 72.0;

/// An iOS Liquid Glass tab bar: a floating capsule whose highlight slides to the active tab.
/// Like iOS, the highlight can be dragged: it lifts into a glass lens that follows the finger,
/// lights up the tab under it, and snaps to that tab on release.
class BottomNav extends StatefulWidget {
  const BottomNav({super.key, required this.active, required this.onNavigate});

  final String active;
  final ValueChanged<String> onNavigate;

  @override
  State<BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<BottomNav> {
  /// The lens's centre while a finger drags it (null when not dragging).
  double? _dragX;

  /// The tab under the lens while dragging, for the haptic tick when it crosses into another.
  int? _hover;

  int _tabAt(double x, double w) => (x / w).floor().clamp(0, _navItems.length - 1);

  void _drag(double x, double w) {
    final hover = _tabAt(x, w);
    if (_hover != null && hover != _hover) HapticFeedback.selectionClick();
    setState(() {
      _dragX = x;
      _hover = hover;
    });
  }

  void _release() {
    final hover = _hover;
    setState(() {
      _dragX = null;
      _hover = null;
    });
    if (hover != null && _navItems[hover].id != widget.active) widget.onNavigate(_navItems[hover].id);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final p = context.palette;
    final index = _navItems.indexWhere((i) => i.id == widget.active).clamp(0, _navItems.length - 1);
    final dragging = _dragX != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, bottom > 0 ? bottom : 14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Glass(
            liquid: true,
            radius: 32,
            elevation: 4,
            padding: const EdgeInsets.all(5),
            child: SizedBox(
              height: 54,
              child: LayoutBuilder(builder: (context, box) {
                final w = box.maxWidth / _navItems.length;
                final lit = _hover ?? index;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) => _drag(d.localPosition.dx, w),
                  onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, w),
                  onHorizontalDragEnd: (_) => _release(),
                  onHorizontalDragCancel: _release,
                  child: Stack(clipBehavior: Clip.none, children: [
                    // The sliding highlight, a lens of glass under the active tab. It follows the
                    // finger exactly while dragged, then springs onto its tab.
                    AnimatedPositioned(
                      duration: dragging ? Duration.zero : const Duration(milliseconds: 420),
                      curve: Curves.easeOutBack,
                      left: dragging ? (_dragX! - w / 2).clamp(0.0, box.maxWidth - w) : w * index,
                      top: 0,
                      bottom: 0,
                      width: w,
                      child: AnimatedScale(
                        scale: dragging ? 1.1 : 1,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutBack,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(27),
                            // Lifted: clear glass with a bright rim and a soft shadow; resting: a tint
                            gradient: dragging
                                ? LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: p.isDark
                                        ? [Colors.white.withValues(alpha: 0.24), Colors.white.withValues(alpha: 0.10)]
                                        : [Colors.white.withValues(alpha: 0.85), Colors.white.withValues(alpha: 0.45)],
                                  )
                                : null,
                            color: dragging ? null : (p.isDark ? Colors.white.withValues(alpha: 0.12) : p.primary.withValues(alpha: 0.10)),
                            border: Border.all(color: Colors.white.withValues(alpha: dragging ? (p.isDark ? 0.35 : 0.95) : 0), width: 1),
                            boxShadow: dragging ? shadow(2, p.shadow) : null,
                          ),
                        ),
                      ),
                    ),
                    Row(children: [
                      for (final (i, item) in _navItems.indexed)
                        Expanded(
                          child: Tap(
                            scale: 0.86,
                            label: item.label,
                            onTap: () => widget.onNavigate(item.id),
                            // The button already carries the label; don't read it twice
                            child: ExcludeSemantics(child: item.id == 'ai' ? _CookButton(on: i == lit) : _NavItem(icon: item.icon, label: item.label, on: i == lit)),
                          ),
                        ),
                    ]),
                  ]),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.on});

  final IconData icon;
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Strong enough to read over a bright photo behind the clear glass
    final color = on ? p.primary : p.textMuted;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedScale(
          scale: on ? 1.12 : 1,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutBack,
          child: Icon(icon, size: 22, color: color),
        ),
        const SizedBox(height: 3),
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 200),
          style: DefaultTextStyle.of(context).style.merge(ts(10.5, weight: on ? FontWeight.w600 : FontWeight.w500, color: color)),
          child: Text(label),
        ),
      ],
    );
  }
}

/// Cook, in the middle of the bar: a round orange button, bigger than the other tabs.
class _CookButton extends StatelessWidget {
  const _CookButton({required this.on});

  /// The lens is over it while dragging.
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedScale(
        scale: on ? 1.08 : 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutBack,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: brandGradient,
            border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1),
            boxShadow: [BoxShadow(color: Brand.accent.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 4))],
          ),
          alignment: Alignment.center,
          child: const Icon(LucideIcons.chefHat, size: 24, color: Colors.white),
        ),
      ),
    );
  }
}
