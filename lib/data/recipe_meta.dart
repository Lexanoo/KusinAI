// Small display facts about a recipe, shared by the cards and the recipe page.

import 'models.dart';
import 'recipe_store.dart';

/// A display rating per dish (4.2–4.9) that stays put between rebuilds.
double recipeRating(Recipe r) => 4.2 + ((stableNumber(r.id) * 37) % 8) / 10;

/// Estimated calories per serving, or null when unknown.
int? recipeKcal(Recipe r) => nutritionOf(r)?.kcal;

const _fractions = {'¼': 0.25, '⅓': 1 / 3, '½': 0.5, '⅔': 2 / 3, '¾': 0.75};

/// Units that take an "s" for more than one.
const _countable = {'piece', 'clove', 'cup', 'stalk', 'head', 'thumb', 'bunch', 'slice', 'tablet', 'can', 'small', 'large'};

final _qty = RegExp(r'^(\d+(?:\.\d+)?)?([¼⅓½⅔¾])?');

/// The number at the start of [s] ("1½", "500", "¼") and how many characters it takes, or null.
(double, int)? _readQty(String s) {
  final m = _qty.firstMatch(s);
  if (m == null || m.end == 0) return null;
  return ((m[1] == null ? 0 : double.parse(m[1]!)) + (m[2] == null ? 0 : _fractions[m[2]]!), m.end);
}

/// Grams and millilitres read best as round numbers; cups and spoons as kitchen fractions.
String _writeQty(double v, {required bool metric}) {
  if (metric) {
    if (v >= 100) return '${(v / 10).round() * 10}';
    return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
  }
  var whole = v.floor();
  var part = '';
  var err = v - whole;
  for (final MapEntry(:key, :value) in _fractions.entries) {
    if ((v - whole - value).abs() < err) {
      err = (v - whole - value).abs();
      part = key;
    }
  }
  if ((whole + 1 - v) < err) {
    whole++;
    part = '';
  }
  if (whole == 0 && part.isEmpty) part = '¼';
  return '${whole == 0 ? '' : whole}$part';
}

/// An ingredient amount for [factor] times the servings: "½ cup" × 2 → "1 cup", "500g" × 1.5 →
/// "750g", "3 to 5 pieces" × 2 → "6 to 10 pieces". Amounts without a number ("for frying") stay put.
String scaleAmount(String amount, double factor) {
  if (factor == 1) return amount;
  final first = _readQty(amount);
  if (first == null) return amount;
  var rest = amount.substring(first.$2);
  final metric = RegExp(r'^\s?(g|kg|ml|l)\b', caseSensitive: false).hasMatch(rest);
  var top = first.$1 * factor;
  var out = _writeQty(top, metric: metric);
  // A range: "3 to 5 pieces"
  if (rest.startsWith(' to ')) {
    if (_readQty(rest.substring(4)) case (final v, final len)) {
      top = v * factor;
      out += ' to ${_writeQty(top, metric: metric)}';
      rest = rest.substring(4 + len);
    }
  }
  // "1 piece" → "2 pieces", and back
  final unit = RegExp(r'^ ([a-z]+)').firstMatch(rest);
  if (unit != null) {
    final word = unit[1]!;
    final single = word.endsWith('s') && _countable.contains(word.substring(0, word.length - 1)) ? word.substring(0, word.length - 1) : word;
    if (_countable.contains(single)) {
      final plural = single == 'bunch' ? 'bunches' : '${single}s';
      final fixed = top > 1 && single != 'small' && single != 'large' ? plural : single;
      rest = ' $fixed${rest.substring(unit.end)}';
    }
  }
  return '$out$rest';
}
