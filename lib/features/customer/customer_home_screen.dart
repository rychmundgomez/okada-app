import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/map_style.dart';
import '../../core/route_line.dart';

/// Customer: pick a destination, request a ride, follow it live, pay, rate.
class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({super.key});

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  // Fallback if location is denied: Ho, Volta Region.
  static const _ho = LatLng(6.6008, 0.4713);
  static const _avgSpeedKmh = 25.0; // rough average for a motorbike in town
  static const _roadFactor = 1.3; // straight line -> road distance

  GoogleMapController? _map;
  LatLng? _pickup;
  LatLng? _dropoff;
  String _pickupAddress = 'Current location';
  String _dropoffAddress = '';
  Map<String, dynamic>? _fares;
  List<({String address, LatLng pos})> _recent = [];

  // Live state
  Map<String, dynamic>? _ride; // most recent ride
  Map<String, dynamic>? _riderInfo;
  String? _riderInfoFor;
  LatLng? _riderPos;
  bool _paid = false;
  String? _payFor;
  final Set<String> _dismissed = {};

  StreamSubscription<List<Map<String, dynamic>>>? _rideSub;
  StreamSubscription<List<Map<String, dynamic>>>? _riderLocSub;
  StreamSubscription<List<Map<String, dynamic>>>? _paySub;
  Timer? _dispatchTimer;

  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _rideSub?.cancel();
    _riderLocSub?.cancel();
    _paySub?.cancel();
    _dispatchTimer?.cancel();
    _map?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final results = await Future.wait([_locate(), _loadFares()]);
      final pos = results[0] as LatLng;
      _fares = results[1] as Map<String, dynamic>?;
      _pickup = pos;
      _pickupAddress = await _addressFor(pos) ?? 'Current location';
      _recent = await _loadRecent();
    } catch (_) {
      _error = 'Could not load the map. Check your network and location settings.';
    }

    _rideSub = supabase
        .from('rides')
        .stream(primaryKey: ['id'])
        .eq('customer_id', supabase.auth.currentUser!.id)
        .order('created_at', ascending: false)
        .limit(1)
        .listen(_onRides, onError: (_) {});

    if (mounted) setState(() => _loading = false);
  }

  /// Last three different drop-offs of this customer, newest first.
  Future<List<({String address, LatLng pos})>> _loadRecent() async {
    try {
      final rows = await supabase
          .from('rides')
          .select('dropoff_address, dropoff_lat, dropoff_lng')
          .eq('customer_id', supabase.auth.currentUser!.id)
          .order('created_at', ascending: false)
          .limit(20);
      final out = <({String address, LatLng pos})>[];
      for (final r in rows) {
        final a = (r['dropoff_address'] as String?)?.trim() ?? '';
        final lat = double.tryParse('${r['dropoff_lat']}');
        final lng = double.tryParse('${r['dropoff_lng']}');
        if (a.isEmpty || lat == null || lng == null) continue;
        if (out.any((e) => e.address == a)) continue;
        out.add((address: a, pos: LatLng(lat, lng)));
        if (out.length == 3) break;
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<LatLng> _locate() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    final denied = permission == LocationPermission.denied || permission == LocationPermission.deniedForever;
    if (denied || !await Geolocator.isLocationServiceEnabled()) return _ho;
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    return LatLng(p.latitude, p.longitude);
  }

  Future<Map<String, dynamic>?> _loadFares() =>
      supabase.from('fare_settings').select().eq('id', 1).maybeSingle();

  Future<String?> _addressFor(LatLng p) async {
    try {
      final marks = await Geocoding().placemarkFromCoordinates(p.latitude, p.longitude);
      if (marks.isEmpty) return null;
      final m = marks.first;
      final parts = [m.street, m.subLocality, m.locality].where((e) => e != null && e.trim().isNotEmpty);
      return parts.isEmpty ? null : parts.join(', ');
    } catch (_) {
      return null; // geocoding is best effort
    }
  }

  // ------------------------------------------------------------ live updates

  void _onRides(List<Map<String, dynamic>> rows) {
    final ride = rows.isEmpty ? null : rows.first;
    if (!mounted) return;
    setState(() => _ride = ride);

    final status = ride?['status'] as String?;

    // While "requested", keep offering the ride to the next nearest rider.
    if (status == 'requested') {
      _dispatchTimer ??= Timer.periodic(const Duration(seconds: 6), (_) => _dispatch());
    } else {
      _dispatchTimer?.cancel();
      _dispatchTimer = null;
    }

    // Rider details + live position once a rider is assigned.
    final riderId = ride?['rider_id'] as String?;
    if (riderId == null) {
      _riderInfoFor = null;
      _riderInfo = null;
      _riderPos = null;
      _riderLocSub?.cancel();
    } else if (riderId != _riderInfoFor) {
      _riderInfoFor = riderId;
      _riderPos = null;
      _loadRiderInfo(riderId);
      _riderLocSub?.cancel();
      _riderLocSub = supabase
          .from('rider_locations')
          .stream(primaryKey: ['rider_id'])
          .eq('rider_id', riderId)
          .listen((rows) {
        if (rows.isEmpty || !mounted) return;
        final lat = double.tryParse('${rows.first['lat']}');
        final lng = double.tryParse('${rows.first['lng']}');
        if (lat != null && lng != null) setState(() => _riderPos = LatLng(lat, lng));
      }, onError: (_) {});
    }

    // Payment status for a finished ride.
    if (status == 'completed' && ride!['id'] != _payFor) {
      _payFor = ride['id'] as String;
      _paid = false;
      _paySub?.cancel();
      _paySub = supabase
          .from('payments')
          .stream(primaryKey: ['id'])
          .eq('ride_id', _payFor!)
          .listen((rows) {
        if (mounted) setState(() => _paid = rows.any((p) => p['status'] == 'paid'));
      }, onError: (_) {});
    }
  }

  Future<void> _loadRiderInfo(String riderId) async {
    try {
      final p = await supabase.from('profiles').select('full_name, phone').eq('id', riderId).maybeSingle();
      final r = await supabase
          .from('riders')
          .select('vehicle_make, vehicle_color, plate_number, rating_avg, rating_count')
          .eq('id', riderId)
          .maybeSingle();
      if (mounted) setState(() => _riderInfo = {...?p, ...?r});
    } catch (_) {}
  }

  Future<void> _dispatch() async {
    final ride = _ride;
    if (ride == null || ride['status'] != 'requested') return;
    try {
      await supabase.rpc('dispatch_next_rider', params: {'p_ride_id': ride['id']});
    } catch (_) {}
  }

  // ----------------------------------------------------------------- request

  Future<void> _setDropoff(LatLng p) async {
    setState(() {
      _dropoff = p;
      _dropoffAddress = 'Finding address...';
      _error = null;
    });
    _fitRoute();
    final address = await _addressFor(p);
    if (mounted && _dropoff == p) {
      setState(() => _dropoffAddress = address ?? 'Dropped pin');
    }
  }

  void _fitRoute() {
    final a = _pickup, b = _dropoff, m = _map;
    if (a == null || b == null || m == null) return;
    final bounds = LatLngBounds(
      southwest: LatLng(a.latitude < b.latitude ? a.latitude : b.latitude, a.longitude < b.longitude ? a.longitude : b.longitude),
      northeast: LatLng(a.latitude > b.latitude ? a.latitude : b.latitude, a.longitude > b.longitude ? a.longitude : b.longitude),
    );
    m.animateCamera(CameraUpdate.newLatLngBounds(bounds, 90)).catchError((_) {});
  }

  void _recenter() {
    final p = _pickup;
    if (p != null) _map?.animateCamera(CameraUpdate.newLatLngZoom(p, 15));
  }

  double? get _distanceKm {
    if (_pickup == null || _dropoff == null) return null;
    final meters = Geolocator.distanceBetween(
        _pickup!.latitude, _pickup!.longitude, _dropoff!.latitude, _dropoff!.longitude);
    final km = meters / 1000 * _roadFactor;
    return km < 0.1 ? 0.1 : double.parse(km.toStringAsFixed(2));
  }

  double? get _durationMin {
    final km = _distanceKm;
    if (km == null) return null;
    return double.parse((km / _avgSpeedKmh * 60).clamp(1, 600).toStringAsFixed(1));
  }

  /// Same formula the server uses; the server's number is the one that counts.
  double? get _fare {
    final km = _distanceKm, min = _durationMin, f = _fares;
    if (km == null || min == null || f == null) return null;
    num n(String k) => num.parse('${f[k]}');
    final raw = n('base_fare') + n('per_km') * km + n('per_min') * min;
    final fare = raw < n('min_fare') ? n('min_fare') : raw;
    return double.parse(fare.toStringAsFixed(2));
  }

  Future<void> _requestRide() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ride = await supabase.rpc('request_ride', params: {
        'p_pickup_lat': _pickup!.latitude,
        'p_pickup_lng': _pickup!.longitude,
        'p_pickup_address': _pickupAddress,
        'p_dropoff_lat': _dropoff!.latitude,
        'p_dropoff_lng': _dropoff!.longitude,
        'p_dropoff_address': _dropoffAddress,
        'p_distance_km': _distanceKm,
        'p_duration_min': _durationMin,
      });
      final id = (ride as Map)['id'];
      await supabase.rpc('dispatch_next_rider', params: {'p_ride_id': id});
    } catch (e) {
      _error = e.toString().contains('Invalid trip')
          ? 'That trip is too far. Rides are limited to 100 km.'
          : e.toString().contains('active ride')
          ? 'You already have an active ride.'
          : e.toString().contains('suspended')
              ? 'Your account is suspended. Contact support.'
              : 'Could not request a ride. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancelRide() async {
    setState(() => _busy = true);
    try {
      await supabase.rpc('update_ride_status', params: {
        'p_ride_id': _ride!['id'],
        'p_new_status': 'cancelled',
        'p_cancel_reason': 'Cancelled by customer',
      });
    } catch (_) {
      _error = 'Could not cancel. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _dismiss(Map<String, dynamic> ride) {
    setState(() {
      _dismissed.add(ride['id'] as String);
      _dropoff = null;
      _error = null;
    });
  }

  Future<void> _call(String phone) async {
    try {
      await launchUrl(Uri(scheme: 'tel', path: phone));
    } catch (_) {}
  }

  // ------------------------------------------------------------------- build

  /// Is there a ride the screen should show instead of the request panel?
  bool _showable(Map<String, dynamic>? ride) {
    if (ride == null) return false;
    final s = ride['status'] as String;
    if (activeRideStatuses.contains(s)) return true;
    if (_dismissed.contains(ride['id'])) return false;
    final within = s == 'completed' ? const Duration(hours: 12) : const Duration(minutes: 3);
    return isRecent(ride['updated_at'] as String?, within);
  }

  LatLng? _coord(Map<String, dynamic> ride, String prefix) {
    final lat = double.tryParse('${ride['${prefix}_lat']}');
    final lng = double.tryParse('${ride['${prefix}_lng']}');
    return lat == null || lng == null ? null : LatLng(lat, lng);
  }

  Set<Marker> _markers() {
    final ride = _ride;
    final markers = <Marker>{};
    if (_showable(ride) && activeRideStatuses.contains(ride!['status'])) {
      final pickup = _coord(ride, 'pickup');
      final drop = _coord(ride, 'dropoff');
      if (pickup != null) {
        markers.add(Marker(
          markerId: const MarkerId('pickup'),
          position: pickup,
          infoWindow: const InfoWindow(title: 'Pickup'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ));
      }
      if (drop != null) {
        markers.add(Marker(
          markerId: const MarkerId('dropoff'),
          position: drop,
          infoWindow: const InfoWindow(title: 'Drop-off'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        ));
      }
      if (_riderPos != null) {
        markers.add(Marker(
          markerId: const MarkerId('rider'),
          position: _riderPos!,
          infoWindow: const InfoWindow(title: 'Your rider'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        ));
      }
    } else if (_dropoff != null) {
      markers.add(Marker(
        markerId: const MarkerId('dropoff'),
        position: _dropoff!,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
      ));
    }
    return markers;
  }

  Set<Polyline> _lines() {
    final ride = _ride;
    LatLng? a, b;
    if (_showable(ride) && activeRideStatuses.contains(ride!['status'])) {
      a = _coord(ride, 'pickup');
      b = _coord(ride, 'dropoff');
    } else {
      a = _pickup;
      b = _dropoff;
    }
    if (a == null || b == null) return {};
    return {
      Polyline(
        polylineId: const PolylineId('route'),
        points: [a, b],
        color: OkadaColors.terracotta,
        width: 4,
        patterns: [PatternItem.dash(18), PatternItem.gap(10)],
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SheetPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
              Skeleton(width: 140, height: 24),
              SizedBox(height: 16),
              Skeleton(height: 52, radius: 20),
              SizedBox(height: 12),
              Skeleton(height: 52, radius: 20),
            ]),
          ),
        ),
      );
    }
    final start = _pickup ?? _ho;
    final showRide = _showable(_ride);
    return Scaffold(
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: start, zoom: 15),
            myLocationEnabled: _pickup != null,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            style: kOkadaMapStyle,
            onMapCreated: (c) => _map = c,
            onTap: showRide ? null : _setDropoff,
            markers: _markers(),
            polylines: _lines(),
          ),
          if (!showRide && _dropoff != null)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: RoundButton(
                  icon: Icons.arrow_back,
                  label: 'Change destination',
                  onPressed: () => setState(() {
                    _dropoff = null;
                    _error = null;
                  }),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: RoundButton(icon: Icons.my_location, label: 'Centre on my location', onPressed: _recenter),
                  ),
                ),
                SheetPanel(child: _panel(context, showRide)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorLine(ThemeData theme) {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
        const SizedBox(width: 8),
        Expanded(child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
      ]),
    );
  }

  Widget _panel(BuildContext context, bool showRide) {
    final theme = Theme.of(context);
    if (showRide) return _ridePanel(theme, _ride!);
    return _dropoff == null ? _whereTo(theme) : _confirm(theme);
  }

  Widget _whereTo(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Where to?', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Row(children: [
          const Icon(Icons.touch_app_outlined, size: 18, color: OkadaColors.inkSoft),
          const SizedBox(width: 8),
          Text('Tap the map to drop a pin.', style: theme.textTheme.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
        ]),
        if (_recent.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final r in _recent)
            InfoRow(
              icon: Icons.history,
              title: r.address,
              onTap: () {
                _map?.animateCamera(CameraUpdate.newLatLngZoom(r.pos, 15));
                _setDropoff(r.pos);
              },
            ),
        ],
        _errorLine(theme),
      ],
    );
  }

  Widget _confirm(ThemeData theme) {
    final km = _distanceKm!, fare = _fare;
    final tooFar = km > 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Confirm your trip', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 14),
        RouteRows(pickup: _pickupAddress, dropoff: _dropoffAddress),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: OkadaColors.sand,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: OkadaColors.moss, width: 1.5),
          ),
          child: Row(children: [
            const Icon(Icons.two_wheeler, size: 30, color: OkadaColors.moss),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('OKADA Bike', style: theme.textTheme.titleMedium),
                Text('${km.toStringAsFixed(1)} km · about ${_durationMin!.round()} min',
                    style: theme.textTheme.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
              ]),
            ),
            Text(fare == null ? '' : cedi(fare),
                style: theme.textTheme.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
        const SizedBox(height: 6),
        const InfoRow(
          icon: Icons.payments_outlined,
          title: 'Cash or Mobile Money',
          subtitle: 'Pay your rider at the end of the trip',
        ),
        if (tooFar)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text('That trip is too far. Rides are limited to 100 km.',
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            ]),
          ),
        _errorLine(theme),
        FilledButton(
          onPressed: _busy || tooFar ? null : _requestRide,
          child: _busy
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(fare == null ? 'Request ride' : 'Request ride · ${cedi(fare)}'),
        ),
      ],
    );
  }

  /// Minutes for the rider to reach the pickup, from the live position.
  int? _etaMinutes(Map<String, dynamic> ride) {
    final pos = _riderPos, pickup = _coord(ride, 'pickup');
    if (pos == null || pickup == null) return null;
    final km = Geolocator.distanceBetween(pos.latitude, pos.longitude, pickup.latitude, pickup.longitude) /
        1000 *
        _roadFactor;
    return (km / _avgSpeedKmh * 60).ceil().clamp(1, 99);
  }

  Widget _ridePanel(ThemeData theme, Map<String, dynamic> ride) {
    final status = ride['status'] as String;
    final children = <Widget>[];
    final fare = ride['fare_final'] ?? ride['fare_estimate'];

    Widget route() => RouteRows(
          pickup: '${ride['pickup_address'] ?? 'Pin on map'}',
          dropoff: '${ride['dropoff_address'] ?? 'Pin on map'}',
        );

    Widget fareRow() => InfoRow(
          icon: Icons.payments_outlined,
          title: 'Cash or Mobile Money',
          value: cedi(fare),
        );

    switch (status) {
      case 'requested':
        children.addAll([
          Row(children: [
            const LiveDot(),
            const SizedBox(width: 10),
            Text('Looking for a rider', style: theme.textTheme.headlineSmall),
          ]),
          const SizedBox(height: 14),
          TripStepper(status: status),
          const SizedBox(height: 8),
          route(),
          const SizedBox(height: 6),
          fareRow(),
          _errorLine(theme),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: _busy ? null : _cancelRide, child: const Text('Cancel ride')),
        ]);
      case 'assigned' || 'arriving' || 'in_progress':
        final eta = status == 'in_progress' ? null : _etaMinutes(ride);
        final title = switch (status) {
          'in_progress' => 'Trip in progress',
          _ => eta == null ? 'Your rider is on the way' : 'Arriving in $eta min',
        };
        children.addAll([
          Text(title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 14),
          _riderCard(),
          const SizedBox(height: 10),
          TripStepper(status: status),
          const SizedBox(height: 8),
          route(),
          const SizedBox(height: 6),
          fareRow(),
          _errorLine(theme),
          if (status != 'in_progress') ...[
            const SizedBox(height: 6),
            OutlinedButton(onPressed: _busy ? null : _cancelRide, child: const Text('Cancel ride')),
          ],
        ]);
      case 'completed':
        final riderId = ride['rider_id'] as String?;
        children.addAll([
          Row(children: [
            Expanded(child: Text('Trip complete', style: theme.textTheme.headlineSmall)),
            _paid
                ? const StatusPill(label: 'Paid', color: OkadaColors.moss, icon: Icons.check_circle_outline)
                : const StatusPill(label: 'Payment due', color: OkadaColors.ochre, icon: Icons.schedule),
          ]),
          const SizedBox(height: 8),
          Text(cedi(fare),
              style: theme.textTheme.displaySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          if (!_paid)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Pay your rider in cash or Mobile Money.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
            ),
          const Divider(height: 28),
          if (riderId != null)
            RatePanel(
              key: ValueKey(ride['id']),
              rideId: ride['id'] as String,
              rateeId: riderId,
              title: 'Rate your rider',
              onDone: () => _dismiss(ride),
            )
          else
            FilledButton(onPressed: () => _dismiss(ride), child: const Text('Done')),
        ]);
      case 'cancelled':
        children.addAll([
          Text('Ride cancelled', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 14),
          FilledButton(onPressed: () => _dismiss(ride), child: const Text('OK')),
        ]);
      default: // no_rider_found
        children.addAll([
          Text('No rider nearby', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text('Try again in a few minutes.',
              style: theme.textTheme.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
          const SizedBox(height: 14),
          FilledButton(onPressed: () => _dismiss(ride), child: const Text('OK')),
        ]);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _riderCard() {
    final info = _riderInfo;
    if (info == null) {
      return const Row(children: [
        Skeleton(width: 52, height: 52, radius: 26),
        SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(width: 140, height: 14),
            SizedBox(height: 8),
            Skeleton(width: 100, height: 12),
          ]),
        ),
      ]);
    }
    final t = Theme.of(context).textTheme;
    final count = int.tryParse('${info['rating_count']}') ?? 0;
    final rating = count == 0 ? 'New rider' : '★ ${info['rating_avg']} · $count rides';
    final phone = info['phone'] as String?;
    final name = '${info['full_name'] ?? 'Your rider'}';
    final plate = '${info['plate_number'] ?? ''}';
    return Row(children: [
      Avatar(name: name, size: 52),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(rating, style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
          Text('${info['vehicle_color'] ?? ''} ${info['vehicle_make'] ?? ''}'.trim(),
              style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
        ]),
      ),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (plate.isNotEmpty) PlateChip(plate),
        if (phone != null) ...[
          const SizedBox(height: 8),
          RoundButton(icon: Icons.call, label: 'Call rider', onPressed: () => _call(phone)),
        ],
      ]),
    ]);
  }
}
