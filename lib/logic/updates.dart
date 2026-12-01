// "Update available": the Android app is installed from the KusinAI website (not the Play Store),
// so at launch it reads the site's version.json and offers the newer APK when there is one.
//
// Turned on by UPDATE_URL in env.json (the website's address, e.g. https://you.github.io/kusinai).
// Without it, no check is made.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';

const _siteUrl = String.fromEnvironment('UPDATE_URL');

/// The build they tapped "Later" on, so the same update isn't offered every launch.
const _skippedKey = 'kusinai-update-skipped-build';

/// Checks the website for a newer build and offers it. Never throws; quiet when offline.
Future<void> checkForUpdate(BuildContext context) async {
  if (_siteUrl.isEmpty || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final base = _siteUrl.endsWith('/') ? _siteUrl : '$_siteUrl/';
    // The timestamp skips any cached copy, so a release shows up right away
    final res = await http
        .get(Uri.parse('${base}version.json?t=${DateTime.now().millisecondsSinceEpoch}'))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return;
    final info = jsonDecode(res.body) as Map<String, dynamic>;
    final latestBuild = (info['build'] as num).toInt();

    final installed = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    if (latestBuild <= installed) return;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getInt(_skippedKey) == latestBuild) return;

    final version = info['version'] as String? ?? '';
    final notes = info['notes'] as String? ?? '';
    final apk = Uri.parse(base).resolve(info['apk'] as String? ?? 'downloads/KusinAI.apk');
    if (!context.mounted) return;

    final download = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: context.palette.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Update available', style: ts(18, weight: FontWeight.w800)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('KusinAI $version is ready to download.', style: ts(14, color: context.palette.textMuted, height: 1.4)),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(notes, style: ts(13, color: context.palette.textSubtle, height: 1.4)),
          ],
          const SizedBox(height: 10),
          Text('After it downloads, open the file and tap Update. Your recipes and settings stay.',
              style: ts(12, color: context.palette.textSubtle, height: 1.4)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text('Later', style: ts(14, color: context.palette.textMuted))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Download update', style: ts(14, weight: FontWeight.w700, color: context.palette.primaryText)),
          ),
        ],
      ),
    );

    if (download == true) {
      await launchUrl(apk, mode: LaunchMode.externalApplication);
    } else {
      await prefs.setInt(_skippedKey, latestBuild);
    }
  } catch (_) {
    // Offline, site down or a malformed version.json: try again next launch
  }
}
