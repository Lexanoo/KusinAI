import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_meta.dart';
import '../logic/assistant_types.dart';
import '../logic/auth.dart';
import '../logic/cooking_brain.dart';
import '../logic/cooking_session.dart';
import '../logic/lang.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/glass.dart';
import '../widgets/info_sheets.dart';
import '../widgets/skeleton.dart';
import '../widgets/ui.dart';
import '../widgets/user_avatar.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onRecipeSelect, required this.onNavigate, required this.savedIds, required this.onToggleSave, this.onResumeCooking});

  final ValueChanged<Recipe> onRecipeSelect;
  final ValueChanged<String> onNavigate;
  final List<String> savedIds;
  final ValueChanged<String> onToggleSave;

  /// "Continue cooking": back into AI Cooking mode with the dish under way.
  final VoidCallback? onResumeCooking;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// "Magandang umaga / tanghali / hapon / gabi" for the time of day.
String _greeting(DateTime now) => switch (now.hour) {
  >= 5 && < 11 => 'Magandang umaga',
  >= 11 && < 13 => 'Magandang tanghali',
  >= 13 && < 16 => 'Magandang hapon', // 1-4 PM, same as merienda time
  _ => 'Magandang gabi',
};

String _today() {
  final d = DateTime.now();
  return '${d.year}-${d.month}-${d.day}';
}

class _HomeScreenState extends State<HomeScreen> {
  String _category = 'all';

  /// The tip button's dot: today's tip hasn't been opened yet.
  bool _tipUnread = Prefs.string('kusinai-tip-seen') != _today();

  void _openTip() {
    Prefs.setString('kusinai-tip-seen', _today());
    setState(() => _tipUnread = false);
    showDailyTip(context, onCook: widget.onRecipeSelect);
  }

  /// Explore's "See all": the full ranked list on its own page.
  void _seeAll() => widget.onNavigate('charts');

