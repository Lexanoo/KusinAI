// "What can I cook with what I have?": ranks the recipes by how many of the cook's ingredients they
// use, and what's still missing. Kitchen staples (salt, oil, garlic, onion…) are assumed to be at home.

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_store.dart';

/// Assumed to be in every Filipino kitchen, so they don't count as missing.
const _staples = {'salt', 'pepper', 'peppercorns', 'black pepper', 'cooking oil', 'oil', 'water', 'garlic', 'onion', 'onions', 'sugar', 'soy sauce', 'vinegar', 'fish sauce', 'patis', 'rice'};

/// [have] is how many of the cook's ingredients the recipe uses; [uses] are its ingredients that match.
typedef PantryMatch = ({Recipe recipe, int have, List<String> uses, List<String> missing});

/// The words of a "chicken, gata, sili" or "may manok at gata ako" list.
List<String> pantryTerms(String text) => [
      for (final t in text.toLowerCase().split(RegExp(r',|\band\b|\bat\b|\bsaka\b|\bwith\b|\bmay\b|\bako\b|\bi have\b|\n')))
        if (t.trim().length >= 3) t.trim(),
    ];

/// Whether the text reads like a list of ingredients rather than a dish name.
bool looksLikePantry(String text) => text.contains(',') || RegExp(r'^(i have|may|meron|with)\b', caseSensitive: false).hasMatch(text.trim());

/// Recipes that use the most of [have], best first (only ones that use at least one).
List<PantryMatch> recipesWith(List<String> have, {int limit = 6}) {
  final terms = [for (final h in have) h.toLowerCase().trim()]..removeWhere((t) => t.isEmpty);
  if (terms.isEmpty) return const [];
  final out = <PantryMatch>[];
  for (final r in recipes) {
    final fil = filFor(r)?.ingredients ?? const {};
    final uses = <String>[];
    final missing = <String>[];
    final matched = <String>{};
    for (final i in r.ingredients) {
      final names = '${i.name} ${fil[i.id]?.name ?? ''}'.toLowerCase();
      final hits = terms.where((t) => names.contains(t) || t.contains(i.name.toLowerCase()));
      if (hits.isNotEmpty) {
        matched.addAll(hits);
        uses.add(i.name);
      } else if (!_staples.any((s) => i.name.toLowerCase() == s || i.name.toLowerCase().startsWith('$s '))) {
        missing.add(i.name);
      }
    }
    if (uses.isNotEmpty) out.add((recipe: r, have: matched.length, uses: uses, missing: missing));
  }
  // Most of what they have first (one "pork" matching four cuts counts once), then the least to buy
  out.sort((a, b) => b.have != a.have ? b.have.compareTo(a.have) : a.missing.length.compareTo(b.missing.length));
  return out.take(limit).toList();
}
