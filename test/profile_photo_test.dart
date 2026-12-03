// The profile photo: only a photo the cook picks is shown, never their Google account photo.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/auth.dart';
import 'package:kusinai/logic/lang.dart';
import 'package:kusinai/logic/profile_photo.dart';
import 'package:kusinai/theme.dart';
import 'package:kusinai/widgets/user_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Signed in with a Google account that has its own photo.
class _GoogleAuth implements AuthService {
  @override
  AppUser? get user => const AppUser(id: 'u1', email: 'juan@gmail.com', name: 'Juan', photoUrl: 'https://example.com/google.png', google: true, hasPassword: false);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('the Google photo is never shown; a picked photo is, and removing it goes back to the initial', (tester) async {
    final dir = Directory.systemTemp.createTempSync('kusinai_photo');
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs.load();
    final before = auth;
    auth = _GoogleAuth();
    addTearDown(() => auth = before);

    ImageProvider shown() => (tester.widget(find.byType(Image)) as Image).image;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: const Scaffold(body: UserAvatar(size: 80))));
    expect(find.byType(Image), findsNothing); // the initial, not the Google photo

    final png = File('assets/icon/app_icon.png').readAsBytesSync();
    final edits = ProfilePhoto.edits;
    await tester.runAsync(() => ProfilePhoto.save(png, original: png));
    await tester.pump();
    expect(shown(), isA<FileImage>()); // the picked photo
    expect(ProfilePhoto.pending, 'upload'); // waiting to go up to the cloud
    expect(ProfilePhoto.edits, edits + 1); // a cloud sync running now won't overwrite it

    // A photo coming down from the cloud isn't the cook's own change
    await tester.runAsync(() => ProfilePhoto.save(png, fromCloud: true));
    expect(ProfilePhoto.edits, edits + 1);

    ProfilePhoto.remove();
    await tester.pump();
    expect(find.byType(Image), findsNothing);
  });
}
