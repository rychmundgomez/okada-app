import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Trip estimate. The server works out the real fare with the same formula
/// from `fare_settings`; its number is the one that counts.
class TripEstimate {
  TripEstimate._(this.km, this.minutes);

  static const avgSpeedKmh = 25.0; // rough average for a motorbike in town
  static const roadFactor = 1.3; // straight line -> road distance
  static const maxKm = 100.0; // the server rejects longer trips

  factory TripEstimate.between(LatLng a, LatLng b) {
    final raw = roadKm(a, b);
    final km = raw < 0.1 ? 0.1 : double.parse(raw.toStringAsFixed(2));
    return TripEstimate._(km, double.parse((km / avgSpeedKmh * 60).clamp(1, 600).toStringAsFixed(1)));
  }

  final double km;
  final double minutes;

  bool get tooFar => km > maxKm;

  static double roadKm(LatLng a, LatLng b) =>
      Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude) / 1000 * roadFactor;

  static int minutesFor(double km) => (km / avgSpeedKmh * 60).ceil().clamp(1, 600);
}

/// The parts of a fare, from the `fare_settings` row.
class FareParts {
  FareParts._(this.base, this.perKm, this.perMin, this.minimum, this.km, this.minutes);

  static FareParts? of(Map<String, dynamic>? settings, num km, num minutes) {
    if (settings == null) return null;
    num? n(String k) => num.tryParse('${settings[k]}');
    final base = n('base_fare'), perKm = n('per_km'), perMin = n('per_min'), min = n('min_fare');
    if (base == null || perKm == null || perMin == null || min == null) return null;
    return FareParts._(base, perKm, perMin, min, km, minutes);
  }

  final num base, perKm, perMin, minimum, km, minutes;

  num get distancePart => perKm * km;
  num get timePart => perMin * minutes;
  num get _raw => base + distancePart + timePart;
  bool get isMinimum => _raw < minimum;
  double get total => double.parse((isMinimum ? minimum : _raw).toStringAsFixed(2));
}
