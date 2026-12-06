// Each cook's data in the cloud (Supabase), so it follows their account to any phone: profile,
// photo, settings, saved recipes, dishes cooked and the dish in progress. The phone keeps its own
// copy (Prefs) and works offline. Changes go up as they happen, and signing in brings the account's
// data down and merges it with what's on the phone. Sign-in stays on Firebase: Supabase trusts the
// Firebase token (see README → Cloud data, and supabase/migrations for the tables).
//
// On in every build (the project's URL and key are the defaults below), so a plain
// `flutter build apk` syncs.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:supabase/supabase.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_store.dart';
import 'appearance.dart';
import 'auth.dart';
import 'cooking_session.dart';
import 'kitchen_context.dart';
import 'lang.dart';
import 'profile_photo.dart';
import 'progress.dart';

// KusinAI's Supabase project. The publishable key is meant to ship inside the app: Row Level Security
// (supabase/migrations) is what protects each cook's data. --dart-define / env.json can override both.
const _url = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://bvpcyhrhbjxevlctnrpq.supabase.co');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: 'sb_publishable_mFFMf4Hu38EaVM3zVBaEUA_Ga5O2php');

abstract final class Cloud {
  static SupabaseClient? _client;

  /// The account whose data has come down; changes are only sent up for it.
  static String? _uid;

  /// Bumps after an account's data comes down, so screens re-read it.
  static final changes = ValueNotifier<int>(0);

  /// Automated tests (`flutter test`) never touch the real database.
  static final bool _underTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static bool get configured => _url.isNotEmpty && _anonKey.isNotEmpty && !_underTest;

  static SupabaseClient? get _db => configured ? _client ??= SupabaseClient(_url, _anonKey, accessToken: auth.idToken) : null;

  /// Brings the signed-in cook's data down and merges it with this phone's (call after sign-in and at
  /// launch). Remote settings and photo win; saved recipes and dishes cooked are combined. Never throws.
  static Future<void> sync() {
    final uid = auth.user?.id;
    final running = _syncing;
    // Already syncing this account (login + resume): wait for it instead of racing it
    if (running != null && _syncingUid == uid) return running;
    late final Future<void> next;
    next = (running ?? Future<void>.value()).then((_) {
      _syncingUid = uid;
      return _sync();
    }).whenComplete(() {
      if (identical(_syncing, next)) _syncing = _syncingUid = null;
    });
    _syncingUid = uid;
    return _syncing = next;
  }

  static Future<void>? _syncing;
  static String? _syncingUid;

  /// Tries the sync again later after it failed (offline at launch, a slow network...), so changes
  /// still reach the account during this session.
  static Timer? _retry;

  /// Call when the app comes back to the foreground: finishes a sync that failed earlier.
  static void syncIfNeeded() {
    if (_uid == null && auth.user != null && !needsEmailVerification(auth.user)) sync();
  }

