import 'package:shared_preferences/shared_preferences.dart';

/// Small things remembered on this phone only.
class Prefs {
  static SharedPreferences? _p;

  static Future<void> load() async {
    try {
      _p = await SharedPreferences.getInstance();
    } catch (_) {
      // Not available: the app works without it.
    }
  }

  /// Picks the customer or rider start picture before the profile loads.
  static String? get lastRole => _p?.getString('last_role');
  static void setLastRole(String role) => _p?.setString('last_role', role);

  /// The "You are approved" page is shown once per rider on this phone.
  static bool approvalSeen(String uid) => _p?.getBool('approval_seen_$uid') ?? false;
  static void setApprovalSeen(String uid) => _p?.setBool('approval_seen_$uid', true);
}
