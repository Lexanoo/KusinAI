// Skeleton loading: a shimmering placeholder in the shape of what's coming, and recipe photos
// that show one until they're decoded, then fade in.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'ui.dart';

/// A rounded placeholder with a light sweep moving across it.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = 12, this.dark});

  final double? width;
  final double? height;
  final double radius;

  /// On the dark AI stage (defaults to the app theme).
  final bool? dark;

  @override
  Widget build(BuildContext context) {
    final isDark = dark ?? context.palette.isDark;
    final base = isDark ? Colors.white.withValues(alpha: 0.07) : const Color(0xFFE9E4E1);
    final shine = isDark ? Colors.white.withValues(alpha: 0.16) : const Color(0xFFF7F4F2);
    return Looping(
      duration: const Duration(milliseconds: 1300),
      builder: (context, t, _) {
        // The bright band travels from left (-1) to right (+1), off both edges
        final x = -1.6 + 3.2 * t;
        return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment(x - 0.8, -0.3),
              end: Alignment(x + 0.8, 0.3),
              colors: [base, shine, base],
              stops: const [0.1, 0.5, 0.9],
            ),
          ),
        );
      },
    );
  }
}

/// A dish or ingredient photo (an app asset, or a URL for cloud recipes): a skeleton while it loads,
/// then a quick fade-in. Recipes without a photo yet (most AI ones) get a warm placeholder.
class RecipeImage extends StatelessWidget {
  const RecipeImage(this.image, {super.key, this.width, this.height, this.fit = BoxFit.cover, this.dark});

  final String image;
  final double? width;
  final double? height;
  final BoxFit fit;
  final bool? dark;

  @override
  Widget build(BuildContext context) {
    if (image.isEmpty) return NoPhoto(width: width, height: height);
    Widget frame(BuildContext context, Widget child, int? frame, bool sync) {
      if (sync) return child;
      final ready = frame != null;
      return Stack(fit: StackFit.passthrough, children: [
        if (!ready) Positioned.fill(child: SkeletonBox(radius: 0, dark: dark)),
        AnimatedOpacity(opacity: ready ? 1 : 0, duration: const Duration(milliseconds: 280), curve: Curves.easeOut, child: child),
      ]);
    }

    final remote = image.startsWith('http://') || image.startsWith('https://');
    return remote
        ? Image.network(image, width: width, height: height, fit: fit, frameBuilder: frame, errorBuilder: (_, _, _) => NoPhoto(width: width, height: height))
        : Image.asset(image, width: width, height: height, fit: fit, frameBuilder: frame, errorBuilder: (_, _, _) => SizedBox(width: width, height: height, child: SkeletonBox(radius: 0, dark: dark)));
  }
}

/// Stands in for a missing photo: a warm gradient with a chef's hat.
class NoPhoto extends StatelessWidget {
  const NoPhoto({super.key, this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFB347), Color(0xFFE5352B)])),
        child: LayoutBuilder(
          builder: (context, box) => Center(
            child: Icon(LucideIcons.chefHat, color: Colors.white.withValues(alpha: 0.85), size: (box.biggest.shortestSide.isFinite ? box.biggest.shortestSide : 80) * 0.4),
          ),
        ),
      );
}

/// A recipe row's shape while the list fills in.
class RecipeRowSkeleton extends StatelessWidget {
  const RecipeRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      const SkeletonBox(width: 78, height: 78, radius: 14),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SkeletonBox(width: 140, height: 14, radius: 6),
          const SizedBox(height: 8),
          const SkeletonBox(width: 90, height: 10, radius: 5),
          const SizedBox(height: 10),
          Row(children: const [SkeletonBox(width: 60, height: 10, radius: 5), SizedBox(width: 10), SkeletonBox(width: 50, height: 10, radius: 5)]),
        ]),
      ),
    ]);
  }
}
