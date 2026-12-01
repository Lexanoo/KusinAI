// The cook's real progress: every dish finished in AI Cooking Mode is logged (per account, on this
// phone), and the profile's stats, streak, badges and level are worked out from that log.

import 'dart:convert';

import '../data/recipe_data.dart';
import '../data/recipe_store.dart';
import 'auth.dart';
import 'cloud.dart';
import 'lang.dart';

class CookEntry {
  const CookEntry(this.recipeId, this.at);
  final String recipeId;
  final DateTime at;
}

class CookBadge {
  const CookBadge({required this.icon, required this.label, required this.how, required this.earned});
  final String icon;
  final String label;

  /// How to earn it.
  final String how;
  final bool earned;
}

class CookLevel {
  const CookLevel(this.name, this.from, this.to);
  final String name;

  /// Different dishes cooked to reach this level, and to reach the next (null at the top).
  final int from;
  final int? to;

  @override
  bool operator ==(Object other) => other is CookLevel && other.name == name && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(name, from, to);
}

/// The levels, as shares of all the dishes in the app (10%, 35%, 70%): when dishes are added (built-in,
/// by an admin, or the cook's own AI recipes), the targets and the progress bar follow by themselves.
/// [dishCount] is for tests.
List<CookLevel> cookLevels([int? dishCount]) {
  final n = dishCount ?? recipes.length;
  int share(double f, int atLeast) => (n * f).round() < atLeast ? atLeast : (n * f).round();
  final intermediate = share(0.10, 1);
  final advanced = share(0.35, intermediate + 1);
  final master = share(0.70, advanced + 1);
  return [
    CookLevel('Beginner', 0, intermediate),
    CookLevel('Intermediate', intermediate, advanced),
    CookLevel('Advanced', advanced, master),
    CookLevel('Master', master, null),
  ];
}

/// Sinigang and Bulalo, for the Sabaw Lover badge.
const _soupIds = {'2', '4'};

/// A dish the cook has finished at least once: their dish badge on the profile.
typedef CookedDish = ({String id, String name, String image, int times, bool fromAi});

abstract final class CookingProgress {
  static String get _account => auth.user?.email ?? 'guest';
  static String get _key => 'kusinai-cooked-$_account';

  /// Names of finished dishes that aren't app recipes (written by Gemini, or guided from the web), so
  /// their badges keep their name even after the AI recipe is gone.
  static String get _namesKey => 'kusinai-cooked-names-$_account';

  static List<CookEntry> get entries => [
        for (final raw in Prefs.stringList(_key))
          if (raw.split('|') case [final id, final ms]) CookEntry(id, DateTime.fromMillisecondsSinceEpoch(int.tryParse(ms) ?? 0)),
      ];

  /// Logs a finished dish. [name] is for a dish that isn't a built-in or official recipe.
  static void recordCooked(String recipeId, [DateTime? at, String? name]) {
    final when = at ?? DateTime.now();
    Prefs.setStringList(_key, [...Prefs.stringList(_key), '$recipeId|${when.millisecondsSinceEpoch}']);
    if (name != null && name.trim().isNotEmpty) Prefs.setString(_namesKey, jsonEncode({..._names, recipeId: name.trim()}));
    Cloud.addCooked(recipeId, when);
  }

