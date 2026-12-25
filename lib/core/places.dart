import 'package:geocoding/geocoding.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// A point on the map with the words we show for it.
class Place {
  const Place(this.at, this.name, {this.detail = '', this.lastTrip});
  final LatLng at;
  final String name;
  final String detail;

  /// When the customer last went there, for places from past trips.
  final DateTime? lastTrip;
}

bool _isPlusCode(String s) =>
    RegExp(r'^[23456789CFGHJMPQRVWX]{4,}\+[23456789CFGHJMPQRVWX]*', caseSensitive: false).hasMatch(s);

/// A readable name from the phone's address lookup, or null.
Place? _describe(LatLng at, Placemark m) {
  final parts = <String>[];
  for (final p in [m.name, m.street, m.subLocality, m.locality, m.subAdministrativeArea]) {
    final s = (p ?? '').trim();
    if (s.isEmpty || _isPlusCode(s) || s.toLowerCase() == 'unnamed road' || RegExp(r'^\d+$').hasMatch(s)) continue;
    if (!parts.any((e) => e.toLowerCase().contains(s.toLowerCase()))) parts.add(s);
  }
  if (parts.isEmpty) return null;
  return Place(at, parts.first, detail: parts.skip(1).take(2).join(', '));
}

/// Name of a point. Address lookup is best effort and may return null.
Future<Place?> placeAt(LatLng at) async {
  try {
    final marks = await Geocoding().placemarkFromCoordinates(at.latitude, at.longitude);
    for (final m in marks) {
      final p = _describe(at, m);
      if (p != null) return p;
    }
  } catch (_) {}
  return null;
}

/// Looks a place up by name, close to the Volta Region first.
/// Throws only when the lookup itself fails (for example no network).
Future<List<Place>> searchPlaces(String text) async {
  final out = <Place>[];
  for (final query in ['$text, Volta Region, Ghana', '$text, Ghana']) {
    List<Location> found;
    try {
      found = await Geocoding().locationFromAddress(query);
    } on Exception catch (e) {
      if (e.toString().toLowerCase().contains('no result')) continue; // nothing with that name
      if ('$e'.contains('NOT_FOUND')) continue;
      rethrow;
    }
    for (final l in found.take(4)) {
      final at = LatLng(l.latitude, l.longitude);
      final p = await placeAt(at) ?? Place(at, text);
      if (!out.any((e) => e.name == p.name && e.detail == p.detail)) out.add(p);
    }
    if (out.isNotEmpty) break;
  }
  return out;
}
