// Light / dark mode: follow the phone, or always light, or always dark (Profile → Appearance).

import 'package:flutter/material.dart';

import 'cloud.dart';
import 'lang.dart';

/// The app's theme mode; MaterialApp rebuilds when it changes.
final appearance = ValueNotifier<ThemeMode>(ThemeMode.system);

/// Applies the saved choice (call after Prefs.load()).
void loadAppearance() => appearance.value = switch (Prefs.string('kusinai-theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

void setAppearance(ThemeMode mode) {
  appearance.value = mode;
  Prefs.setString('kusinai-theme', mode.name);
  Cloud.pushSettings();
}
