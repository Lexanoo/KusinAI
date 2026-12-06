import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../logic/appearance.dart';
import '../logic/auth.dart';
import '../logic/cloud.dart';
import '../logic/kitchen_context.dart';
import '../logic/lang.dart';
import '../logic/notify.dart';
import '../logic/progress.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/glass.dart';
import '../widgets/info_sheets.dart';
import '../widgets/skeleton.dart';
import '../widgets/ui.dart';
import '../widgets/user_avatar.dart';
import 'admin_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.onBack, required this.onLogout, required this.savedCount});

  final VoidCallback onBack;
  final VoidCallback onLogout;
  final int savedCount;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _notifications = Prefs.notifications;

  /// The verification link was just sent again (the button waits, so it can't be spammed).
  bool _linkSent = false;

  @override
  void initState() {
    super.initState();
    // They may have tapped the link since signing in
    final user = auth.user;
    if (user != null && !user.emailVerified && !user.google) {
      auth.refreshVerified().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  Future<void> _resendLink() async {
    if (_linkSent) return;
    setState(() => _linkSent = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final margin = EdgeInsets.fromLTRB(16, 0, 16, bottomNavHeight + MediaQuery.paddingOf(context).bottom + 8);
    try {
      await auth.resendVerification();
      messenger?.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, margin: margin, content: Text('Verification link sent to ${auth.user?.email ?? 'your email'}')));
    } on AuthFailure catch (e) {
      messenger?.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, margin: margin, content: Text(e.message)));
      if (mounted) setState(() => _linkSent = false);
    }
  }

  /// A Google account has no password; this adds one so the same account (and its cloud data)
  /// also opens with email + password, e.g. on the Windows app where Google sign-in isn't available.
  Future<void> _setPassword() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final margin = EdgeInsets.fromLTRB(16, 0, 16, bottomNavHeight + MediaQuery.paddingOf(context).bottom + 8);
    final field = TextEditingController();
    String? error;
    final done = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          backgroundColor: context.palette.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Set a password', style: ts(18, weight: FontWeight.w800)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Then you can sign in with ${auth.user?.email ?? 'your email'} and this password, or keep using Google.',
                style: ts(13, color: context.palette.textMuted, height: 1.4)),
            const SizedBox(height: 12),
            TextField(
              controller: field,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(hintText: 'At least 8 characters, letters and numbers', errorText: error, errorMaxLines: 3),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text('Cancel', style: ts(14, color: context.palette.textMuted))),
            TextButton(
              onPressed: () async {
                try {
                  await auth.setPassword(field.text);
                  if (context.mounted) Navigator.of(context).pop(true);
                } on AuthFailure catch (e) {
                  setDialog(() => error = e.message);
                }
              },
              child: Text('Save', style: ts(14, weight: FontWeight.w700, color: context.palette.primaryText)),
            ),
          ],
        ),
      ),
    );
    field.dispose();
    if (done ?? false) {
      messenger?.showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, margin: margin, content: const Text('Password set. You can now sign in with email too.')));
      if (mounted) setState(() {});
    }
  }

  /// Suggest dishes for the local weather (uses approximate location).
  bool _weather = KitchenContext.enabled;

  void _toggleWeather() {
    setState(() => _weather = !_weather);
    KitchenContext.enabled = _weather;
    if (_weather) KitchenContext.load(); // asks for location the first time
  }

  Future<void> _toggleNotifications() async {
    final on = !_notifications;
    setState(() => _notifications = on);
    Prefs.notifications = on;
    if (on) await requestNotificationPermission();
  }

  @override
  Widget build(BuildContext context) {
    final user = auth.user;
    final pad = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final badgeWidth = (width - 40 - 24) / 3;
    final badges = CookingProgress.badges;
    final dishes = CookingProgress.cookedDishes;
    final cooked = CookingProgress.cooked;
    final streak = CookingProgress.streak;
    final level = CookingProgress.level;
    final next = CookingProgress.nextLevel;
    final progress = CookingProgress.levelProgress;
    final distinct = CookingProgress.distinctCooked;
    final inApp = CookingProgress.dishesInApp;
    final p = context.palette;

    return ScrollBackBar(onBack: widget.onBack, child: GlassBackdrop(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: bottomNavHeight + 40 + pad.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            PageHeader(
              bottom: 8,
              child: Column(children: [
                Align(alignment: Alignment.centerLeft, child: HeaderButton(icon: LucideIcons.chevronLeft, onTap: widget.onBack, label: 'Back')),
                const SizedBox(height: 14),
                const Align(alignment: Alignment.centerLeft, child: LargeTitle('Profile')),
                const SizedBox(height: 20),
                Row(children: [
                  Stack(clipBehavior: Clip.none, children: [
                    Tap(
                      scale: 0.95,
                      label: 'Change profile photo',
                      onTap: () => showPhotoOptions(context),
                      child: const UserAvatar(size: 80, borderWidth: 3),
                    ),
                    Positioned(
                      bottom: -2,
                      right: -2,
                      child: Tap(
                        scale: 0.85,
                        label: 'Upload a photo',
                        onTap: () => showPhotoOptions(context),
                        child: Box(width: 30, height: 30, radius: 15, gradient: brandGradient, border: Border.all(color: p.surface, width: 2.5), shadows: shadow(2, Brand.accent), alignment: Alignment.center, child: const Icon(LucideIcons.camera, size: 14, color: Colors.white)),
                      ),
                    ),
                    if (user?.emailVerified ?? false)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Box(width: 24, height: 24, radius: 12, color: p.success, border: Border.all(color: p.bg, width: 2), alignment: Alignment.center, child: const Icon(LucideIcons.check, size: 12, color: Colors.white)),
                    ),
                  ]),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(user?.displayName ?? 'Kusinero', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(19, weight: FontWeight.w600)),
                      if (user != null)
                        Row(children: [
                          if (user.google) ...[Icon(LucideIcons.mail, size: 12, color: p.textSubtle), const SizedBox(width: 4)],
                          Flexible(child: Text(user.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, color: p.textSubtle))),
                        ]),
                      if (user != null && !user.emailVerified)
                        Tap(
                          scale: 0.97,
                          label: 'Resend verification email',
                          onTap: _linkSent ? null : _resendLink,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              _linkSent ? 'Link sent. Check your inbox.' : 'Email not verified. Resend link',
                              style: ts(11.5, weight: FontWeight.w600, color: _linkSent ? p.success : p.primaryText, decoration: _linkSent ? null : TextDecoration.underline),
                            ),
                          ),
                        ),
                      if (user != null && user.google && !user.hasPassword)
                        Tap(
                          scale: 0.97,
                          label: 'Set a password',
                          onTap: _setPassword,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text('Set a password to also sign in with email',
                                style: ts(11.5, weight: FontWeight.w600, color: p.primaryText, decoration: TextDecoration.underline)),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        streak > 0 ? '${level.title} · $streak-day streak' : level.title,
                        style: ts(12, weight: FontWeight.w500, color: p.textMuted),
                      ),
                    ]),
                  ),
                ]),
                const SizedBox(height: 20),
                // Stats
                Glass(
                  radius: 22,
                  blur: 0,
                  elevation: 1,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: IntrinsicHeight(
                    child: Row(children: [
                      for (final (i, stat) in [(widget.savedCount, 'Saved'), (cooked, 'Cooked'), (badges.where((b) => b.earned).length, 'Badges')].indexed) ...[
                        if (i > 0) VerticalDivider(width: 1, thickness: 1, color: p.border),
                        Expanded(
                          child: Column(children: [
                            Text('${stat.$1}', style: ts(20, weight: FontWeight.w600)),
                            Text(stat.$2, style: ts(12, color: p.textSubtle)),
                          ]),
                        ),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // Dish badges: every dish finished, including ones Gemini wrote or guided from the web
                Text("Dishes you've cooked", style: ts(17, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  dishes.isEmpty ? 'Finish a dish in AI Cooking Mode to earn its badge.' : '${dishes.length} dish badge${dishes.length == 1 ? '' : 's'}',
                  style: ts(13, color: p.textMuted),
                ),
                const SizedBox(height: 12),
                if (dishes.isNotEmpty)
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    for (final d in dishes)
                      Semantics(
                        label: '${d.name}, cooked ${d.times} time${d.times == 1 ? '' : 's'}${d.fromAi ? ', with Gemini' : ''}',
                        excludeSemantics: true,
                        child: Glass(
                          width: badgeWidth,
                          radius: 22,
                          blur: 0,
                          elevation: 1,
                          padding: const EdgeInsets.all(10),
                          child: Column(children: [
                            Stack(clipBehavior: Clip.none, children: [
                              ClipOval(
                                child: d.image.isEmpty
                                    ? Container(width: 52, height: 52, color: p.primarySoft, alignment: Alignment.center, child: Text(d.fromAi ? '🌐' : '🍽️', style: const TextStyle(fontSize: 24)))
                                    : RecipeImage(d.image, width: 52, height: 52),
                              ),
                              if (d.times > 1)
                                Positioned(
                                  right: -6,
                                  top: -4,
                                  child: Pill('×${d.times}', color: p.primary, textColor: Colors.white, size: 10, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2)),
                                ),
                            ]),
                            const SizedBox(height: 6),
                            Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(11, weight: FontWeight.w600)),
                            if (d.fromAi) Text('with Gemini', style: ts(10, color: p.textSubtle)),
                          ]),
                        ),
                      ),
                  ]),
                const SizedBox(height: 20),

                // Cooking Progress
                Glass(
                  radius: 22,
                  blur: 0,
                  elevation: 1,
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Cooking level', style: ts(15, weight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Icon(LucideIcons.chefHat, size: 20, color: p.primaryText),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(children: [
                          Row(children: [
                            Expanded(child: Text(next == null ? '${level.name}: top level!' : '${level.name} → ${next.name}', style: ts(13, weight: FontWeight.w600, color: p.textMuted))),
                            Text('${(progress * 100).round()}%', style: ts(13, weight: FontWeight.w700, color: p.primaryText)),
                          ]),
                          const SizedBox(height: 4),
                          // Full-width track, filled from the left
                          Box(
                            width: double.infinity,
                            height: 6,
                            radius: 3,
                            color: p.surfaceAlt,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: progress,
                              child: Box(radius: 3, gradient: brandGradient),
                            ),
                          ),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      next == null
                          ? "You've cooked $distinct of the $inApp dishes in the app. Ang galing mo! 🎉"
                          : "You've cooked $distinct of the $inApp dishes in the app. To reach ${next.name}:",
                      style: ts(12, color: p.textSubtle),
                    ),
                    // What the next level asks for, ticked off as the cook gets there
                    for (final g in CookingProgress.nextGoals)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(children: [
                          Icon(g.have >= g.need ? LucideIcons.circleCheck : LucideIcons.circle, size: 16, color: g.have >= g.need ? p.success : p.textFaint),
                          const SizedBox(width: 8),
                          Expanded(child: Text(g.label, style: ts(13, color: g.have >= g.need ? p.textSubtle : p.textMuted))),
                          Text('${g.have.clamp(0, g.need)} / ${g.need}', style: ts(13, weight: FontWeight.w600, color: g.have >= g.need ? p.textSubtle : p.text)),
                        ]),
                      ),
                  ]),
                ),
                const SizedBox(height: 20),

                // Settings
                _Section(title: 'PREFERENCES', rows: [
                  _row(LucideIcons.bell, p.primaryText, 'Timer Notifications', IOSSwitch(on: _notifications, onTap: _toggleNotifications)),
                  _row(LucideIcons.cloudSun, p.info, 'Weather Suggestions', IOSSwitch(on: _weather, onTap: _toggleWeather)),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: appearance,
                    builder: (context, mode, _) => _row(
                      mode == ThemeMode.dark || (mode == ThemeMode.system && p.isDark) ? LucideIcons.moon : LucideIcons.sun,
                      Brand.purple,
                      'Appearance',
                      Segmented<ThemeMode>(
                        values: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark],
                        selected: mode,
                        label: (m) => switch (m) { ThemeMode.light => 'Light', ThemeMode.dark => 'Dark', _ => 'Auto' },
                        onChanged: setAppearance,
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 20),
                _Section(title: 'SUPPORT', rows: [
                  _row(LucideIcons.circleQuestionMark, p.success, 'Help & FAQ', Icon(LucideIcons.chevronRight, size: 16, color: p.textFaint),
                      onTap: () => showInfoSheet(context, title: 'Help & FAQ', icon: LucideIcons.circleQuestionMark, items: helpFaq)),
                  _row(LucideIcons.bookOpen, Brand.orange, 'Cooking Guide for Beginners', Icon(LucideIcons.chevronRight, size: 16, color: p.textFaint),
                      onTap: () => showInfoSheet(context, title: 'Cooking Guide for Beginners', icon: LucideIcons.bookOpen, items: beginnerGuide)),
                ]),
                const SizedBox(height: 20),

                // Only for admins (the server decides who they are)
                ValueListenableBuilder<bool>(
                  valueListenable: Cloud.isAdmin,
                  builder: (context, admin, _) => !admin
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: _Section(title: 'ADMIN', rows: [
                            _row(LucideIcons.shieldCheck, Brand.purple, 'Manage recipes', Icon(LucideIcons.chevronRight, size: 16, color: p.textFaint), onTap: () => openAdmin(context)),
                          ]),
                        ),
                ),

                Tap(
                  scale: 0.98,
                  onTap: widget.onLogout,
                  child: Glass(
                    radius: 22,
                    blur: 0,
                    elevation: 1,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(LucideIcons.logOut, size: 18, color: p.danger),
                      const SizedBox(width: 8),
                      Text('Sign Out', style: ts(15, weight: FontWeight.w600, color: p.danger)),
                    ]),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    ));
  }


  Widget _row(IconData icon, Color color, String label, Widget trailing, {VoidCallback? onTap}) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        Box(width: 30, height: 30, radius: 8, color: color, alignment: Alignment.center, child: Icon(icon, size: 17, color: Colors.white)),
        const SizedBox(width: 14),
        // One line, always: a long label shrinks a little to fit rather than wrapping mid-word
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(label, maxLines: 1, softWrap: false, style: ts(15)),
          ),
        ),
        const SizedBox(width: 10),
        trailing,
      ]),
    );
    return onTap == null ? row : Tap(scale: 0.98, label: label, onTap: onTap, child: row);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(title, style: ts(12.5, weight: FontWeight.w500, color: p.textSubtle, spacing: 0.3))),
      Glass(
        radius: 22,
        blur: 0,
        elevation: 1,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Padding(padding: const EdgeInsets.only(left: 58), child: Divider(height: 1, thickness: 0.6, color: p.divider)),
            row,
          ],
        ]),
      ),
    ]);
  }
}
