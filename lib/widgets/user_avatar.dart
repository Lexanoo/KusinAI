// The cook's avatar (their uploaded photo, else their Google photo, else their initial), and the
// sheet for changing it.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../logic/auth.dart';
import '../logic/platform.dart';
import '../logic/profile_photo.dart';
import '../theme.dart';
import 'bottom_nav.dart';
import 'photo_editor.dart';
import 'ui.dart';

/// Always a perfect circle: the photo fills it edge to edge and the border is drawn on top.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.size, this.borderWidth = 2});

  final double size;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ValueListenableBuilder<int>(
      valueListenable: ProfilePhoto.changes,
      builder: (context, _, _) {
        final user = auth.user;
        final file = ProfilePhoto.current;
        final name = user?.displayName ?? 'K';
        final initial = Center(child: Text(name.trim().isEmpty ? 'K' : name.trim()[0].toUpperCase(), style: ts(size * 0.4, weight: FontWeight.w600, color: p.primaryText)));
        final Widget image = file != null
            ? Image.file(file, fit: BoxFit.cover, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => initial)
            : user?.photoUrl != null
                ? Image.network(user!.photoUrl!, fit: BoxFit.cover, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => initial)
                : initial;
        return SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.glassBorder, width: borderWidth)),
            child: ClipOval(child: ColoredBox(color: p.primarySoft, child: SizedBox.expand(child: image))),
          ),
        );
      },
    );
  }
}

/// A message that floats above the bottom navigation bar (a plain SnackBar would hide under it).
void _tell(BuildContext context, ScaffoldMessengerState? messenger, String text) => messenger?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(16, 0, 16, bottomNavHeight + MediaQuery.paddingOf(context).bottom + 8),
      content: Text(text),
    ));

/// Frames [bytes] in the photo editor and saves the result; [original] is kept for re-framing.
Future<void> _frameAndSave(BuildContext context, Uint8List bytes, {required bool isNew}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final framed = await editProfilePhoto(context, bytes);
  if (framed == null || !context.mounted) return;
  try {
    await ProfilePhoto.save(framed, original: isNew ? bytes : null);
  } catch (e) {
    debugPrint('Saving the profile photo failed: $e');
    if (context.mounted) _tell(context, messenger, "Couldn't save your photo on this phone ($e).");
    return;
  }
  if (context.mounted) _tell(context, messenger, 'Profile photo updated');
}

/// Take a photo / choose one / remove it.
Future<void> showPhotoOptions(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (sheet) {
        final p = sheet.palette;
        Future<void> pick(ImageSource source) async {
          Navigator.of(sheet).pop();
          final messenger = ScaffoldMessenger.maybeOf(context);
          final Uint8List? bytes;
          try {
            bytes = await ProfilePhoto.pick(source);
          } catch (e) {
            debugPrint('Picking a profile photo failed: $e');
            if (context.mounted) _tell(context, messenger, "Couldn't open that photo. Try another one.");
            return;
          }
          if (bytes != null && context.mounted) await _frameAndSave(context, bytes, isNew: true);
        }

        Future<void> adjust() async {
          Navigator.of(sheet).pop();
          final messenger = ScaffoldMessenger.maybeOf(context);
          try {
            // Re-frame from the original when there is one (photos saved before the editor have none)
            final bytes = await (ProfilePhoto.original ?? ProfilePhoto.current)!.readAsBytes();
            if (context.mounted) await _frameAndSave(context, bytes, isNew: ProfilePhoto.original == null);
          } catch (e) {
            debugPrint('Re-framing the profile photo failed: $e');
            if (context.mounted) _tell(context, messenger, "Couldn't open that photo. Try choosing it again.");
          }
        }

        Widget option(IconData icon, String label, VoidCallback onTap, {Color? color}) => Tap(
              scale: 0.98,
              label: label,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(children: [
                  Box(width: 40, height: 40, radius: 14, color: (color ?? p.primary).withValues(alpha: 0.12), alignment: Alignment.center, child: Icon(icon, size: 19, color: color ?? p.primaryText)),
                  const SizedBox(width: 14),
                  Text(label, style: ts(15, weight: FontWeight.w500, color: color ?? p.text)),
                ]),
              ),
            );

        return Container(
          decoration: BoxDecoration(color: p.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
          padding: EdgeInsets.fromLTRB(22, 10, 22, 16 + MediaQuery.paddingOf(sheet).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Box(width: 40, height: 4, radius: 2, color: p.border)),
            const SizedBox(height: 16),
            Row(children: [
              const UserAvatar(size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Profile photo', style: ts(17, weight: FontWeight.w600)),
                  Text(auth.user?.google ?? false ? 'Shown instead of your Google photo' : 'Saved to your account', style: ts(12, color: p.textSubtle)),
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            if (ProfilePhoto.current != null) option(LucideIcons.crop, 'Adjust photo', adjust),
            if (isPhone) option(LucideIcons.camera, 'Take a photo', () => pick(ImageSource.camera)),
            option(LucideIcons.image, isPhone ? 'Choose from gallery' : 'Choose a photo', () => pick(ImageSource.gallery)),
            if (ProfilePhoto.current != null)
              option(LucideIcons.trash2, 'Remove photo', () {
                Navigator.of(sheet).pop();
                ProfilePhoto.remove();
              }, color: p.danger),
          ]),
        );
      },
    );