  /// The id for a dish Gemini guided the cook through without an app recipe ("guided:sinigang-na-hipon").
  static String guidedId(String dish) => 'guided:${dish.toLowerCase().replaceAll(RegExp(r'[^a-z0-9ñ]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '')}';

  static Map<String, String> get _names {
    try {
      final raw = Prefs.string(_namesKey);
      if (raw == null || raw.isEmpty) return const {};
      return {for (final MapEntry(:key, :value) in (jsonDecode(raw) as Map).entries) '$key': '$value'};
    } catch (_) {
      return const {};
    }
  }

  /// The dish's name, or null when it isn't known any more.
  static String? dishName(String id) {
    final named = RecipeStore.byId(id)?.name ?? _names[id];
    if (named != null) return named;
    if (!id.startsWith('guided:')) return null;
    // From another phone (only the id syncs): "guided:sinigang-na-hipon" → "Sinigang Na Hipon"
    return [for (final w in id.substring(7).split('-')) if (w.isNotEmpty) '${w[0].toUpperCase()}${w.substring(1)}'].join(' ');
  }

  /// Written by Gemini or guided from the web rather than one of the app's checked recipes.
  static bool _fromAi(String id) => id.startsWith('guided:') || _names.containsKey(id) || (RecipeStore.byId(id)?.isAi ?? false);

  /// Every dish finished at least once, most recently cooked first.
  static List<CookedDish> get cookedDishes {
    final times = <String, int>{};
    final last = <String, DateTime>{};
    for (final e in entries) {
      times[e.recipeId] = (times[e.recipeId] ?? 0) + 1;
      if (last[e.recipeId] == null || e.at.isAfter(last[e.recipeId]!)) last[e.recipeId] = e.at;
    }
    final ids = times.keys.toList()..sort((a, b) => last[b]!.compareTo(last[a]!));
    return [
      for (final id in ids)
        if (dishName(id) case final name?) (id: id, name: name, image: RecipeStore.byId(id)?.image ?? '', times: times[id]!, fromAi: _fromAi(id)),
    ];
  }

  /// Logs a finished dish and returns what it newly earned: achievement badges, and the dish's own
  /// badge the first time it's cooked.
  static List<({String icon, String label})> finishDish(String recipeId, {String? name}) {
    final before = {for (final b in badges) if (b.earned) b.label};
    final firstTime = !entries.any((e) => e.recipeId == recipeId);
    recordCooked(recipeId, null, name);
    return [
      if (firstTime) (icon: '🍽️', label: dishName(recipeId) ?? name ?? 'New dish'),
      for (final b in badges)
        if (b.earned && !before.contains(b.label)) (icon: b.icon, label: b.label),
    ];
  }

  /// Replaces the log with [raw] entries ('recipeId|millis'), as merged with the cloud.
  static void replaceAll(List<String> raw) => Prefs.setStringList(_key, raw);

  static int get cooked => entries.length;

  /// Days in a row (ending today or yesterday) with at least one dish cooked.
  static int get streak {
    final days = {for (final e in entries) DateTime(e.at.year, e.at.month, e.at.day)};
    final now = DateTime.now();
    var day = DateTime(now.year, now.month, now.day);
    if (!days.contains(day)) day = day.subtract(const Duration(days: 1));
    var n = 0;
    while (days.contains(day)) {
      n++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return n;
  }

  static List<CookBadge> get badges {
    final list = entries;
    final distinct = {for (final e in list) e.recipeId};
    final soups = list.where((e) => _soupIds.contains(e.recipeId)).length;
    final dishes = [for (final id in distinct) ?RecipeStore.byId(id)];
    final ulam = dishes.where((r) => r.category == 'Lunch' || r.category == 'Dinner' || r.category == 'Soup').length;
    bool cookedA(String category) => dishes.any((r) => r.category == category);
    final laguna = dishes.where((r) => r.region == 'Laguna').length;
    return [
      CookBadge(icon: '🍳', label: 'First Cook', how: 'Finish your first dish in AI Cooking Mode.', earned: list.isNotEmpty),
      CookBadge(icon: '⭐', label: '5-Star Chef', how: 'Finish 5 dishes.', earned: list.length >= 5),
      CookBadge(icon: '🔥', label: '7-Day Streak', how: 'Cook something 7 days in a row.', earned: streak >= 7),
      CookBadge(icon: '🏆', label: 'Master', how: 'Cook every dish in the app (${recipes.length}).', earned: distinct.length >= recipes.length),
      CookBadge(icon: '🌶️', label: 'Spice Expert', how: 'Cook 3 different dishes.', earned: distinct.length >= 3),
      CookBadge(icon: '🍲', label: 'Sabaw Lover', how: 'Cook Sinigang or Bulalo 3 times.', earned: soups >= 3),
      CookBadge(icon: '🍛', label: 'Ulam Master', how: 'Cook 10 different ulam (lunch, dinner or soup dishes).', earned: ulam >= 10),
      CookBadge(icon: '🌅', label: 'Almusal Champ', how: 'Cook a breakfast dish.', earned: cookedA('Breakfast')),
      CookBadge(icon: '🍌', label: 'Merienda Time', how: 'Cook a merienda.', earned: cookedA('Merienda')),
      CookBadge(icon: '🏞️', label: 'Taste of Laguna', how: 'Cook 3 different dishes from Laguna.', earned: laguna >= 3),
      CookBadge(
        icon: '🌐',
        label: 'Web Explorer',
        how: 'Finish a dish KusinAI wrote for you, or one Gemini guided you through from the web.',
        earned: distinct.any(_fromAi),
      ),
    ];
  }

  /// Different dishes finished (cooking the same dish again doesn't level you up).
  static int get distinctCooked => {for (final e in entries) e.recipeId}.length;

  /// How many dishes there are to cook in the app right now.
  static int get dishesInApp => recipes.length;

  static CookLevel get level {
    final n = distinctCooked;
    return cookLevels().lastWhere((l) => n >= l.from);
  }

  /// The level after the current one, or null at the top.
  static CookLevel? get nextLevel {
    final levels = cookLevels();
    final i = levels.indexOf(level);
    return i + 1 < levels.length ? levels[i + 1] : null;
  }

  /// 0–1 progress from the current level to the next.
  static double get levelProgress {
    final l = level;
    if (l.to == null) return 1;
    return ((distinctCooked - l.from) / (l.to! - l.from)).clamp(0.0, 1.0);
  }
}
