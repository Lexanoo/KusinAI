// Renders the 3D plate at a few tilts (build/plates.png) for a visual check:
//   flutter test tool/plate_preview_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_data.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/widgets/glass.dart';

void main() {
  testWidgets('render plates', (tester) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    // Every dish, flat (the first row also shows a few tilts)
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Palette.light),
      home: RepaintBoundary(
        key: key,
        child: GlassBackdrop(
          child: Wrap(spacing: 24, runSpacing: 28, alignment: WrapAlignment.center, children: [
            for (final r in recipes)
              SizedBox(width: 160, child: Column(mainAxisSize: MainAxisSize.min, children: [Plate(image: r.image, size: 130, lift: 0.4), const SizedBox(height: 14), Text(r.name, style: const TextStyle(fontSize: 12, color: Colors.black))])),
          ]),
        ),
      ),
    ));
    final ctx = key.currentContext!;
    await tester.runAsync(() async {
      for (final r in recipes) {
        await precacheImage(AssetImage(r.image), ctx);
      }
    });
    // Let the photos fade in (they show a skeleton while loading)
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/plates.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
