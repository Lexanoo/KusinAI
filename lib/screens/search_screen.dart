// The Search tab: find a dish by name, or type what you have ("manok, gata, sili") to see what you
// can cook with it. A Filipino dish the app doesn't have can be written with AI.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../logic/ai_recipes.dart';
import '../logic/pantry.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/glass.dart';
import '../widgets/ui.dart';
import 'home_screen.dart' show RecipeRow;

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.onRecipeSelect, required this.savedIds, required this.onToggleSave});

  final ValueChanged<Recipe> onRecipeSelect;
  final List<String> savedIds;
  final ValueChanged<String> onToggleSave;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _focus = FocusNode();
  final _search = TextEditingController();
  String _query = '';

  /// Gemini is writing a recipe for the search.
  bool _writing = false;
  String? _aiError;
  String? _aiSuggestion;

  // The search is kept when they open a recipe and come back (the screen is rebuilt then)
  static const _queryId = 'search-query';
  PageStorageBucket? _bucket;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bucket != null) return;
    _bucket = PageStorage.maybeOf(context);
    if (_bucket?.readState(context, identifier: _queryId) case final String q) {
      _query = q;
      _search.text = q;
    }
    // Nothing typed yet: ready to type straight away (with a search kept from before, the results
    // come first and the keyboard stays down)
    if (_query.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _bucket?.writeState(context, _query, identifier: _queryId);
    _focus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _set(String q) => setState(() {
        _query = q;
        _aiError = null;
        _aiSuggestion = null;
      });

  /// The dish isn't in the app: KusinAI writes it with AI and opens it (it's kept once they save or cook it).
  Future<void> _writeWithAi() async {
    final dish = _query.trim();
    if (dish.isEmpty || _writing) return;
    _focus.unfocus();
    setState(() {
      _writing = true;
      _aiError = null;
      _aiSuggestion = null;
    });
    try {
      final recipe = await generateRecipe(dish);
      if (mounted) widget.onRecipeSelect(recipe);
    } on AiRecipeError catch (e) {
      if (mounted) {
        setState(() {
          _aiError = e.message;
          _aiSuggestion = e.suggestion;
        });
      }
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final p = context.palette;
    final q = _query.trim().toLowerCase();
    // "manok, gata, sili": what can be cooked with what they have
    var pantry = looksLikePantry(_query) ? recipesWith(pantryTerms(_query), limit: 20) : null;
    var results = pantry != null
        ? [for (final m in pantry) m.recipe]
        : [
            for (final r in recipes)
              if (q.isEmpty || r.name.toLowerCase().contains(q) || (r.tagalog ?? '').toLowerCase().contains(q) || r.category.toLowerCase().contains(q)) r,
          ];
    // One word that isn't a dish ("gata", "kangkong"): the dishes that use it
    var byIngredient = false;
    if (pantry == null && results.isEmpty && q.length >= 3) {
      final uses = recipesWith([q], limit: 20);
      if (uses.isNotEmpty) {
        pantry = uses;
        results = [for (final m in uses) m.recipe];
        byIngredient = true;
      }
    }

    final String title;
    final String caption;
    if (byIngredient) {
      title = 'Dishes with ${_query.trim()}';
      caption = '${results.length} ${results.length == 1 ? 'dish uses' : 'dishes use'} it';
    } else if (pantry != null) {
      title = 'You can cook';
      caption = 'with what you have';
    } else if (q.isEmpty) {
      title = 'All dishes';
      caption = 'Type a dish, or what you have: manok, gata, sili';
    } else {
      title = 'Results';
      caption = '${results.length} ${results.length == 1 ? 'dish' : 'dishes'}';
    }

    return GlassBackdrop(
      child: CustomScrollView(
        key: const PageStorageKey('search-scroll'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, pad.top + 14, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const LargeTitle('Search'),
                const SizedBox(height: 14),
                _field(p),
                const SizedBox(height: 22),
                Text(title, style: ts(20, weight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(caption, style: ts(13, color: p.textSubtle)),
                const SizedBox(height: 12),
              ]),
            ),
          ),
          if (results.isEmpty && q.length >= 3 && pantry == null)
            SliverToBoxAdapter(child: _aiCreate(context))
          else if (results.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(children: [
                  Icon(LucideIcons.searchX, size: 36, color: p.textFaint),
                  const SizedBox(height: 10),
                  Text('No recipes found', style: ts(16, weight: FontWeight.w600, color: p.textMuted)),
                  Text('Try a different dish or ingredient', style: ts(13, color: p.textSubtle)),
                ]),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.separated(
                itemCount: results.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  final r = results[i];
                  final match = pantry?[i];
                  return RecipeRow(
                    recipe: r,
                    saved: widget.savedIds.contains(r.id),
                    onTap: () => widget.onRecipeSelect(r),
                    onToggleSave: () => widget.onToggleSave(r.id),
                    trailing: match == null ? null : _pantryNote(p, match),
                  );
                },
              ),
            ),
          // Room for the tab bar
          SliverPadding(padding: EdgeInsets.only(bottom: bottomNavHeight + 40 + pad.bottom)),
        ],
      ),
    );
  }

  /// The iOS search field.
  Widget _field(Palette p) {
    final fill = p.isDark ? const Color(0xFF1C1C1E) : const Color(0x1F767680);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: 44,
      padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _focus.hasFocus ? p.primary.withValues(alpha: 0.6) : Colors.transparent, width: 1.5),
      ),
      child: Row(children: [
        Icon(LucideIcons.search, size: 17, color: p.textSubtle),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            focusNode: _focus,
            controller: _search,
            onChanged: _set,
            style: ts(15),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              hintText: 'Search dishes, e.g. Sinigang',
              hintStyle: ts(15, color: p.textSubtle),
            ),
          ),
        ),
        if (_query.isNotEmpty)
          Tap(
            scale: 0.85,
            label: 'Clear search',
            onTap: () {
              _search.clear();
              _set('');
            },
            child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.cancel_rounded, size: 18, color: p.textFaint)),
          ),
      ]),
    );
  }

  /// "Uses manok, gata · Needs sili" under a pantry match.
  Widget _pantryNote(Palette p, PantryMatch m) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          [if (m.uses.isNotEmpty) 'Uses ${m.uses.take(3).join(', ')}', if (m.missing.isNotEmpty) 'Needs ${m.missing.take(3).join(', ')}${m.missing.length > 3 ? '…' : ''}'].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: ts(12, color: p.textSubtle, height: 1.4),
        ),
      );

  /// Shown when the search finds nothing: offer to have KusinAI write the recipe.
  Widget _aiCreate(BuildContext context) {
    final p = context.palette;
    final ready = aiRecipesAvailable;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: FadeIn(
        offset: const Offset(0, 14),
        child: Glass(
          radius: 26,
          blur: 0,
          elevation: 2,
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Box(width: 44, height: 44, radius: 22, gradient: brandGradient, alignment: Alignment.center, child: const Icon(LucideIcons.sparkles, size: 20, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Not in the app yet', style: ts(16, weight: FontWeight.w700)),
                  Text('KusinAI can write it for you', style: ts(12.5, color: p.textSubtle)),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            Text(
              "“${_query.trim()}” isn't one of KusinAI's recipes yet. She can write it with AI: ingredients, step-by-step directions and timers.",
              style: ts(13.5, color: p.textMuted, height: 1.5),
            ),
            const SizedBox(height: 14),
            Tap(
              scale: 0.97,
              label: 'Write it with AI',
              onTap: ready && !_writing ? _writeWithAi : null,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: ready ? 1 : 0.5,
                child: Box(
                  radius: 16,
                  gradient: brandGradient,
                  shadows: shadow(2, Brand.accent),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (_writing)
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    else
                      const Icon(LucideIcons.wandSparkles, size: 17, color: Colors.white),
                    const SizedBox(width: 8),
                    Text(_writing ? 'Writing your recipe…' : 'Write it with AI', style: ts(14.5, weight: FontWeight.w600, color: Colors.white)),
                  ]),
                ),
              ),
            ),
            if (!ready) ...[const SizedBox(height: 8), Text('Sign in to have KusinAI write new recipes.', textAlign: TextAlign.center, style: ts(12.5, color: p.textSubtle))],
            if (_aiError != null) ...[const SizedBox(height: 10), Text(_aiError!, textAlign: TextAlign.center, style: ts(13, color: p.danger, height: 1.4))],
            if (_aiSuggestion != null) ...[
              const SizedBox(height: 8),
              Center(
                child: Tap(
                  label: 'Search $_aiSuggestion',
                  onTap: () {
                    final s = _aiSuggestion!;
                    _search.text = s;
                    _set(s);
                  },
                  child: Text('Try $_aiSuggestion', style: ts(13.5, weight: FontWeight.w600, color: p.primaryText)),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