  static Future<void> _sync() async {
    final db = _db;
    final user = auth.user;
    _uid = null;
    _retry?.cancel();
    if (!configured) {
      // The #1 reason "nothing reaches Supabase": the app was started without the keys
      debugPrint('Cloud sync is OFF: SUPABASE_URL / SUPABASE_ANON_KEY were not passed in. '
          'Run with --dart-define-from-file=env.json (see env.example.json).');
      return;
    }
    if (db == null || user == null) return;
    final uid = user.id;
    // A different account than the queued changes were made for: they're not this cook's
    _queue.removeWhere((q) => q.uid != uid);
    // The cook's photo changes so far; one made while this sync runs must not be overwritten
    final photoEdits = ProfilePhoto.edits;
    try {
      await db.from('profiles').upsert({'user_id': uid, 'email': user.email, 'display_name': user.name});
      // Changes made before this sync (saved, unsaved, dishes finished) go up first, so the
      // account's lists read below already include them
      await _flush(db, uid);
      final (profile, settings, saved, cooked, session) = await (
        db.from('profiles').select('photo_path').eq('user_id', uid).maybeSingle(),
        db.from('user_settings').select().eq('user_id', uid).maybeSingle(),
        db.from('saved_recipes').select('recipe_id').eq('user_id', uid).order('saved_at'),
        db.from('cooked_dishes').select('recipe_id, cooked_at').eq('user_id', uid),
        db.from('cooking_sessions').select().eq('user_id', uid).maybeSingle(),
      ).wait;
      if (auth.user?.id != uid) return; // signed out (or switched) meanwhile

      // Settings: the account's, or this phone's for a new account
      if (settings != null) {
        Prefs.lang = settings['lang'] == 'fil' ? Lang.fil : Lang.en;
        Prefs.notifications = settings['notifications'] as bool;
        KitchenContext.enabled = settings['weather'] as bool;
        setAppearance(ThemeMode.values.asNameMap()[settings['theme']] ?? ThemeMode.system);
      } else {
        await db.from('user_settings').upsert(_settingsRow(uid));
      }

      // Saved recipes: both lists together, sending up the ones only this phone had
      final local = Prefs.savedRecipes(user.email);
      final remote = [for (final r in saved) r['recipe_id'] as String];
      final upload = local.where((id) => !remote.contains(id)).toList();
      if (upload.isNotEmpty) await db.from('saved_recipes').upsert([for (final id in upload) {'user_id': uid, 'recipe_id': id}]);
      if (auth.user?.id != uid) return;
      // Re-read: a recipe saved or unsaved while this ran must not be undone. Only the account's
      // recipes this phone didn't know about are added.
      final localNow = Prefs.savedRecipes(user.email);
      Prefs.setSavedRecipes(user.email, [
        ...localNow,
        for (final id in remote)
          if (!local.contains(id) && !localNow.contains(id)) id,
      ]);

      // Dishes cooked: the same log on every phone
      String entry(String id, DateTime at) => '$id|${at.millisecondsSinceEpoch}';
      final remoteCooked = {for (final c in cooked) entry(c['recipe_id'] as String, DateTime.parse(c['cooked_at'] as String))};
      final localCooked = CookingProgress.entries;
      final newCooked = localCooked.where((e) => !remoteCooked.contains(entry(e.recipeId, e.at))).toList();
      if (newCooked.isNotEmpty) {
        await db.from('cooked_dishes').upsert(
          [for (final e in newCooked) {'user_id': uid, 'recipe_id': e.recipeId, 'cooked_at': e.at.toUtc().toIso8601String()}],
          onConflict: 'user_id,recipe_id,cooked_at',
          ignoreDuplicates: true,
        );
      }
      if (auth.user?.id != uid) return;
      // Re-read too: a dish finished while this ran keeps its badge
      CookingProgress.replaceAll({...remoteCooked, for (final e in CookingProgress.entries) entry(e.recipeId, e.at)}.toList());

      // The dish in progress: carry on with this phone's, or pick up the one from another phone
      final here = CookingSession.instance.snapshot();
      if (here != null && here.isNotEmpty) {
        await db.from('cooking_sessions').upsert(_sessionRow(uid, here)!);
      } else if (session != null) {
        CookingSession.instance.restore(jsonEncode({
          'id': session['recipe_id'],
          'step': session['step'],
          'done': session['done'],
          'tip': session['tip'],
          'timerEnd': switch (session['timer_end']) { final String t => DateTime.parse(t).millisecondsSinceEpoch, _ => null },
          'timerTotal': session['timer_total'],
        }));
      }

      // The photo on its own: a problem with it must never stop the rest of the sync (recipes, admin)
      await _syncPhoto(db, uid, profile?['photo_path'] as String?, photoEdits);

      if (auth.user?.id != uid) return;
      _uid = uid;
      // Changes made while this ran
      await _flush(db, uid);
      await loadRecipes();
      changes.value++;
    } catch (e) {
      debugPrint('Cloud sync failed (retrying in 30s): $e');
      // Screens show what's on the phone, which may have been merged in part
      changes.value++;
      _retry = Timer(const Duration(seconds: 30), () {
        if (auth.user?.id == uid) syncIfNeeded();
      });
    }
  }

  // Recipes: the published list, the cook's own AI recipes, and the admin's tools ------------------

  /// The signed-in cook is an admin. The server decides (public.admins) and enforces it on every
  /// change; the app only uses this to show the Admin page.
  static final isAdmin = ValueNotifier<bool>(false);

  static Recipe? _rowRecipe(Map<String, dynamic> row) {
    final data = row['data'];
    if (data is! Map || data.isEmpty) return null;
    final status = row['status'] as String;
    final r = Recipe.fromJson({...Map<String, dynamic>.from(data), 'id': row['id']});
    return status == 'official'
        ? r.copyWith(source: RecipeSource.official)
        : r.copyWith(source: RecipeSource.ai, review: status == 'pending' ? ReviewStatus.pending : ReviewStatus.private);
  }

