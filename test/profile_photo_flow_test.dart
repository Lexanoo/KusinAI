// The whole "change profile photo" flow on Profile for a Google account: avatar -> Choose from gallery
// -> Move and scale -> Save. The Google photo is never shown: the avatar goes from the initial to the new photo.
// ignore_for_file: depend_on_referenced_packages

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:kusinai/logic/auth.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/logic/profile_photo.dart';
import 'package:kusinai/screens/profile_screen.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/widgets/user_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePicker extends ImagePickerPlatform {
  _FakePicker(this.path);
  final String path;
  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async {
    return XFile(path);
  }
}

class _GoogleAuth implements AuthService {
  @override
  AppUser? get user => const AppUser(id: 'u1', email: 'juan@gmail.com', name: 'Juan', photoUrl: 'https://example.com/google.png', emailVerified: true, google: true, hasPassword: false);
  @override
  Future<bool> refreshVerified() async => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> _font() async {
  final loader = FontLoader('Poppins');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  setUpAll(_font);
  testWidgets('changing the photo on Profile shows the new photo, never the Google one', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('kusinai_flow');
    final picked = File('${dir.path}/picked.png')..writeAsBytesSync(File('assets/icon/app_icon.png').readAsBytesSync());
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => dir.path);
    m.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/image_picker'), (c) async {
      return picked.path;
    });
    ImagePickerPlatform.instance = _FakePicker(picked.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    auth = _GoogleAuth();

    await tester.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: Scaffold(body: ProfileScreen(onBack: () {}, onLogout: () {}, savedCount: 0))));
    await tester.pump(const Duration(seconds: 1));
    String avatar() => [for (final e in find.descendant(of: find.byType(UserAvatar).first, matching: find.byType(Image)).evaluate()) (e.widget as Image).image.runtimeType.toString()].join(',');
    expect(avatar(), ''); // just the initial, not the Google photo

    await tester.tap(find.byType(UserAvatar).first);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Choose from gallery'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Move and scale'), findsOneWidget);
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Move and scale'), findsNothing);
    expect(find.text('Profile photo updated'), findsOneWidget);
    expect(ProfilePhoto.current, isNotNull);
    expect(avatar(), 'FileImage'); // the new photo
    dir.deleteSync(recursive: true);
  });
}
