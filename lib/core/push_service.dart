import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'config.dart';

/// Registers this phone for push notifications.
/// If Firebase is not configured yet (no google-services.json) every call is
/// a silent no-op, so the app still works without push.
class PushService {
  static bool _ready = false;
  static String? _token;
  static StreamSubscription<String>? _refreshSub;

  static Future<void> init() async {
    try {
      if (!_ready) {
        await Firebase.initializeApp();
        _ready = true;
      }
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(); // Android 13+ asks the user here
      final token = await messaging.getToken();
      if (token != null) await _register(token);
      _refreshSub ??= messaging.onTokenRefresh.listen(_register);
    } catch (_) {
      // Push not set up, or permission denied. Ignore.
    }
  }

  static Future<void> _register(String token) async {
    try {
      _token = token;
      if (supabase.auth.currentUser == null) return;
      await supabase.rpc('register_device_token', params: {'p_token': token, 'p_platform': 'android'});
    } catch (_) {}
  }

  /// Call before signing out so the next person on this phone
  /// does not receive the previous user's notifications.
  static Future<void> unregister() async {
    final token = _token;
    if (token == null) return;
    try {
      await supabase.rpc('remove_device_token', params: {'p_token': token});
    } catch (_) {}
  }
}