  /// Downloads the published recipes (signed in or not), and the signed-in cook's AI recipes and admin
  /// status. Recipes only on this phone are sent up. Never throws.
  static Future<void> loadRecipes() async {
    final db = _db;
    if (db == null) return;
    try {
      final rows = await db.from('recipes').select('id, status, data').inFilter('status', ['official', 'hidden']);
      RecipeStore.setCloud(
        [for (final row in rows) if (row['status'] == 'official') ?_rowRecipe(row)],
        {for (final row in rows) if (row['status'] == 'hidden') row['id'] as String},
      );
      final uid = auth.user?.id;
      if (uid == null) {
        isAdmin.value = false;
        return;
      }
      final (mine, admin) = await (
        db.from('recipes').select('id, status, data').eq('owner_id', uid).inFilter('status', ['private', 'pending']),
        db.from('admins').select('user_id').eq('user_id', uid).maybeSingle(),
      ).wait;
      if (auth.user?.id != uid) return;
      isAdmin.value = admin != null;
      final fromCloud = [for (final row in mine) ?_rowRecipe(row)];
      final onlyHere = RecipeStore.mine.where((r) => !fromCloud.any((c) => c.id == r.id)).toList();
      if (onlyHere.isNotEmpty) await db.from('recipes').upsert([for (final r in onlyHere) _myRow(r)]);
      RecipeStore.setMine(fromCloud);
    } catch (e) {
      debugPrint('Loading recipes failed: $e');
    }
  }

  static Map<String, Object?> _myRow(Recipe r) => {'id': r.id, 'status': r.review.name, 'data': r.toJson()};

  /// Keeps (or updates) the cook's AI recipe in their account.
  static void saveMyRecipe(Recipe r) => _sendOrQueue((db, uid) => db.from('recipes').upsert(_myRow(r)));

  static void deleteMyRecipe(String id) => _sendOrQueue((db, uid) => db.from('recipes').delete().eq('id', id).eq('owner_id', uid));

  static SupabaseClient _adminDb() {
    final db = _db;
    if (db == null) throw const CloudError("The cloud isn't set up in this build (SUPABASE_URL / SUPABASE_ANON_KEY).");
    if (auth.user == null) throw const CloudError('Sign in first.');
    return db;
  }

  static Future<T> _admin<T>(Future<T> Function(SupabaseClient db) op) async {
    try {
      return await op(_adminDb());
    } on CloudError {
      rethrow;
    } on PostgrestException catch (e) {
      // Row Level Security turns away anyone who isn't in public.admins
      throw CloudError(e.code == '42501' ? "You're not an admin on the server." : e.message);
    } on StorageException catch (e) {
      throw CloudError(e.statusCode == '403' && !isAdmin.value ? "You're not an admin on the server." : e.message);
    } catch (e) {
      throw CloudError('$e');
    }
  }

  /// Admin: publishes a recipe for everyone (new, edited, or an approved AI recipe).
  static Future<void> publishRecipe(Recipe r) => _admin((db) async {
        final official = r.copyWith(source: RecipeSource.official);
        await db.from('recipes').upsert({'id': r.id, 'status': 'official', 'data': official.toJson()});
        RecipeStore.putOfficial(official);
      });

  /// Admin: takes a recipe off the app (a built-in one is hidden, a cloud one deleted).
  static Future<void> removeRecipe(Recipe r) => _admin((db) async {
        if (r.source == RecipeSource.builtIn || builtInRecipes.any((b) => b.id == r.id)) {
          await db.from('recipes').upsert({'id': r.id, 'status': 'hidden', 'data': <String, Object?>{}});
        } else {
          await db.from('recipes').delete().eq('id', r.id);
        }
        RecipeStore.removeOfficial(r.id);
      });

  /// Admin: puts a removed built-in recipe back.
  static Future<void> restoreRecipe(String id) => _admin((db) async {
        await db.from('recipes').delete().eq('id', id).eq('status', 'hidden');
        await loadRecipes();
      });

  /// Admin: AI recipes cooks sent for review, oldest first.
  static Future<List<Recipe>> pendingRecipes() => _admin((db) async {
        final rows = await db.from('recipes').select('id, status, data').eq('status', 'pending').order('updated_at');
        return [for (final row in rows) ?_rowRecipe(row)];
      });

  /// Admin: sends a pending AI recipe back to its cook (it stays theirs, privately).
  static Future<void> rejectRecipe(String id) => _admin((db) => db.from('recipes').update({'status': 'private'}).eq('id', id));

