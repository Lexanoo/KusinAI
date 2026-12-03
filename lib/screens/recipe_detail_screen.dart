import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import '../data/recipe_meta.dart';
import '../data/recipe_store.dart';
import '../logic/cloud.dart';
import '../theme.dart';
import '../widgets/glass.dart';
import '../widgets/ingredient_sheet.dart';
import '../widgets/skeleton.dart';
import '../widgets/ui.dart';
import 'admin_screen.dart';

class RecipeDetailScreen extends StatefulWidget {
  const RecipeDetailScreen({
    super.key,
    required this.recipe,
    required this.onBack,
    required this.onStartCooking,
    required this.isSaved,
    required this.onToggleSave,
  });

  final Recipe recipe;
  final VoidCallback onBack;
  final ValueChanged<Recipe> onStartCooking;
  final bool isSaved;
  final ValueChanged<String> onToggleSave;

  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  Recipe get recipe => widget.recipe;

  Palette get _p => context.palette;

  /// How many they're cooking for; ingredient amounts scale to it.
  late int _servings = recipe.servings;
  double get _factor => _servings / recipe.servings;

  /// Ingredients they've ticked off as ready (by position in the list).
  final Set<int> _have = {};

  void _toggleHave(int i) => setState(() => _have.contains(i) ? _have.remove(i) : _have.add(i));

  /// What's still missing (or everything, once all is ticked), ready to send to whoever goes to the palengke.
  void _shareList() {
    final need = [for (final (i, ing) in recipe.ingredients.indexed) if (!_have.contains(i)) ing];
    final list = (need.isEmpty ? recipe.ingredients : need).map((ing) => '• ${ing.name} (${scaleAmount(ing.amount, _factor)})').join('\n');
    SharePlus.instance.share(ShareParams(text: 'Shopping list for ${recipe.name}, $_servings servings:\n$list\n\nFrom KusinAI 🍳'));
  }

