import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/glass.dart';
import '../widgets/ui.dart';
import 'home_screen.dart' show RecipeRow;

class SavedRecipesScreen extends StatelessWidget {
  const SavedRecipesScreen({super.key, required this.onBack, required this.savedIds, required this.onToggleSave, required this.onRecipeSelect});

  final VoidCallback onBack;
  final List<String> savedIds;
  final ValueChanged<String> onToggleSave;
  final ValueChanged<Recipe> onRecipeSelect;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final saved = recipes.where((r) => savedIds.contains(r.id)).toList();
    final p = context.palette;

    return GlassBackdrop(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              HeaderButton(icon: LucideIcons.chevronLeft, onTap: onBack, label: 'Back'),
              const SizedBox(height: 14),
              LargeTitle('Saved', caption: '${saved.length} ${saved.length == 1 ? 'dish' : 'dishes'}'),
            ]),
          ),
          Expanded(
            child: saved.isEmpty
                ? Center(
                    child: FadeIn(
                      offset: const Offset(0, 20),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Glass(
                          radius: 28,
                          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Box(width: 72, height: 72, radius: 36, color: p.primarySoft, alignment: Alignment.center, child: Icon(LucideIcons.heart, size: 32, color: p.primary)),
                            const SizedBox(height: 16),
                            Text('No saved recipes yet', style: ts(17, weight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            Text('Tap the heart on any recipe to keep it here.', textAlign: TextAlign.center, style: ts(13, color: p.textSubtle, height: 1.5)),
                            const SizedBox(height: 20),
                            Tap(
                              scale: 0.97,
                              onTap: onBack,
                              child: Box(
                                radius: 16,
                                gradient: brandGradient,
                                shadows: shadow(2, Brand.accent),
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                child: Text('Browse recipes', style: ts(14, weight: FontWeight.w600, color: Colors.white)),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    // Keeps its place while you look at a recipe
                    key: const PageStorageKey('saved-list'),
                    padding: EdgeInsets.fromLTRB(20, 8, 20, bottomNavHeight + 30 + pad.bottom),
                    itemCount: saved.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, i) => FadeIn(
                      key: ValueKey(saved[i].id),
                      offset: const Offset(0, 20),
                      delay: Duration(milliseconds: i * 50),
                      child: RecipeRow(
                        recipe: saved[i],
                        saved: true,
                        onTap: () => onRecipeSelect(saved[i]),
                        onToggleSave: () => onToggleSave(saved[i].id),
                        trailing: Align(
                          alignment: Alignment.centerLeft,
                          child: Tap(
                            scale: 0.95,
                            label: 'Cook ${saved[i].name}',
                            onTap: () => onRecipeSelect(saved[i]),
                            child: Box(
                              radius: 12,
                              gradient: brandGradient,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(LucideIcons.chefHat, size: 14, color: Colors.white),
                                const SizedBox(width: 6),
                                Text('Cook', style: ts(12.5, weight: FontWeight.w600, color: Colors.white)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