  /// Admin: uploads a recipe photo and returns its public URL.
  static Future<String> uploadRecipePhoto(String recipeId, Uint8List jpeg) => _admin((db) async {
        final path = 'recipes/$recipeId-${DateTime.now().millisecondsSinceEpoch}.jpg';
        await db.storage.from('recipe-photos').uploadBinary(path, jpeg, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true));
        return db.storage.from('recipe-photos').getPublicUrl(path);
      });

  // Changes sent up as they happen (quietly skipped offline, or before the account has synced) ----

  static void setSaved(String recipeId, bool saved) => _sendOrQueue((db, uid) => saved
      ? db.from('saved_recipes').upsert({'user_id': uid, 'recipe_id': recipeId})
      : db.from('saved_recipes').delete().eq('user_id', uid).eq('recipe_id', recipeId));

  static void addCooked(String recipeId, DateTime at) => _sendOrQueue((db, uid) => db.from('cooked_dishes').upsert(
        {'user_id': uid, 'recipe_id': recipeId, 'cooked_at': at.toUtc().toIso8601String()},
        onConflict: 'user_id,recipe_id,cooked_at',
        ignoreDuplicates: true,
      ));

  static void pushSettings() => _send((db, uid) => db.from('user_settings').upsert(_settingsRow(uid)));

  /// [saved] is the cooking session as CookingSession stores it ('' when it ended).
  static void pushSession(String saved) => _send((db, uid) => switch (_sessionRow(uid, saved)) {
        final row? => db.from('cooking_sessions').upsert(row),
        null => db.from('cooking_sessions').delete().eq('user_id', uid),
      });

  static void setPhoto(Uint8List? png) => _send((db, uid) async {
        await _sendPhoto(db, uid, png);
        ProfilePhoto.markSynced();
      });

  /// Profile photo: a change made on this phone that never reached the cloud goes up first (so the
  /// account's older photo can't overwrite it); otherwise the account's comes down, or this phone's
  /// goes up. [photoEdits] is the cook's photo changes when the sync started. Never throws: if it
  /// fails, the change stays pending and is tried again on the next sync.
  static Future<void> _syncPhoto(SupabaseClient db, String uid, String? photoPath, int photoEdits) async {
    try {
      if (ProfilePhoto.pending != null) {
        await _sendPendingPhoto(db, uid);
      } else if (photoPath != null && photoPath.isNotEmpty) {
        final Uint8List? png;
        try {
          png = await db.storage.from('avatars').download(photoPath);
        } on StorageException catch (e) {
          if (!_isMissing(e)) rethrow;
          // The account points at a photo that's no longer in storage: replace it with this phone's
          // photo, or clear it, so the next sync doesn't trip over it again
          debugPrint('Cloud photo $photoPath is missing; repairing the profile.');
          if (ProfilePhoto.current case final photo?) {
            await _uploadPhoto(db, uid, await photo.readAsBytes());
          } else {
            await db.from('profiles').update({'photo_path': null}).eq('user_id', uid);
          }
          ProfilePhoto.markSynced();
          return;
        }
        // Only if the cook didn't pick a new photo while this was downloading: theirs always wins
        if (auth.user?.id == uid && ProfilePhoto.edits == photoEdits) await ProfilePhoto.save(png, fromCloud: true);
      } else if (ProfilePhoto.current case final photo?) {
        await _uploadPhoto(db, uid, await photo.readAsBytes());
      }
      // A photo picked during this sync couldn't be sent yet (changes only go up after a sync), so
      // send it now; otherwise the cloud is up to date
      if (ProfilePhoto.edits != photoEdits && ProfilePhoto.pending != null) await _sendPendingPhoto(db, uid);
      ProfilePhoto.markSynced();
    } catch (e) {
      debugPrint('Profile photo sync failed (will retry next time): $e');
    }
  }

  /// Storage has no file at that path.
  static bool _isMissing(StorageException e) =>
      e.statusCode == '404' || e.message.contains('NoSuchKey') || e.message.contains('not_found') || e.message.contains('Object not found');

  /// Sends this phone's photo change that the cloud doesn't have yet (a new photo, or its removal).
  static Future<void> _sendPendingPhoto(SupabaseClient db, String uid) async {
    if (ProfilePhoto.pending == 'upload') {
      final photo = ProfilePhoto.current;
      if (photo == null) return; // nothing on this phone to send
      return _uploadPhoto(db, uid, await photo.readAsBytes());
    }
    return _sendPhoto(db, uid, null);
  }

  static Future<void> _sendPhoto(SupabaseClient db, String uid, Uint8List? png) async {
    if (png != null) return _uploadPhoto(db, uid, png);
    final old = await _savedPhotoPath(db, uid);
    await db.from('profiles').update({'photo_path': null}).eq('user_id', uid);
    await _removePhoto(db, old);
  }

  static void _send(Future<void> Function(SupabaseClient db, String uid) change) {
    final db = _db;
    final uid = _uid;
    if (db == null || uid == null || auth.user?.id != uid) return;
    change(db, uid).catchError((Object e) => debugPrint('Cloud update failed: $e'));
  }

  /// A change made before the account has synced (the app just opened, offline, or a sync that
  /// failed) and the account it belongs to.
  static final _queue = <({String uid, Future<void> Function(SupabaseClient db, String uid) change})>[];

  /// Like [_send], but a change made before the account has synced waits and goes up once it has,
  /// instead of being dropped. For changes the cook made themselves (saving a recipe, finishing a
  /// dish), which must never be lost; a failed one is tried again on the next sync.
  static void _sendOrQueue(Future<void> Function(SupabaseClient db, String uid) change) {
    final db = _db;
    final user = auth.user;
    if (db == null || user == null) return;
    if (_uid == user.id) {
      change(db, user.id).catchError((Object e) {
        debugPrint('Cloud update failed (will retry): $e');
        _queue.add((uid: user.id, change: change));
        _uid = null; // so the next resume or retry syncs and sends it
        _retry?.cancel();
        _retry = Timer(const Duration(seconds: 30), syncIfNeeded);
      });
    } else {
      _queue.add((uid: user.id, change: change));
    }
  }

  /// Sends the queued changes for [uid], in order. One that fails stays queued (and the rest after
  /// it), and the error goes to the sync.
  static Future<void> _flush(SupabaseClient db, String uid) async {
    while (_queue.isNotEmpty) {
      final next = _queue.first;
      if (next.uid == uid) await next.change(db, uid);
      _queue.remove(next);
    }
  }

  /// A new name for every photo (never overwritten in place), so other phones and the storage
  /// cache can't keep serving the old picture. The previous file is removed afterwards.
  static Future<void> _uploadPhoto(SupabaseClient db, String uid, Uint8List png) async {
    final old = await _savedPhotoPath(db, uid);
    final path = '$uid/avatar-${DateTime.now().millisecondsSinceEpoch}.png';
    await db.storage.from('avatars').uploadBinary(path, png, fileOptions: const FileOptions(contentType: 'image/png'));
    await db.from('profiles').update({'photo_path': path}).eq('user_id', uid);
    if (old != path) await _removePhoto(db, old);
  }

  static Future<String?> _savedPhotoPath(SupabaseClient db, String uid) async {
    final row = await db.from('profiles').select('photo_path').eq('user_id', uid).maybeSingle();
    return switch (row?['photo_path']) { final String p when p.isNotEmpty => p, _ => null };
  }

  /// Best effort: a leftover old file is harmless, so it never fails the change.
  static Future<void> _removePhoto(SupabaseClient db, String? path) async {
    if (path == null) return;
    try {
      await db.storage.from('avatars').remove([path]);
    } catch (e) {
      debugPrint('Removing the old profile photo failed: $e');
    }
  }

  static Map<String, Object?> _settingsRow(String uid) => {
        'user_id': uid,
        'lang': Prefs.lang.name,
        'theme': appearance.value.name,
        'notifications': Prefs.notifications,
        'weather': KitchenContext.enabled,
      };

  static Map<String, Object?>? _sessionRow(String uid, String saved) {
    if (saved.isEmpty) return null;
    final m = jsonDecode(saved) as Map<String, dynamic>;
    return {
      'user_id': uid,
      'recipe_id': m['id'],
      'step': m['step'],
      'done': m['done'],
      'tip': m['tip'] ?? 0,
      'timer_end': switch (m['timerEnd']) { final int ms => DateTime.fromMillisecondsSinceEpoch(ms).toUtc().toIso8601String(), _ => null },
      'timer_total': m['timerTotal'] ?? 0,
    };
  }
}

/// A cloud change that didn't go through, worth showing to the admin.
class CloudError implements Exception {
  const CloudError(this.message);
  final String message;
  @override
  String toString() => message;
}
