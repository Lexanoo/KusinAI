// A close-up of an ingredient: its photo (pinch to zoom), the amount, and its alternative.
// Tapping the alternative flips the sheet to show that instead.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../theme.dart';
import 'skeleton.dart';
import 'ui.dart';

/// The photo for an alternative: its own (alternativeImages), else one of the app's ingredients that is
/// that same thing ("Pork belly", "Salt and soy sauce" → salt). No guessing: a wrong photo is worse than none.
String? alternativeImage(String alternative) {
  final own = alternativeImages[alternative.trim()];
  if (own != null) return own;
  final alt = alternative.toLowerCase().trim();
  for (final r in recipes) {
    for (final ing in r.ingredients) {
      final name = ing.name.toLowerCase();
      if (alt == name || alt.startsWith('$name ')) return ing.image;
    }
  }
  return null;
}

/// Opens the close-up; [showAlternative] starts on the alternative.
Future<void> showIngredientSheet(BuildContext context, Ingredient ingredient, {bool showAlternative = false}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _IngredientSheet(ingredient: ingredient, startOnAlternative: showAlternative),
    );

class _IngredientSheet extends StatefulWidget {
  const _IngredientSheet({required this.ingredient, required this.startOnAlternative});

  final Ingredient ingredient;
  final bool startOnAlternative;

  @override
  State<_IngredientSheet> createState() => _IngredientSheetState();
}

class _IngredientSheetState extends State<_IngredientSheet> {
  late bool _alt = widget.startOnAlternative && widget.ingredient.alternative != null;

  Ingredient get ing => widget.ingredient;

  Widget _photo(String? image, {required double size, double radius = 12}) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: image != null
            ? RecipeImage(image, width: size, height: size)
            : Box(
                width: size,
                height: size,
                color: context.palette.primarySoft,
                alignment: Alignment.center,
                child: Icon(LucideIcons.repeat, size: size * 0.32, color: context.palette.primaryText),
              ),
      );

  @override
  Widget build(BuildContext context) {
    final alternative = ing.alternative;
    final altImage = alternative != null ? (ing.alternativeImage ?? alternativeImage(alternative)) : null;
    final image = _alt ? altImage : ing.image;
    final pad = MediaQuery.paddingOf(context);

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      decoration: BoxDecoration(color: context.palette.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
      padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + pad.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Center(child: Box(width: 40, height: 4, radius: 2, color: context.palette.border)),
          const SizedBox(height: 14),

          // Big photo — pinch to zoom
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: KeyedSubtree(
                  key: ValueKey(_alt),
                  child: image != null
                      ? InteractiveViewer(maxScale: 4, child: SizedBox.expand(child: RecipeImage(image)))
                      : Box(
                          color: context.palette.primarySoft,
                          alignment: Alignment.center,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Icon(LucideIcons.repeat, size: 40, color: context.palette.primaryText),
                            const SizedBox(height: 8),
                            Text(alternative ?? '', textAlign: TextAlign.center, style: ts(16, weight: FontWeight.w700, color: context.palette.primaryText)),
                          ]),
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          Row(children: [
            _alt ? Pill('🤖 AI Alternative', color: context.palette.primarySoft, textColor: context.palette.primaryText) : Pill('Ingredient', color: context.palette.primarySoft, textColor: context.palette.primaryText),
            const Spacer(),
            Tap(
              scale: 0.9,
              label: 'Close',
              onTap: () => Navigator.of(context).pop(),
              child: Box(width: 32, height: 32, radius: 12, color: context.palette.surface, shadows: shadow(1, context.palette.shadow), alignment: Alignment.center, child: Icon(LucideIcons.x, size: 16, color: context.palette.text)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(_alt ? alternative! : ing.name, style: ts(20, weight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(_alt ? 'Use instead of ${ing.name.toLowerCase()} · same amount (${ing.amount})' : ing.amount, style: ts(14, color: context.palette.textSubtle)),

          // The other one — tap to switch
          if (alternative != null) ...[
            const SizedBox(height: 16),
            Tap(
              scale: 0.98,
              label: _alt ? 'Show ${ing.name}' : 'Show alternative: $alternative',
              onTap: () => setState(() => _alt = !_alt),
              child: Box(
                radius: 16,
                color: context.palette.surface,
                shadows: shadow(1, context.palette.shadow),
                border: Border.all(color: context.palette.border),
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  _photo(_alt ? ing.image : altImage, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_alt ? 'ORIGINAL' : 'NO ${ing.name.toUpperCase()}? USE', style: ts(10, weight: FontWeight.w700, color: context.palette.primaryText, spacing: 0.4)),
                      Text(_alt ? ing.name : alternative, style: ts(14, weight: FontWeight.w700)),
                    ]),
                  ),
                  Icon(LucideIcons.chevronRight, size: 18, color: context.palette.primaryText),
                ]),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
