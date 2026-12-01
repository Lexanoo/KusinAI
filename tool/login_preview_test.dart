// ignore_for_file: use_build_context_synchronously
// Renders the login screen at phone, tall-phone and desktop sizes (build/login_<w>x<h>.png):
//   flutter test tool/login_preview_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/screens/login_screen.dart';
import 'package:kusinai/theme.dart';

Future<void> _loadFonts() async {
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
  final lucide = File('${Platform.environment['LOCALAPPDATA']}/Pub/Cache/hosted/pub.dev/lucide_icons_flutter-3.1.21/assets/lucide.ttf');
  if (lucide.existsSync()) {
    await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(Future.value(ByteData.sublistView(lucide.readAsBytesSync())))).load();
  }
}

void main() {
  setUpAll(_loadFonts);
  for (final size in const [Size(390, 844), Size(420, 860), Size(430, 1100), Size(1000, 760)]) {
    testWidgets('render login ${size.width.round()}x${size.height.round()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Palette.light), home: Scaffold(body: LoginScreen(onLogin: () {}))),
      ));
      final ctx = key.currentContext!;
      await tester.runAsync(() async {
        for (final f in Directory('assets/recipes').listSync().whereType<File>().where((f) => f.path.contains('dish-'))) {
          await precacheImage(FileImage(f), ctx);
          await precacheImage(AssetImage(f.path.replaceAll('\\', '/')), ctx);
        }
      });
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/login_${size.width.round()}x${size.height.round()}.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });
  }
}