  Widget _stepButton(IconData icon, String label, VoidCallback? onTap) => Tap(
        scale: 0.85,
        label: label,
        onTap: onTap,
        child: Box(
          width: 34,
          height: 34,
          radius: 17,
          color: onTap == null ? _p.surfaceAlt : _p.successSoft,
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: onTap == null ? _p.textFaint : _p.success),
        ),
      );

  late ReviewStatus _review = recipe.review;

  /// Keeps the AI recipe and puts it in the admins' review queue.
  void _sendForReview() {
    final pending = recipe.copyWith(review: ReviewStatus.pending);
    RecipeStore.keep(pending);
    Cloud.saveMyRecipe(pending);
    setState(() => _review = ReviewStatus.pending);
  }

  void _share() {
    final alt = recipe.tagalog != null && recipe.tagalog != recipe.name ? ' (${recipe.tagalog})' : '';
    SharePlus.instance.share(ShareParams(text: '${recipe.name}$alt — ${recipe.description}\n\nCooked with KusinAI 🍳'));
  }

  Widget _roundButton(IconData icon, VoidCallback onTap, String label, {bool filled = false}) => Tap(
        scale: 0.9,
        label: label,
        onTap: onTap,
        child: filled
            ? Box(width: 44, height: 44, radius: 22, gradient: brandGradient, shadows: shadow(2, Brand.accent), alignment: Alignment.center, child: Icon(icon, size: 20, color: Colors.white))
            : Glass(width: 44, height: 44, radius: 22, elevation: 1, child: Icon(icon, size: 20, color: _p.text)),
      );

  /// Back, edit, share and save: on the hero, and floating when scrolling up.
  Widget _topButtons() => Row(children: [
                    _roundButton(LucideIcons.chevronLeft, widget.onBack, 'Back'),
                    const Spacer(),
                    if (Cloud.isAdmin.value) ...[
                      _roundButton(LucideIcons.pencil, () => openRecipeEditor(context, recipe), 'Edit recipe (admin)'),
                      const SizedBox(width: 10),
                    ],
                    _roundButton(LucideIcons.share2, _share, 'Share'),
                    const SizedBox(width: 10),
                    _roundButton(LucideIcons.heart, () => widget.onToggleSave(recipe.id), widget.isSaved ? 'Unsave' : 'Save', filled: widget.isSaved),
                  ]);

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final kcal = recipeKcal(recipe);
    final plate = (width * 0.62).clamp(200.0, 300.0);
    final heroHeight = plate + pad.top + 120;

    return ScrollBackBar(buttons: _topButtons(), child: GlassBackdrop(
      child: Stack(children: [
        SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 120 + pad.bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Hero: the dish on a 3D plate, floating over a soft blur of itself
            SizedBox(
              height: heroHeight,
              child: Stack(fit: StackFit.expand, children: [
                ClipRect(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: Transform.scale(scale: 1.3, child: RecipeImage(recipe.image)),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black.withValues(alpha: 0.25), _p.bg.withValues(alpha: 0.15), _p.bg],
                      stops: const [0, 0.6, 1],
                    ),
                  ),
                ),
                Positioned(
                  top: pad.top + 64,
                  left: 0,
                  right: 0,
                  child: Center(child: PlateShowcase(image: recipe.image, size: plate)),
                ),
                Positioned(
                  bottom: 46,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(LucideIcons.move3d, size: 13, color: _p.textSubtle),
                      const SizedBox(width: 4),
                      Text('Drag the plate to look around', style: ts(11, color: _p.textSubtle)),
                    ]),
                  ),
                ),
                Positioned(
                  top: pad.top + 10,
                  left: 20,
                  right: 20,
                  child: _topButtons(),
                ),
              ]),
            ),

            // Overlapping glass card with the essentials
            Transform.translate(
              offset: const Offset(0, -30),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Glass(
                  radius: 28,
                  elevation: 3,
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                  child: Column(children: [
                    Text(recipe.name, textAlign: TextAlign.center, style: ts(26, weight: FontWeight.w700, height: 1.15, spacing: -0.8)),
                    if (recipe.tagalog != null && recipe.tagalog != recipe.name) Text(recipe.tagalog!, style: ts(12.5, color: _p.textSubtle)),
                    const SizedBox(height: 6),
                    if (!recipe.isAi) Stars(recipeRating(recipe), size: 15),
                    const SizedBox(height: 14),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      Meta(metaTime, formatCookTime(recipe.totalMinutes), vertical: true),
                      if (kcal != null) Meta(metaKcal, '$kcal kcal', vertical: true),
                      Meta(LucideIcons.users, '${recipe.servings} servings', vertical: true),
                      Meta(LucideIcons.gauge, recipe.difficulty, vertical: true),
                    ]),
                    const SizedBox(height: 14),
                    Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                      for (final tag in recipe.tags.take(3))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: _p.surfaceAlt, borderRadius: BorderRadius.circular(8)),
                          child: Text(tag, style: ts(11.5, weight: FontWeight.w500, color: _p.textMuted)),
                        ),
                    ]),
                    const SizedBox(height: 12),
                    Text(recipe.description, textAlign: TextAlign.center, style: ts(13, color: _p.textMuted, height: 1.6)),
                  ]),
                ),
              ),
            ),

            // Written by Gemini: say so, and let the cook send it to the admins
            if (recipe.isAi)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
                child: AiNotice(
                  text: "KusinAI wrote this recipe with AI. The KusinAI team hasn't checked it yet, so use your judgement on amounts, and cook meat and seafood until fully done.",
                  action: _review == ReviewStatus.pending
                      ? Row(children: [
                          Icon(LucideIcons.circleCheck, size: 16, color: _p.success),
                          const SizedBox(width: 6),
                          Text('Sent to the KusinAI team for review', style: ts(13, weight: FontWeight.w600, color: _p.success)),
                        ])
                      : Tap(
                          scale: 0.97,
                          label: 'Send for review',
                          onTap: _sendForReview,
                          child: Box(
                            radius: 12,
                            color: _p.surface,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(LucideIcons.send, size: 15, color: _p.primaryText),
                              const SizedBox(width: 8),
                              Text('Send to the KusinAI team for review', style: ts(13, weight: FontWeight.w600, color: _p.primaryText)),
                            ]),
                          ),
                        ),
                ),
              ),

            // Ingredients: a checklist that scales to the servings
            _section('Ingredients', _have.isEmpty ? '${recipe.ingredients.length} items' : '${_have.length} of ${recipe.ingredients.length} ready'),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Glass(
                radius: 22,
                blur: 0,
                elevation: 1,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Servings', style: ts(14, weight: FontWeight.w600)),
                        Text(_servings == recipe.servings ? 'Tap an ingredient once you have it' : 'Amounts changed from ${recipe.servings} servings', style: ts(11.5, color: _p.textSubtle)),
                      ]),
                    ),
                    _stepButton(LucideIcons.minus, 'Fewer servings', _servings > 1 ? () => setState(() => _servings--) : null),
                    Semantics(
                      liveRegion: true,
                      label: '$_servings servings',
                      child: SizedBox(
                        width: 40,
                        child: Text('$_servings', textAlign: TextAlign.center, style: ts(18, weight: FontWeight.w700).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                    ),
                    _stepButton(LucideIcons.plus, 'More servings', _servings < recipe.servings * 4 ? () => setState(() => _servings++) : null),
                  ]),
                  const SizedBox(height: 10),
                  Divider(color: _p.divider, height: 1),
                  for (final (i, ing) in recipe.ingredients.indexed)
                    _IngredientRow(ingredient: ing, amount: scaleAmount(ing.amount, _factor), have: _have.contains(i), onToggle: () => _toggleHave(i)),
                  const SizedBox(height: 4),
                  Tap(
                    scale: 0.97,
                    label: 'Share shopping list',
                    onTap: _shareList,
                    child: Box(
                      radius: 14,
                      color: _p.successSoft,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(LucideIcons.shoppingBasket, size: 17, color: _p.success),
                        const SizedBox(width: 8),
                        Text(
                          _have.length == recipe.ingredients.length ? 'Share ingredient list' : 'Share shopping list (${recipe.ingredients.length - _have.length})',
                          style: ts(13.5, weight: FontWeight.w600, color: _p.success),
                        ),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 22),

            // Tips
            _section('Tips from KusinAI', null),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Glass(
                radius: 22,
                blur: 0,
                elevation: 1,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Column(children: [
                  for (final tip in recipe.tips)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(LucideIcons.sparkles, size: 16, color: _p.primary)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(tip, style: ts(13.5, color: _p.textMuted, height: 1.6))),
                      ]),
                    ),
                ]),
              ),
            ),

            // Nutrition (estimated, per dish)
            if (nutritionOf(recipe) case final nutrition?) ...[
              const SizedBox(height: 22),
              _section('Nutrition per serving', 'estimated'),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(children: [
                  for (final (i, n) in [
                    (label: 'Calories', value: '${nutrition.kcal}'),
                    (label: 'Protein', value: '${nutrition.protein}g'),
                    (label: 'Carbs', value: '${nutrition.carbs}g'),
                    (label: 'Fat', value: '${nutrition.fat}g'),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: Glass(
                        radius: 18,
                        blur: 0,
                        elevation: 1,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(children: [
                          Text(n.value, style: ts(15, weight: FontWeight.w600, color: i == 0 ? _p.primaryText : _p.text)),
                          Text(n.label, style: ts(10.5, color: _p.textSubtle)),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text('Without rice.', style: ts(11, color: _p.textSubtle)),
              ),
            ],
          ]),
        ),

        // Start cooking
        Positioned(
          left: 20,
          right: 20,
          bottom: pad.bottom + 16,
          child: Tap(
            scale: 0.97,
            label: 'Start cooking',
            onTap: () => widget.onStartCooking(recipe),
            child: Box(
              radius: 20,
              gradient: brandGradient,
              shadows: shadow(4, Brand.accent),
              padding: const EdgeInsets.symmetric(vertical: 17),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(LucideIcons.chefHat, size: 20, color: Colors.white),
                const SizedBox(width: 10),
                Text('Start cooking', style: ts(16, weight: FontWeight.w600, color: Colors.white)),
              ]),
            ),
          ),
        ),
      ]),
    ));
  }

  Widget _section(String title, String? trailing) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          Expanded(child: Text(title, style: ts(22, weight: FontWeight.w700, spacing: -0.6))),
          if (trailing != null) Text(trailing, style: ts(12.5, color: _p.textSubtle)),
        ]),
      );
}

