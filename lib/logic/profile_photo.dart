// The signed-in cook's profile photo: picked from the camera or gallery, framed in the photo
// editor, and kept on this device for that account as a 512px square PNG. The picked original is
// kept too, so the framing can be changed later. The framed photo is also backed up to the cloud
// (Supabase Storage) so it follows the account to other phones.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'auth.dart';
import 'cloud.dart';
import 'lang.dart';

abstract final class ProfilePhoto {
  /// Bumps whenever the photo changes, so avatars rebuild.
  static final changes = ValueNotifier<int>(0);

  /// Counts the cook's own changes on this phone (not photos coming down from the cloud), so a cloud
  /// sync that started earlier can tell it must not overwrite a photo picked while it was running.
  static int get edits => _edits;
  static int _edits = 0;

  static String get _key => 'kusinai-photo-${auth.user?.email ?? 'guest'}';
  static String get _originalKey => '$_key-original';
  static String get _pendingKey => '$_key-pending';

  /// A change made on this phone that the cloud doesn't have yet: 'upload' (a new photo) or
  /// 'remove'. Until it's sent, this phone's photo wins over the account's older one.
  static String? get pending => switch (Prefs.string(_pendingKey)) { '' || null => null, final p => p };

  /// The cloud has caught up with this phone's photo.
  static void markSynced() => Prefs.setString(_pendingKey, '');

  /// The saved (framed) photo for the signed-in account, or null.
  static File? get current => _file(_key);

  /// The photo as it was picked, before framing, or null.
  static File? get original => _file(_originalKey);

  static File? _file(String key) {
    final path = Prefs.string(key);
    if (path == null || path.isEmpty) return null;
    final f = File(path);
    return f.existsSync() ? f : null;
  }

  /// Opens the camera or gallery. Returns the picked photo's bytes, or null if the cook cancelled.
  static Future<Uint8List?> pick(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source, maxWidth: 2048, maxHeight: 2048, imageQuality: 92, preferredCameraDevice: CameraDevice.front);
    return picked?.readAsBytes();
  }

  /// Saves the framed [png] as the profile photo, and [original] (when it's a new pick) for re-framing.
  /// [fromCloud]: the account's photo coming down to this phone (nothing to send back up).
  static Future<void> save(Uint8List png, {Uint8List? original, bool fromCloud = false}) async {
    final dir = await getApplicationDocumentsDirectory();
    // New names each time so the old picture isn't served from the image cache
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/kusinai-profile-$stamp.png');
    await file.writeAsBytes(png, flush: true);
    _delete(current);
    Prefs.setString(_key, file.path);
    if (!fromCloud) {
      _edits++;
      Prefs.setString(_pendingKey, 'upload');
      Cloud.setPhoto(png);
    }

    if (original != null) {
      final orig = File('${dir.path}/kusinai-profile-original-$stamp');
      await orig.writeAsBytes(original, flush: true);
      _delete(ProfilePhoto.original);
      Prefs.setString(_originalKey, orig.path);
    }
    changes.value++;
  }

  static void remove() {
    _edits++;
    _delete(current);
    _delete(original);
    Prefs.setString(_key, '');
    Prefs.setString(_originalKey, '');
    Prefs.setString(_pendingKey, 'remove');
    Cloud.setPhoto(null);
    changes.value++;
  }

  static void _delete(File? f) {
    try {
      f?.deleteSync();
    } catch (_) {}
  }
}