  // Home is rebuilt each time you come back from a recipe. The scroll views keep their place through
  // PageStorageKeys; the category is kept here, so the dishes line up with where you were.
  static const _filtersId = 'home-filters';
  PageStorageBucket? _bucket;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bucket != null) return;
    _bucket = PageStorage.maybeOf(context);
    if (_bucket?.readState(context, identifier: _filtersId) case {'category': String c}) _category = c;
  }

  @override
  void dispose() {
    _bucket?.writeState(context, {'category': _category}, identifier: _filtersId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final user = auth.user;
    // Searching is on its own tab (search_screen.dart); Home filters by category
    final filtered = [for (final r in recipes) if (_category == 'all' || r.category.toLowerCase() == _category) r];
    final name = user?.displayName;

    return ScrollBackBar(
      buttons: Align(alignment: Alignment.centerRight, child: _headerButtons(context)),
      child: GlassBackdrop(
      child: ListenableBuilder(
        listenable: CookingSession.instance,
        builder: (context, _) {
          final session = CookingSession.instance;
          final cooking = widget.onResumeCooking == null ? null : session.resumable;
          // No dish yet, but a conversation with KusinAI to pick back up
          final chat = widget.onResumeCooking == null || cooking != null ? null : session.chat;
          return Stack(
            children: [
              CustomScrollView(
                key: const PageStorageKey('home-scroll'),
                slivers: [
                  SliverToBoxAdapter(child: _top(context, filtered, name)),
                  // Room for the tab bar (and the Continue cooking card)
                  SliverPadding(padding: EdgeInsets.only(bottom: bottomNavHeight + 40 + pad.bottom + (cooking != null || chat != null ? 92 : 0))),
                ],
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomNavHeight + pad.bottom + 12,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: cooking != null
                      ? ContinueCookingCard(key: ValueKey(cooking.recipe!.id), state: cooking, timer: session.timer, onContinue: widget.onResumeCooking!, onEnd: _endCooking)
                      : chat != null
                          ? ContinueChatCard(key: const ValueKey('chat'), reply: chat, onContinue: widget.onResumeCooking!, onEnd: session.forgetChat)
                          : const SizedBox(width: double.infinity),
                ),
              ),
            ],
          );
        },
      ),
    ),
    );
  }

  /// The X on the Continue cooking card ends the session (with Undo, in case it was a slip).
  void _endCooking() {
    final session = CookingSession.instance;
    final saved = session.snapshot();
    final dish = session.state?.recipe?.name ?? 'dish';
    session.end();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Stopped cooking $dish'),
        behavior: SnackBarBehavior.floating,
        // Above the tab bar, not over it
        margin: EdgeInsets.fromLTRB(16, 0, 16, bottomNavHeight + MediaQuery.paddingOf(context).bottom + 8),
        action: saved == null || saved.isEmpty ? null : SnackBarAction(label: 'Undo', onPressed: () => session.restore(saved)),
      ),
    );
  }

  /// Today's dish: a different one each day, the same all day.
  Recipe _todaysDish() {
    final now = DateTime.now();
    final reviewed = [for (final r in recipes) if (!r.isAi) r];
    return reviewed[now.difference(DateTime(now.year)).inDays % reviewed.length];
  }

  /// "Tuesday, October 27", for the small line above the large title.
  static String _dateLine(DateTime d) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
  }

  /// Today's tip and the profile photo: in the header, and floating when scrolling up.
  Widget _headerButtons(BuildContext context) {
    final p = context.palette;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Stack(clipBehavior: Clip.none, children: [
        HeaderButton(icon: LucideIcons.lightbulb, onTap: _openTip, label: "Today's cooking tip"),
        if (_tipUnread)
          Positioned(
            top: 1,
            right: 1,
            child: Box(width: 11, height: 11, radius: 5.5, color: p.primary, border: Border.all(color: p.bg, width: 2)),
          ),
      ]),
      const SizedBox(width: 10),
      Tap(scale: 0.9, label: 'Profile', onTap: () => widget.onNavigate('profile'), child: const UserAvatar(size: 42)),
    ]);
  }

  /// The iOS large-title header: the date, the greeting, today's tip and the profile photo.
  Widget _header(BuildContext context, String? name) {
    final top = MediaQuery.paddingOf(context).top;
    final now = DateTime.now();
    final first = name?.split(' ').first;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, top + 14, 20, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: FadeIn(
              offset: const Offset(0, 10),
              child: LargeTitle(first != null ? '${_greeting(now)},\n$first' : '${_greeting(now)}!', caption: _dateLine(now)),
            ),
          ),
          const SizedBox(width: 12),
          Padding(padding: const EdgeInsets.only(bottom: 4), child: _headerButtons(context)),
        ],
      ),
    );
  }

  /// "Today's ulam": an App Store-style feature card, the dish's photo slowly drifting behind it.
  Widget _todayCard(BuildContext context) {
    final dish = _todaysDish();
    final kcal = recipeKcal(dish);
    final still = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: FadeIn(
        delay: const Duration(milliseconds: 120),
        offset: const Offset(0, 24),
        scale: 0.97,
        duration: const Duration(milliseconds: 550),
        child: Tap(
          scale: 0.97,
          label: 'View recipe for ${dish.name}',
          onTap: () => widget.onRecipeSelect(dish),
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(32), boxShadow: shadow(2, context.palette.shadow)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: SizedBox(
                height: 400,
                child: Stack(fit: StackFit.expand, children: [
                  // A slow Ken Burns drift across the photo
                  if (still)
                    RecipeImage(dish.image)
                  else
                    Looping(
                      duration: const Duration(seconds: 28),
                      reverse: true,
                      builder: (context, t, child) => Transform.scale(scale: 1.08 + 0.10 * t, alignment: Alignment(-0.5 + t, -0.2 + 0.4 * t), child: child),
                      child: RecipeImage(dish.image),
                    ),
                  // Shade so the words read on any photo
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x33000000), Color(0x00000000), Color(0x8C000000), Color(0xE6000000)],
                        stops: [0, 0.3, 0.68, 1],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 18,
                    left: 18,
                    child: Glass(
                      radius: 999,
                      elevation: 0,
                      fill: Colors.white.withValues(alpha: 0.18),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(LucideIcons.sparkles, size: 13, color: Brand.amber),
                        const SizedBox(width: 6),
                        Text("TODAY'S ULAM", style: ts(11, weight: FontWeight.w700, color: Colors.white, spacing: 0.8)),
                      ]),
                    ),
                  ),
                  Positioned(
                    left: 22,
                    right: 22,
                    bottom: 22,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(dish.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(34, weight: FontWeight.w700, height: 1.05, spacing: -1.2, color: Colors.white)),
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(
                          child: Wrap(spacing: 14, runSpacing: 6, children: [
                            Meta(metaTime, formatCookTime(dish.totalMinutes), color: white70),
                            if (kcal != null) Meta(metaKcal, '$kcal kcal', color: white70),
                          ]),
                        ),
                        Box(
                          radius: 999,
                          color: Colors.white,
                          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text('Cook', style: ts(14, weight: FontWeight.w700, color: Colors.black)),
                            const SizedBox(width: 4),
                            const Icon(LucideIcons.chevronRight, size: 16, color: Colors.black),
                          ]),
                        ),
                      ]),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A row of iOS capsule chips; the chosen one is filled.
  Widget _capsules(String storageKey, List<String> values, String selected, String Function(String) label, ValueChanged<String> onTap, {IconData? icon}) {
    final p = context.palette;
    return SizedBox(
      height: 50,
      child: ListView.separated(
        key: PageStorageKey(storageKey),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final v = values[i];
          final on = v == selected;
          return Tap(
            scale: 0.93,
            label: label(v),
            onTap: () => onTap(v),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 15),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? p.text : p.surface,
                borderRadius: BorderRadius.circular(999),
                boxShadow: on ? null : shadow(1, p.shadow),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 13, color: on ? p.bg : p.textSubtle), const SizedBox(width: 5)],
                Text(label(v), style: ts(13, weight: FontWeight.w600, color: on ? p.bg : p.textMuted)),
              ]),
            ),
          );
        },
      ),
    );
  }

  /// Everything above the trending list.
  Widget _top(BuildContext context, List<Recipe> filtered, String? name) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, name),
        const SizedBox(height: 18),

        // Categories
        _capsules('home-categories', [for (final c in categories) c.id], _category, (id) => categories.firstWhere((c) => c.id == id).name, (v) => setState(() => _category = v)),
        const SizedBox(height: 18),

        // Today's dish (tucked away while searching or filtering, so the results come first)
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: _category == 'all'
              ? Padding(padding: const EdgeInsets.only(bottom: 26), child: _todayCard(context))
              : const SizedBox(width: double.infinity),
        ),

        // Dishes
        // Explore's "See all" opens the full ranked list (Top Charts)
        _SectionTitle(title: 'Explore', trailing: 'See all', onTrailing: _seeAll),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                Icon(LucideIcons.searchX, size: 36, color: p.textFaint),
                const SizedBox(height: 10),
                Text('No recipes found', style: ts(16, weight: FontWeight.w600, color: p.textMuted)),
                Text('Try a different category', style: ts(13, color: p.textSubtle)),
              ],
            ),
          )
        else
          SizedBox(
            height: 250,
            child: ListView.separated(
              key: const PageStorageKey('home-dishes'),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              physics: const BouncingScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) => FadeIn(
                key: ValueKey('${_category}_${filtered[i].id}'),
                offset: const Offset(30, 0),
                delay: Duration(milliseconds: (i * 60).clamp(0, 400)),
                child: PhotoCard(recipe: filtered[i], onTap: () => widget.onRecipeSelect(filtered[i])),
              ),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// The "Continue cooking" pop-up on Home: the dish you started, where you are, and the timer.
class ContinueCookingCard extends StatelessWidget {
  const ContinueCookingCard({super.key, required this.state, required this.timer, required this.onContinue, required this.onEnd});

  final CookingState state;
  final TimerView timer;
  final VoidCallback onContinue;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final r = state.recipe!;
    final total = r.steps.length;
    return Tap(
      scale: 0.98,
      label: 'Continue cooking ${r.name}',
      onTap: onContinue,
      child: Glass(
        radius: 24,
        elevation: 3,
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(18), child: RecipeImage(r.image, width: 60, height: 60)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Continue cooking',
                    style: ts(12, weight: FontWeight.w600, color: p.primaryText),
                  ),
                  Text(
                    r.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(15, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      // Progress through the steps
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(value: (state.step + 1) / total, minHeight: 5, backgroundColor: p.textFaint.withValues(alpha: 0.25), color: Brand.accent),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Step ${state.step + 1}/$total',
                        style: ts(11.5, weight: FontWeight.w500, color: p.textSubtle),
                      ),
                    ],
                  ),
                  if (timer.active) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(LucideIcons.timer, size: 12, color: Brand.accent),
                        const SizedBox(width: 4),
                        Text(
                          formatClock(timer.seconds),
                          style: ts(12, weight: FontWeight.w600, color: Brand.accent).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Box(
              width: 44,
              height: 44,
              radius: 16,
              gradient: brandGradient,
              shadows: shadow(2, Brand.accent),
              alignment: Alignment.center,
              child: const Icon(LucideIcons.play, size: 20, color: Colors.white),
            ),
            Tap(
              scale: 0.85,
              label: 'Stop cooking',
              onTap: onEnd,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                child: Icon(LucideIcons.x, size: 18, color: p.textSubtle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The "Continue with KusinAI" pop-up on Home: a conversation that hasn't picked a dish yet, with
/// the last thing she said.
class ContinueChatCard extends StatelessWidget {
  const ContinueChatCard({super.key, required this.reply, required this.onContinue, required this.onEnd});

  final AssistantReply reply;
  final VoidCallback onContinue;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tap(
      scale: 0.98,
      label: 'Continue with KusinAI',
      onTap: onContinue,
      child: Glass(
        radius: 24,
        elevation: 3,
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            Box(
              width: 60,
              height: 60,
              radius: 18,
              color: p.primarySoft,
              alignment: Alignment.center,
              child: Icon(LucideIcons.messageCircle, size: 26, color: p.primaryText),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Continue with KusinAI', style: ts(12, weight: FontWeight.w600, color: p.primaryText)),
                  const SizedBox(height: 2),
                  Text(
                    reply.speech,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ts(13.5, color: p.textMuted, height: 1.3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Box(
              width: 44,
              height: 44,
              radius: 16,
              gradient: brandGradient,
              shadows: shadow(2, Brand.accent),
              alignment: Alignment.center,
              child: const Icon(LucideIcons.play, size: 20, color: Colors.white),
            ),
            Tap(
              scale: 0.85,
              label: 'Dismiss',
              onTap: onEnd,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                child: Icon(LucideIcons.x, size: 18, color: p.textSubtle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing, this.onTrailing});

  final String title;
  final String? trailing;
  final VoidCallback? onTrailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Text(trailing ?? '', style: ts(14, weight: onTrailing != null ? FontWeight.w600 : FontWeight.w400, color: onTrailing != null ? p.primaryText : p.textSubtle));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: Text(title, style: ts(22, weight: FontWeight.w700, spacing: -0.6))),
          if (trailing != null) onTrailing != null ? Tap(label: trailing, onTap: onTrailing, child: t) : t,
        ],
      ),
    );
  }
}

/// A tall photo card: the dish fills it, with its name on a strip of glass at the bottom.
class PhotoCard extends StatelessWidget {
  const PhotoCard({super.key, required this.recipe, required this.onTap});

  final Recipe recipe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tap(
      scale: 0.95,
      label: recipe.name,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), boxShadow: shadow(2, p.shadow)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            width: 168,
            child: Stack(fit: StackFit.expand, children: [
              RecipeImage(recipe.image),
              if (recipe.isAi)
                Positioned(
                  top: 10,
                  left: 10,
                  child: Glass(
                    radius: 999,
                    elevation: 0,
                    blur: 12,
                    fill: Colors.black.withValues(alpha: 0.25),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(LucideIcons.sparkles, size: 11, color: Brand.amber),
                      const SizedBox(width: 3),
                      Text('AI', style: ts(11, weight: FontWeight.w700, color: Colors.white)),
                    ]),
                  ),
                ),
              Positioned(
                top: 10,
                right: 10,
                child: Glass(
                  radius: 999,
                  elevation: 0,
                  blur: 12,
                  fill: Colors.black.withValues(alpha: 0.25),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.star_rounded, size: 13, color: Brand.amber),
                    const SizedBox(width: 2),
                    Text(recipeRating(recipe).toStringAsFixed(1), style: ts(11.5, weight: FontWeight.w600, color: Colors.white)),
                  ]),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Glass(
                  radius: 18,
                  elevation: 0,
                  blur: 16,
                  fill: Colors.black.withValues(alpha: 0.28),
                  padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(recipe.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w600, color: Colors.white)),
                    const SizedBox(height: 2),
                    Meta(metaTime, formatCookTime(recipe.totalMinutes), color: white70),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A clean list row: its chart position (on Home), photo, name, rating, time, calories and a heart.
class RecipeRow extends StatelessWidget {
  const RecipeRow({super.key, required this.recipe, required this.saved, required this.onTap, required this.onToggleSave, this.trailing, this.rank});

  final Recipe recipe;
  final bool saved;
  final VoidCallback onTap;
  final VoidCallback onToggleSave;

  /// Shown under the details (e.g. a Cook button on the Saved screen).
  final Widget? trailing;

  /// Position in Top Charts.
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final kcal = recipeKcal(recipe);
    return Tap(
      scale: 0.98,
      label: recipe.name,
      onTap: onTap,
      child: Glass(
        radius: 22,
        blur: 0,
        elevation: 1,
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            if (rank != null)
              SizedBox(
                width: 32,
                child: Text('$rank', textAlign: TextAlign.center, style: ts(20, weight: FontWeight.w700, color: rank! <= 3 ? p.primary : p.textFaint, spacing: -0.5)),
              ),
            ClipRRect(borderRadius: BorderRadius.circular(16), child: RecipeImage(recipe.image, width: 72, height: 72)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(recipe.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(15, weight: FontWeight.w600, height: 1.25)),
                  const SizedBox(height: 2),
                  Text('${recipe.category} · ${recipe.difficulty}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, color: p.textSubtle)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (recipe.isAi) Pill('AI', color: p.accentSoft, textColor: p.accentText, size: 10) else Stars(recipeRating(recipe), size: 11),
                      Meta(metaTime, formatCookTime(recipe.totalMinutes)),
                      if (kcal != null) Meta(metaKcal, '$kcal kcal'),
                    ],
                  ),
                  if (trailing != null) ...[const SizedBox(height: 8), trailing!],
                ],
              ),
            ),
            Tap(
              scale: 0.8,
              label: saved ? 'Unsave' : 'Save',
              onTap: onToggleSave,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
                  child: Icon(saved ? Icons.favorite_rounded : Icons.favorite_border_rounded, key: ValueKey(saved), size: 22, color: saved ? p.primary : p.textFaint),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