/// One ingredient in the checklist: photo (tap for a close-up; ⇄ marks an alternative), name, the
/// amount for the chosen servings, and a tick once they have it.
class _IngredientRow extends StatelessWidget {
  const _IngredientRow({required this.ingredient, required this.amount, required this.have, required this.onToggle});

  final Ingredient ingredient;
  final String amount;
  final bool have;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ing = ingredient;
    return Semantics(
      checked: have,
      child: Tap(
        scale: 0.98,
        label: '${ing.name}, $amount',
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            // A big photo, so the ingredient is easy to recognise at the store
            Stack(clipBehavior: Clip.none, children: [
              Tap(
                scale: 0.9,
                label: 'See ${ing.name} up close',
                onTap: () => showIngredientSheet(context, ing),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: have ? 0.45 : 1,
                  child: ClipRRect(borderRadius: BorderRadius.circular(16), child: RecipeImage(ing.image, width: 72, height: 72)),
                ),
              ),
              if (ing.alternative != null)
                Positioned(
                  top: -6,
                  right: -6,
                  child: Tap(
                    scale: 0.85,
                    label: 'See alternative: ${ing.alternative}',
                    onTap: () => showIngredientSheet(context, ing, showAlternative: true),
                    child: Box(width: 24, height: 24, radius: 12, gradient: brandGradient, border: Border.all(color: p.surface, width: 2), alignment: Alignment.center, child: const Icon(LucideIcons.repeat, size: 11, color: Colors.white)),
                  ),
                ),
            ]),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                ing.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ts(14, weight: FontWeight.w500, color: have ? p.textSubtle : p.text, decoration: have ? TextDecoration.lineThrough : null),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 100),
              child: Text(amount, textAlign: TextAlign.right, style: ts(13, weight: FontWeight.w600, color: have ? p.textFaint : p.accentText)),
            ),
            const SizedBox(width: 12),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: have ? p.success : Colors.transparent,
                border: have ? null : Border.all(color: p.textFaint, width: 1.6),
              ),
              alignment: Alignment.center,
              child: have ? const Icon(LucideIcons.check, size: 14, color: Colors.white) : null,
            ),
          ]),
        ),
      ),
    );
  }
}
