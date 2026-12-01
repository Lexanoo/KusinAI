// Typing on Sign In and Register: the keyboard opening must not rebuild the form, or the field being
// typed in loses focus (the keyboard closes and nothing can be typed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/screens/login_screen.dart';
import 'package:kusinai/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont() async {
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
}

/// Like the app shell: the screen ends above the keyboard.
Widget _app() => MaterialApp(
      theme: buildTheme(Palette.light),
      home: Builder(
        builder: (context) => Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(children: [
            Positioned.fill(bottom: MediaQuery.viewInsetsOf(context).bottom, child: LoginScreen(onLogin: () {})),
          ]),
        ),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(_loadFont);

  for (final size in const [Size(360, 640), Size(390, 844)]) {
    testWidgets('typing in every field keeps focus when the keyboard opens (${size.width.round()}x${size.height.round()})', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await Prefs.load();
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app());
      await _settle(tester);

      Future<void> typeInto(int field, String text) async {
        await tester.tap(find.byType(TextField).at(field));
        await tester.pump();
        // The keyboard slides up (about 40% of the screen)
        tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.4 * 3);
        await _settle(tester);
        final editable = tester.widget<EditableText>(find.byType(EditableText).at(field));
        expect(editable.focusNode.hasFocus, isTrue, reason: 'field $field lost focus when the keyboard opened');
        // ...and it's scrolled into view above the keyboard
        final box = tester.getRect(find.byType(EditableText).at(field));
        expect(box.bottom, lessThanOrEqualTo(size.height * 0.6 + 1), reason: 'field $field is hidden behind the keyboard');
        expect(box.top, greaterThanOrEqualTo(0), reason: 'field $field is scrolled off the top');
        await tester.enterText(find.byType(TextField).at(field), text);
        await _settle(tester);
        expect(find.text(text), findsOneWidget);
        // Keyboard closes again
        tester.view.resetViewInsets();
        await _settle(tester);
        expect(find.text(text), findsOneWidget, reason: 'the typed text must survive the keyboard closing');
      }

      // Sign In: email, password
      await typeInto(0, 'maria@example.com');
      await typeInto(1, 'secret123');

      // Register: name, email, password
      await tester.tap(find.text('Register').first);
      await _settle(tester);
      await typeInto(0, 'Maria Santos');
      await typeInto(2, 'secret456');
      expect(tester.takeException(), isNull);
    });
  }
}
