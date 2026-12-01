// What's happening around the cook right now: local weather (from the phone's approximate location)
// and the city name, used to suggest what to cook. Weather comes from Open-Meteo (free, no key);
// only coordinates rounded to ~1 km are sent. Turned off in Profile → Weather suggestions.

import 'dart:async';
import 'dart:convert';

import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import 'cloud.dart';
import 'lang.dart';
import 'platform.dart';

enum Sky { clear, cloudy, fog, rain, storm }

class Weather {
  const Weather({required this.tempC, required this.code, required this.isDay, this.city});

  final double tempC;

  /// WMO weather code from Open-Meteo.
  final int code;
  final bool isDay;
  final String? city;

  Sky get sky => switch (code) {
        0 || 1 => Sky.clear,
        2 || 3 => Sky.cloudy,
        45 || 48 => Sky.fog,
        >= 95 => Sky.storm,
        >= 51 && <= 67 || >= 80 && <= 82 => Sky.rain,
        _ => Sky.cloudy,
      };

  bool get wet => sky == Sky.rain || sky == Sky.storm;
  bool get cool => tempC < 24;
  bool get hot => tempC >= 31;

  /// "26°C and raining", "32°C and sunny" / "26°C at umuulan".
  String describe(Lang lang) {
    final t = '${tempC.round()}°C';
    final fil = lang == Lang.fil;
    final what = switch (sky) {
      Sky.clear => isDay ? (fil ? 'maaraw' : 'sunny') : (fil ? 'maaliwalas' : 'clear'),
      Sky.cloudy => fil ? 'maulap' : 'cloudy',
      Sky.fog => fil ? 'mahamog' : 'foggy',
      Sky.rain => fil ? 'umuulan' : 'raining',
      Sky.storm => fil ? 'may bagyo o kulog' : 'stormy',
    };
    return fil ? '$t at $what' : '$t and $what';
  }

  /// A small emoji for the weather chip.
  String get icon => switch (sky) {
        Sky.clear => isDay ? '☀️' : '🌙',
        Sky.cloudy => '⛅',
        Sky.fog => '🌫️',
        Sky.rain => '🌧️',
        Sky.storm => '⛈️',
      };
}

abstract final class KitchenContext {
  /// The most recent weather, if any (null until loaded, or when off/unavailable).
  static Weather? latest;
  static DateTime? _fetchedAt;
  static Future<Weather?>? _inFlight;

  static bool get enabled => Prefs.string('kusinai-weather') != 'off';
  static set enabled(bool on) {
    Prefs.setString('kusinai-weather', on ? 'on' : 'off');
    if (!on) latest = null;
    Cloud.pushSettings();
  }

  /// Loads (or reuses, for 30 minutes) the local weather. Never throws; null when unavailable.
  static Future<Weather?> load({Duration timeout = const Duration(seconds: 6)}) {
    if (!enabled) return Future.value(null);
    final fresh = _fetchedAt != null && DateTime.now().difference(_fetchedAt!) < const Duration(minutes: 30);
    if (fresh && latest != null) return Future.value(latest);
    return _inFlight ??= _fetch().timeout(timeout, onTimeout: () => latest).whenComplete(() => _inFlight = null);
  }

  static Future<Weather?> _fetch() async {
    try {
      final pos = await _position();
      if (pos == null) return latest;
      // ~1 km precision is plenty for weather, and keeps the exact location private
      final lat = (pos.latitude * 100).round() / 100;
      final lon = (pos.longitude * 100).round() / 100;
      final res = await http
          .get(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,weather_code,is_day&timezone=auto'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return latest;
      final current = (jsonDecode(res.body) as Map<String, dynamic>)['current'] as Map<String, dynamic>;
      latest = Weather(
        tempC: (current['temperature_2m'] as num).toDouble(),
        code: (current['weather_code'] as num).toInt(),
        isDay: current['is_day'] == 1,
        city: await _city(pos.latitude, pos.longitude),
      );
      _fetchedAt = DateTime.now();
      return latest;
    } catch (_) {
      return latest;
    }
  }

  static Future<Position?> _position() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever || permission == LocationPermission.unableToDetermine) return null;
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return last;
    } catch (_) {}
    return Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 8)));
  }

  /// City or town name from the phone's own geocoder (Android / iPhone only).
  static Future<String?> _city(double lat, double lon) async {
    if (!isPhone) return null;
    try {
      final places = await Geocoding().placemarkFromCoordinates(lat, lon).timeout(const Duration(seconds: 3));
      if (places.isEmpty) return null;
      final p = places.first;
      for (final name in [p.locality, p.subAdministrativeArea, p.administrativeArea]) {
        if (name != null && name.trim().isNotEmpty) return name.trim();
      }
    } catch (_) {}
    return null;
  }
}
