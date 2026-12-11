import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:movezy_user_app/ApiUrls/api_urls.dart';
import 'package:movezy_user_app/Utils/PrefsManager/prefs_manager.dart';

/// How notifications alert on this phone. The customer / driver picks it in
/// Profile → Notification sound.
enum NotificationSoundMode { sound, vibrate, silent }

extension NotificationSoundModeApi on NotificationSoundMode {
  /// The value the backend stores (SOUND / VIBRATE / SILENT).
  String get apiValue => name.toUpperCase();
}

/// Stores the choice on the phone (read by the local notifications, including
/// from the background isolate) and on the server (which picks the matching
/// Android channel / iOS sound for pushes while the app is closed).
class NotificationSoundPrefs {
  NotificationSoundPrefs._();

  static const String _key = 'notification_sound_mode';
  static NotificationSoundMode? _cached;

  /// Last known value without touching disk; SOUND until loaded.
  static NotificationSoundMode get current =>
      _cached ?? NotificationSoundMode.sound;

  static NotificationSoundMode parse(String? value) {
    switch ((value ?? '').trim().toUpperCase()) {
      case 'VIBRATE':
        return NotificationSoundMode.vibrate;
      case 'SILENT':
        return NotificationSoundMode.silent;
      default:
        return NotificationSoundMode.sound;
    }
  }

  /// Reads the saved mode. reload() so another isolate's change is seen.
  static Future<NotificationSoundMode> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _cached = parse(prefs.getString(_key));
    } catch (_) {}
    return current;
  }

  static Future<void> saveLocal(NotificationSoundMode mode) async {
    _cached = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, mode.apiValue);
    } catch (_) {}
  }

  /// Android channel for [base] in [mode]. Must match the backend's
  /// CHANNEL_VARIANTS and the channels this app creates.
  static String channelFor(String base, NotificationSoundMode mode) {
    switch (mode) {
      case NotificationSoundMode.sound:
        return base;
      case NotificationSoundMode.vibrate:
        return '${base}_vibrate';
      case NotificationSoundMode.silent:
        return '${base}_silent';
    }
  }

  static Map<String, String> _headers(String auth) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $auth',
      };

  /// Saves on the phone and the server. Returns false if the server call
  /// failed (the phone keeps the new value either way).
  static Future<bool> save(NotificationSoundMode mode) async {
    await saveLocal(mode);
    final auth = Prefs.getString('token');
    if (auth.isEmpty) return false;
    try {
      final res = await http
          .put(
            Uri.parse(ApiUrls.notificationSettingsUrl),
            headers: _headers(auth),
            body: jsonEncode({'soundMode': mode.apiValue}),
          )
          .timeout(const Duration(seconds: 15));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// Takes the server's value (e.g. after a reinstall). Keeps the phone's
  /// value when the server can't be reached.
  static Future<NotificationSoundMode> pull() async {
    final auth = Prefs.getString('token');
    if (auth.isEmpty) return load();
    try {
      final res = await http
          .get(Uri.parse(ApiUrls.notificationSettingsUrl), headers: _headers(auth))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body);
        final value = body is Map && body['data'] is Map
            ? body['data']['soundMode']?.toString()
            : null;
        if (value != null && value.isNotEmpty) {
          await saveLocal(parse(value));
          return current;
        }
      }
    } catch (_) {}
    return load();
  }
}
