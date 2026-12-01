// Phone notifications for kitchen timers: when a timer finishes while KusinAI is in the background,
// the phone shows an alert. Controlled by Profile → Notifications.

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'lang.dart';

final _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;

/// Sets up notifications (call once at startup). Never throws.
Future<void> initNotifications() async {
  try {
    _ready = await _plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
            // Asked for when the cook turns notifications on (or starts a timer), not at launch
            iOS: DarwinInitializationSettings(requestAlertPermission: false, requestSoundPermission: false, requestBadgePermission: false),
            // Windows toast notifications need a fixed app id and GUID
            windows: WindowsInitializationSettings(appName: 'KusinAI', appUserModelId: 'com.kusinai.app', guid: '2b5cbb01-e701-4014-b618-304f262a881c'),
          ),
        ) ??
        false;
  } catch (_) {
    _ready = false;
  }
  // Coming back to the app clears an old "Timer's up" from the notification bar
  _resumeListener ??= AppLifecycleListener(onResume: clearTimerNotification);
}

AppLifecycleListener? _resumeListener;
const _timerNotificationId = 1;

/// Takes "Timer's up" off the notification bar (the cook is back, or a new timer started).
Future<void> clearTimerNotification() async {
  if (!_ready) return;
  try {
    await _plugin.cancel(id: _timerNotificationId);
  } catch (_) {}
}

/// Asks the phone for permission to notify (Android 13+, iPhone). True when allowed.
Future<bool> requestNotificationPermission() async {
  if (!_ready) return false;
  try {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, sound: true) ?? false;
  } catch (_) {}
  return false;
}

/// "Timer's up" on the phone — only when notifications are on and the app isn't on screen
/// (or, with [evenInForeground], when the cook is on a screen that can't say it out loud).
Future<void> notifyTimerDone(String? dish, Lang lang, {bool evenInForeground = false}) async {
  if (!_ready || !Prefs.notifications) return;
  if (!evenInForeground && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
  final fil = lang == Lang.fil;
  try {
    await _plugin.show(
      id: _timerNotificationId,
      title: fil ? '⏱️ Tapos na ang timer!' : "⏱️ Timer's up!",
      body: dish == null
          ? (fil ? "Silipin mo na 'yung niluluto mo." : 'Time to check your dish.')
          : (fil ? 'Silipin mo na ang $dish.' : 'Time to check your $dish.'),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'kusinai-timers',
          'Cooking timers',
          channelDescription: 'Alerts when a kitchen timer finishes',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.alarm,
          timeoutAfter: 120000, // gone by itself after 2 minutes
        ),
        iOS: DarwinNotificationDetails(presentSound: true),
        windows: WindowsNotificationDetails(),
      ),
    );
  } catch (_) {}
}
