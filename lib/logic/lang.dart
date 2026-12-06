import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud.dart';

/// Conversation language: English, or Filipino (Tagalog / Taglish).
enum Lang { en, fil }

/// Small persistent settings, loaded once at startup so the rest of the app can read them synchronously.
class Prefs {
  Prefs._();

  static const _langKey = 'kusinai-lang';

  static SharedPreferences? _p;

  static Future<void> load() async {
    try {
      _p = await SharedPreferences.getInstance();
    } catch (e, st) {
      debugPrint('Phone storage unavailable: $e $st');
      _p = null; // storage unavailable — defaults are used
    }
  }

  /// KusinAI runs in English only. (The Filipino text is still in the code, unused.)
  static Lang get lang => Lang.en;
  static set lang(Lang value) {
    _p?.setString(_langKey, value.name);
    Cloud.pushSettings();
  }

  /// The phone voice the user picked for KusinAI in [lang] (null = choose automatically).
  static String? voiceName(Lang lang) => _p?.getString('kusinai-voice-${lang.name}');
  static void setVoiceName(Lang lang, String? name) {
    final key = 'kusinai-voice-${lang.name}';
    if (name == null) {
      _p?.remove(key);
    } else {
      _p?.setString(key, name);
    }
  }

  /// The Gemini Live voice the user picked (null = the default). Live voices speak every language.
  static String? get liveVoice => _p?.getString('kusinai-live-voice');
  static set liveVoice(String? name) => name == null ? _p?.remove('kusinai-live-voice') : _p?.setString('kusinai-live-voice', name);

  /// Timer alerts as phone notifications while the app is in the background.
  static bool get notifications => _p?.getBool('kusinai-notify') ?? true;
  static set notifications(bool value) {
    _p?.setBool('kusinai-notify', value);
    Cloud.pushSettings();
  }

  /// "Remember me" on the login screen: stay signed in between launches and fill in the email.
  static bool get rememberMe => _p?.getBool('kusinai-remember') ?? true;
  static set rememberMe(bool value) => _p?.setBool('kusinai-remember', value);
  static String get rememberedEmail => _p?.getString('kusinai-remember-email') ?? '';
  static set rememberedEmail(String value) => _p?.setString('kusinai-remember-email', value);

  /// Saved (hearted) recipe ids for the account with [email] on this phone.
  static List<String> savedRecipes(String email) => stringList('kusinai-saved-$email');
  static void setSavedRecipes(String email, List<String> ids) => setStringList('kusinai-saved-$email', ids);

  static List<String> stringList(String key) => _p?.getStringList(key) ?? const [];
  static void setStringList(String key, List<String> value) => _p?.setStringList(key, value);

  static String? string(String key) => _p?.getString(key);
  static void setString(String key, String value) => _p?.setString(key, value);
}
