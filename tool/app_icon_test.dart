// Renders the KusinAI avatar into the app icon images in assets/icon/.
// Run it after changing the avatar, then regenerate the launcher icons:
//   flutter test tool/app_icon_test.dart
//   dart run flutter_launcher_icons

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/intents.dart';
import 'package:kusinai/widgets/kusinai_avatar.dart';

const _px = 1024.0;

/// Warm cream behind her, so the orange bandana and apron stand out.
const _bgColors = [Color(0xFFFFFBF5), Color(0xFFFFE9CC), Color(0xFFFFD199)];

/// [scale] is how much of the image the avatar fills (over 1 crops in close); [dy] nudges her down;
/// [background] false leaves it transparent.
Widget _icon({required double scale, required bool background, double dy = 0}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Container(
    width: _px,
    height: _px,
    decoration: background
        ? const BoxDecoration(
            gradient: RadialGradient(center: Alignment(0, -0.2), radius: 0.9, colors: _bgColors, stops: [0, 0.6, 1]),
          )
        : null,
    child: ClipRect(
      child: OverflowBox(
        minWidth: 0,
        minHeight: 0,
        maxWidth: _px * scale,
        maxHeight: _px * scale,
        child: Transform.translate(
          offset: Offset(0, dy),
          child: KusinAIAvatar(mood: AvatarMood.idle, viseme: ValueNotifier(Viseme.rest), level: ValueNotifier(0), size: _px * scale),
        ),
      ),
    ),
  ),
);

Future<void> _save(WidgetTester tester, Widget widget, String path) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Center(
      child: RepaintBoundary(key: key, child: widget),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('render app icon', (tester) async {
    tester.view.physicalSize = const Size(_px, _px);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Full square icon (iPhone, older Android launchers)
    await _save(tester, _icon(scale: 1.0, background: true, dy: 50), 'assets/icon/app_icon.png');
    // Android adaptive icon foreground (flutter_launcher_icons insets it 16% into the launcher's safe zone)
    await _save(tester, _icon(scale: 1.0, background: false, dy: 50), 'assets/icon/app_icon_foreground.png');
  });
}
