import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/glass.dart';
import '../logic/intents.dart';
import '../widgets/kusinai_avatar.dart';
import '../widgets/ui.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinish});

  final VoidCallback onFinish;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 2400), widget.onFinish);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Same backdrop, logo and type as the login screen, so one flows into the other
    return GlassBackdrop(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FadeIn(
                  scale: 0.85,
                  duration: const Duration(milliseconds: 600),
                  child: KusinAIAvatar(mood: AvatarMood.idle, viseme: ValueNotifier(Viseme.rest), level: ValueNotifier(0), size: 150),
                ),
                const SizedBox(height: 20),
                FadeIn(
                  delay: const Duration(milliseconds: 300),
                  offset: const Offset(0, 10),
                  child: Text('KusinAI', style: ts(40, weight: FontWeight.w700, spacing: -1.4, color: p.text)),
                ),
                const SizedBox(height: 6),
                FadeIn(
                  delay: const Duration(milliseconds: 500),
                  offset: const Offset(0, 8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40),
                    child: Text('Cook the Filipino classics step by step, with your AI kusinera.', textAlign: TextAlign.center, style: ts(15, color: p.textSubtle, height: 1.5)),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 56,
            left: 0,
            right: 0,
            child: FadeIn(
              delay: const Duration(milliseconds: 900),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Looping(
                        duration: const Duration(milliseconds: 1000),
                        reverse: true,
                        delay: Duration(milliseconds: i * 250),
                        builder: (context, t, child) => Opacity(opacity: 0.25 + 0.75 * t, child: child),
                        child: Box(width: 6, height: 6, radius: 3, color: p.primary),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
