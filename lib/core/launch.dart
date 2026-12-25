import 'package:url_launcher/url_launcher.dart';

import 'format.dart';

Future<bool> _open(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

Future<bool> callPhone(String? phone) => _open(Uri(scheme: 'tel', path: phoneDial(phone)));
Future<bool> messagePhone(String? phone) => _open(Uri(scheme: 'sms', path: phoneDial(phone)));

/// 112 is Ghana's free emergency number for police, fire and ambulance.
Future<bool> call112() => _open(Uri(scheme: 'tel', path: '112'));

/// Opens the phone's map app for directions.
Future<bool> navigateTo(double lat, double lng) => _open(Uri.parse('geo:$lat,$lng?q=$lat,$lng'));
