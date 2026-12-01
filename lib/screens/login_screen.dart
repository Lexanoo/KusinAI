import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../logic/auth.dart';
import '../logic/intents.dart';
import '../logic/lang.dart';
import '../theme.dart';
import '../widgets/glass.dart';
import '../widgets/kusinai_avatar.dart';
import '../widgets/ui.dart';

// KusinAI's avatar at rest, as the app's logo
final _restingMouth = ValueNotifier(Viseme.rest);
final _quiet = ValueNotifier(0.0);

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onLogin});

  final VoidCallback onLogin;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isLogin = true;
  final _name = TextEditingController();
  final _email = TextEditingController(text: Prefs.rememberMe ? Prefs.rememberedEmail : '');
  final _password = TextEditingController();

  /// Stay signed in next time and remember the email.
  bool _remember = Prefs.rememberMe;

  /// Which button is working: 'email', 'google' or 'reset'.
  String? _busy;
  String? _error;
  String? _info;

  /// Signed up (or in) with an email that isn't verified yet: the "Verify your email" step.
  bool _verify = needsEmailVerification(auth.user);

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(String which, Future<bool> Function() action) async {
    if (_busy != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = which;
      _error = null;
      _info = null;
    });
    try {
      var signedIn = await action();
      // An unverified email can't come in yet: it could be an address that doesn't exist
      if (signedIn && needsEmailVerification(auth.user)) {
        signedIn = false;
        if (mounted) setState(() => _verify = true);
      }
      if (signedIn) {
        // Lets the phone's password manager offer to save the sign-in
        TextInput.finishAutofillContext();
        Prefs.rememberMe = _remember;
        Prefs.rememberedEmail = _remember ? (auth.user?.email ?? _email.text.trim()) : '';
      }
      if (signedIn && mounted) widget.onLogin();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Something went wrong. Try again.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _submit() => _run('email', () async {
        if (_isLogin) {
          await auth.signInWithEmail(_email.text, _password.text);
        } else {
          await auth.register(_name.text, _email.text, _password.text);
        }
        return true;
      });

  void _google() => _run('google', () async => await auth.signInWithGoogle() != null);

  /// "I've verified": in once Firebase says the email is confirmed.
  void _checkVerified() => _run('verify', () async {
        if (await auth.refreshVerified()) return true;
        if (mounted) {
          setState(() => _error = 'Not verified yet. Open the link in the email from KusinAI (check Spam too), then tap again.');
        }
        return false;
      });

  void _resend() => _run('resend', () async {
        await auth.resendVerification();
        if (mounted) setState(() => _info = 'We sent a new link to ${auth.user?.email ?? 'your email'}.');
        return false;
      });

  /// Wrong address, or want another account: back to Sign In / Register.
  Future<void> _differentEmail() async {
    await auth.signOut();
    if (mounted) {
      setState(() {
        _verify = false;
        _error = null;
        _info = null;
        _password.clear();
      });
    }
  }

  void _forgot() => _run('reset', () async {
        await auth.sendPasswordReset(_email.text);
        if (mounted) setState(() => _info = 'We sent a password reset link to ${_email.text.trim()}.');
        return false;
      });

  Widget _spinner(Color color) => SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: color));

  @override
  Widget build(BuildContext context) {
    // The status and navigation bars (viewPadding stays the same while the keyboard is up)
    final pad = MediaQuery.viewPaddingOf(context);
    final p = context.palette;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // One screen, no scrolling: everything is sized to fit a phone, and on very short phones it's
    // scaled down a little rather than pushed off screen.
    //
    // The layout never changes when the keyboard opens: it stays sized for the whole screen and
    // only becomes scrollable, so the field being typed in scrolls into view above the keyboard.
    // (Swapping to a different layout would rebuild the text fields, dropping the focus and closing
    // the keyboard straight away.)
    return GlassBackdrop(
      child: LayoutBuilder(builder: (context, box) {
        final screenHeight = box.maxHeight + keyboard;
        final tight = screenHeight < 700;
        return SingleChildScrollView(
          physics: keyboard > 0 ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
          child: SizedBox(
            width: box.maxWidth,
            height: screenHeight,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: min(box.maxWidth, 440.0),
                  child: Padding(
                    padding: EdgeInsets.only(top: pad.top + 8, bottom: pad.bottom + 12),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [_hero(p, tight), _verify ? _verifyCard(p, tight) : _card(p, tight)]),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  /// KusinAI, her name and the one-line pitch.
  Widget _hero(Palette p, bool tight) => Padding(
        padding: EdgeInsets.only(bottom: tight ? 14 : 20),
        child: Column(children: [
          FadeIn(
            scale: 0.8,
            duration: const Duration(milliseconds: 600),
            child: KusinAIAvatar(mood: AvatarMood.idle, viseme: _restingMouth, level: _quiet, size: tight ? 76 : 96),
          ),
          SizedBox(height: tight ? 6 : 10),
          Text('KusinAI', style: ts(24, weight: FontWeight.w700, spacing: -0.6)),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text('Your hands-free Filipino cooking buddy.', textAlign: TextAlign.center, style: ts(13, color: p.textSubtle, height: 1.4)),
          ),
        ]),
      );

  /// After signing up with email: confirm the address before coming in.
  Widget _verifyCard(Palette p, bool tight) {
    final gap = tight ? 10.0 : 14.0;
    final email = auth.user?.email ?? _email.text.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Glass(
        radius: 24,
        elevation: 3,
        padding: EdgeInsets.all(tight ? 16 : 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Icon(LucideIcons.mailCheck, size: 36, color: p.primaryText),
          SizedBox(height: gap),
          Text('Verify your email', textAlign: TextAlign.center, style: ts(18, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'We sent a link to $email. Open it to confirm the address is yours, then come back and tap the button below.',
            textAlign: TextAlign.center,
            style: ts(13, color: p.textMuted, height: 1.45),
          ),
          SizedBox(height: gap),
          if (_error != null || _info != null)
            Padding(
              padding: EdgeInsets.only(bottom: gap),
              child: Box(
                radius: 12,
                color: _error != null ? p.dangerSoft : p.successSoft,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(_error ?? _info!, style: ts(12, color: _error != null ? p.danger : p.success, height: 1.4)),
              ),
            ),
          Tap(
            scale: 0.97,
            label: "I've verified my email",
            onTap: _checkVerified,
            child: Box(
              gradient: brandGradient,
              radius: 14,
              height: 48,
              alignment: Alignment.center,
              child: _busy == 'verify' ? _spinner(Colors.white) : Text("I've verified my email", style: ts(16, weight: FontWeight.w600, color: Colors.white)),
            ),
          ),
          SizedBox(height: gap),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            TextButton(
              onPressed: _resend,
              child: Text(_busy == 'resend' ? 'Sending…' : 'Resend email', style: ts(13, weight: FontWeight.w600, color: p.primaryText)),
            ),
            TextButton(
              onPressed: _differentEmail,
              child: Text('Use a different email', style: ts(13, weight: FontWeight.w600, color: p.textMuted)),
            ),
          ]),
        ]),
      ),
    );
  }

  /// The Sign In / Register card.
  Widget _card(Palette p, bool tight) {
    final gap = tight ? 10.0 : 14.0;
    return FadeIn(
      offset: const Offset(0, 80),
      delay: const Duration(milliseconds: 200),
      duration: const Duration(milliseconds: 500),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Glass(
          radius: 24,
          elevation: 3,
          padding: EdgeInsets.all(tight ? 16 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Box(
                color: p.surfaceAlt,
                radius: 14,
                padding: const EdgeInsets.all(4),
                child: Row(children: [
                  for (final login in [true, false])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: _isLogin == login,
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _isLogin = login;
                            _error = null;
                            _info = null;
                          }),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(gradient: _isLogin == login ? brandGradient : null, borderRadius: BorderRadius.circular(11)),
                            alignment: Alignment.center,
                            child: Text(login ? 'Sign In' : 'Register', style: ts(14, weight: FontWeight.w600, color: _isLogin == login ? Colors.white : p.textSubtle)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
              SizedBox(height: gap + 4),
              AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!_isLogin) FadeIn(offset: const Offset(0, -8), child: _Field(label: 'Full Name', hint: 'Jay Bar', controller: _name, capitalize: true, autofill: AutofillHints.name, gap: gap)),
                  _Field(label: 'Email', hint: 'JayBar@gmail.com', controller: _email, keyboard: TextInputType.emailAddress, autofill: AutofillHints.email, gap: gap),
                  _Field(
                    label: 'Password',
                    hint: '••••••••',
                    controller: _password,
                    secure: true,
                    onSubmitted: _submit,
                    autofill: _isLogin ? AutofillHints.password : AutofillHints.newPassword,
                    below: _isLogin ? null : _PasswordStrength(controller: _password),
                    gap: gap,
                  ),
                ]),
              ),
              Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: Row(children: [
                  // Remember me: a checkbox and its label, one tap target
                  Tap(
                    scale: 0.97,
                    label: 'Remember me',
                    onTap: () => setState(() => _remember = !_remember),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          gradient: _remember ? brandGradient : null,
                          borderRadius: BorderRadius.circular(5),
                          border: _remember ? null : Border.all(color: p.textSubtle, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: _remember ? const Icon(LucideIcons.check, size: 12, color: Colors.white) : null,
                      ),
                      const SizedBox(width: 8),
                      Text('Remember me', style: ts(13, color: p.textMuted)),
                    ]),
                  ),
                  const Spacer(),
                  if (_isLogin)
                    GestureDetector(
                      onTap: _forgot,
                      child: Text(_busy == 'reset' ? 'Sending…' : 'Forgot password?', style: ts(13, weight: FontWeight.w600, color: p.primaryText)),
                    ),
                ]),
              ),
              if (_error != null || _info != null)
                Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: Box(
                    radius: 12,
                    color: _error != null ? p.dangerSoft : p.successSoft,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(_error != null ? LucideIcons.circleAlert : LucideIcons.mailCheck, size: 16, color: _error != null ? p.danger : p.success),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_error ?? _info!, style: ts(12, color: _error != null ? p.danger : p.success, height: 1.4))),
                    ]),
                  ),
                ),
              Tap(
                scale: 0.97,
                onTap: _submit,
                child: Box(
                  gradient: brandGradient,
                  radius: 14,
                  height: 48,
                  alignment: Alignment.center,
                  child: _busy == 'email' ? _spinner(Colors.white) : Text(_isLogin ? 'Sign In' : 'Create Account', style: ts(16, weight: FontWeight.w600, color: Colors.white)),
                ),
              ),
              SizedBox(height: gap),
              Row(children: [
                Expanded(child: Divider(color: p.border)),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: ts(12, color: p.textSubtle))),
                Expanded(child: Divider(color: p.border)),
              ]),
              SizedBox(height: gap),
              Tap(
                scale: 0.97,
                onTap: _google,
                child: Box(
                  radius: 14,
                  height: 48,
                  color: p.surface,
                  border: Border.all(color: p.border, width: 1.5),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _busy == 'google' ? _spinner(p.primary) : const _GoogleLogo(),
                    const SizedBox(width: 10),
                    Text('Continue with Google', style: ts(14, weight: FontWeight.w600, color: p.textMuted)),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Google's four-colour "G".
class _GoogleLogo extends StatelessWidget {
  const _GoogleLogo();

  @override
  Widget build(BuildContext context) => const SizedBox(width: 20, height: 20, child: CustomPaint(painter: _GoogleLogoPainter()));
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.2;
    final rect = Rect.fromCircle(center: Offset(s / 2, s / 2), radius: (s - stroke) / 2);
    Paint p(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = 3.14159265 / 180;
    canvas.drawArc(rect, -40 * deg, -100 * deg, false, p(const Color(0xFFEA4335))); // red, top
    canvas.drawArc(rect, -140 * deg, -90 * deg, false, p(const Color(0xFFFBBC05))); // yellow, left
    canvas.drawArc(rect, -230 * deg, -95 * deg, false, p(const Color(0xFF34A853))); // green, bottom
    canvas.drawArc(rect, 35 * deg, -35 * deg, false, p(const Color(0xFF4285F4))); // blue, right
    canvas.drawRect(Rect.fromLTWH(s / 2, s / 2 - stroke / 2, s / 2, stroke), Paint()..color = const Color(0xFF4285F4)); // the bar
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Field extends StatefulWidget {
  const _Field({required this.label, required this.hint, required this.controller, this.secure = false, this.keyboard, this.capitalize = false, this.onSubmitted, this.autofill, this.below, this.gap = 14});

  final TextEditingController controller;
  final VoidCallback? onSubmitted;
  final String label;
  final String hint;
  final bool secure;
  final bool capitalize;
  final TextInputType? keyboard;

  /// What the phone's password manager may fill in here.
  final String? autofill;

  /// Shown under the box (the password strength meter).
  final Widget? below;

  /// Space below the field.
  final double gap;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: 1.5));
    return Padding(
      padding: EdgeInsets.only(bottom: widget.gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.label, style: ts(13, weight: FontWeight.w500, color: p.textMuted)),
          const SizedBox(height: 4),
          TextField(
            controller: widget.controller,
            onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
            obscureText: widget.secure && !_show,
            keyboardType: widget.keyboard,
            autofillHints: widget.autofill == null ? null : [widget.autofill!],
            enableSuggestions: !widget.secure,
            textCapitalization: widget.capitalize ? TextCapitalization.words : TextCapitalization.none,
            autocorrect: false,
            style: ts(14, color: p.text),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: ts(14, color: p.textSubtle),
              filled: true,
              fillColor: p.surfaceAlt,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              enabledBorder: border(p.border),
              focusedBorder: border(p.primary),
              suffixIcon: widget.secure
                  ? IconButton(
                      onPressed: () => setState(() => _show = !_show),
                      icon: Icon(_show ? LucideIcons.eyeOff : LucideIcons.eye, size: 18, color: p.textSubtle),
                    )
                  : null,
            ),
          ),
          if (widget.below != null) ...[const SizedBox(height: 8), widget.below!],
        ],
      ),
    );
  }
}

/// Four bars that fill and colour as a new password gets stronger, with what it still needs.
class _PasswordStrength extends StatelessWidget {
  const _PasswordStrength({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final pw = value.text;
        final score = passwordStrength(pw);
        final problem = passwordProblem(pw);
        final (color, word) = switch (score) {
          0 || 1 => (p.danger, 'Weak'),
          2 => (p.accentText, 'Good'),
          _ => (p.success, 'Strong'),
        };
        return Semantics(
          liveRegion: true,
          label: pw.isEmpty ? null : 'Password strength: $word',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 5,
                    decoration: BoxDecoration(color: pw.isNotEmpty && i < max(score, 1) ? color : p.border, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 6),
            Text(
              pw.isEmpty ? 'At least 8 characters, with letters and numbers.' : problem ?? '$word password.',
              style: ts(12, color: pw.isEmpty ? p.textSubtle : color, weight: FontWeight.w500),
            ),
          ]),
        );
      },
    );
  }
}
