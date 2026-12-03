// Top Charts: every reviewed dish, best rated first (Home → Explore → See all).

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_meta.dart';
import '../widgets/glass.dart';
import '../widgets/ui.dart';
import 'home_screen.dart' show RecipeRow;

class TopChartsScreen extends StatelessWidget {
  const TopChartsScreen({super.key, required this.onBack, required this.savedIds, required this.onToggleSave, required this.onRecipeSelect});

  final VoidCallback onBack;
  final List<String> savedIds;
  final ValueChanged<String> onToggleSave;
  final ValueChanged<Recipe> onRecipeSelect;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    // AI recipes aren't reviewed yet, so they aren't ranked
    final ranked = [
      for (final r in recipes)
        if (!r.isAi) r,
    ]..sort((a, b) => recipeRating(b).compareTo(recipeRating(a)));

    return ScrollBackBar(
      onBack: onBack,
      child: GlassBackdrop(
        child: CustomScrollView(
          key: const PageStorageKey('top-charts-scroll'),
          slivers: [
            SliverToBoxAdapter(
              child: PageHeader(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HeaderButton(icon: LucideIcons.chevronLeft, onTap: onBack, label: 'Back'),
                    const SizedBox(height: 14),
                    LargeTitle('Top Charts', caption: '${ranked.length} dishes · highest rated first'),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, pad.bottom + 24),
              sliver: SliverList.separated(
                itemCount: ranked.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  final r = ranked[i];
                  return FadeIn(
                    offset: const Offset(0, 16),
                    delay: Duration(milliseconds: (i * 50).clamp(0, 400)),
                    child: RecipeRow(recipe: r, rank: i + 1, saved: savedIds.contains(r.id), onTap: () => onRecipeSelect(r), onToggleSave: () => onToggleSave(r.id)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
