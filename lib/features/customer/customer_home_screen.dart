import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';
import '../history/ride_history_screen.dart';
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
    final address = await _addressFor(p);
    if (mounted && _dropoff == p) {
      setState(() => _dropoffAddress = address ?? 'Dropped pin');
    }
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

  Set<Marker> _markers() {
    final ride = _ride;
    final markers = <Marker>{};
    if (_showable(ride) && activeRideStatuses.contains(ride!['status'])) {
      final pLat = double.tryParse('${ride['pickup_lat']}');
      final pLng = double.tryParse('${ride['pickup_lng']}');
      final dLat = double.tryParse('${ride['dropoff_lat']}');
      final dLng = double.tryParse('${ride['dropoff_lng']}');
      if (pLat != null && pLng != null) {
        markers.add(Marker(
          markerId: const MarkerId('pickup'),
          position: LatLng(pLat, pLng),
          infoWindow: const InfoWindow(title: 'Pickup'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ));
      }
      if (dLat != null && dLng != null) {
        markers.add(Marker(
          markerId: const MarkerId('dropoff'),
          position: LatLng(dLat, dLng),
          infoWindow: const InfoWindow(title: 'Drop-off'),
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
      markers.add(Marker(markerId: const MarkerId('dropoff'), position: _dropoff!));
    }
    return markers;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final start = _pickup ?? _ho;
    final showRide = _showable(_ride);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Request a ride'),
        actions: [
          IconButton(
            tooltip: 'My rides',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RideHistoryScreen(asRider: false)),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: start, zoom: 15),
            myLocationEnabled: _pickup != null,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: false,
            style: kOkadaMapStyle,
            onMapCreated: (c) => _map = c,
            onTap: showRide ? null : _setDropoff,
            markers: _markers(),
          ),
          Align(alignment: Alignment.bottomCenter, child: _panel(context, showRide)),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, bool showRide) {
    final theme = Theme.of(context);
    final Widget content;

    if (showRide) {
      content = _ridePanel(theme, _ride!);
    } else if (_dropoff == null) {
      content = const Text('Tap the map to choose where you are going.');
    } else {
      final km = _distanceKm!, fare = _fare;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('From: $_pickupAddress'),
          Text('To: $_dropoffAddress'),
          const SizedBox(height: 8),
          Text(
            '${km.toStringAsFixed(1)} km · about ${_durationMin!.round()} min'
            '${fare == null ? '' : ' · ${cedi(fare)}'}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          const Text('Pay your rider in cash or Mobile Money at the end of the trip.'),
          const SizedBox(height: 12),
          if (km > 100)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('That trip is too far. Rides are limited to 100 km.',
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          FilledButton(
            onPressed: _busy || km > 100 ? null : _requestRide,
            child: _busy
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Request ride'),
          ),
        ],
      );
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.65),
        child: Card(
          margin: const EdgeInsets.all(12),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ridePanel(ThemeData theme, Map<String, dynamic> ride) {
    final status = ride['status'] as String;
    final children = <Widget>[];

    switch (status) {
      case 'requested':
        children.addAll([
          Row(children: [
            const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Text('Looking for a rider...', style: theme.textTheme.titleMedium),
          ]),
          const SizedBox(height: 12),
          TripStepper(status: status),
          const SizedBox(height: 8),
          Text('To: ${ride['dropoff_address'] ?? ''}'),
          Text('Fare: ${cedi(ride['fare_estimate'])}'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null : _cancelRide, child: const Text('Cancel ride')),
        ]);
      case 'assigned' || 'arriving' || 'in_progress':
        final title = switch (status) {
          'assigned' => 'A rider accepted your ride',
          'arriving' => 'Your rider is on the way',
          _ => 'Trip in progress',
        };
        children.addAll([
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          TripStepper(status: status),
          _riderCard(),
          Text('To: ${ride['dropoff_address'] ?? ''}'),
          Text('Fare: ${cedi(ride['fare_estimate'])}'),
          const SizedBox(height: 12),
          if (status != 'in_progress')
            OutlinedButton(onPressed: _busy ? null : _cancelRide, child: const Text('Cancel ride')),
        ]);
      case 'completed':
        final riderId = ride['rider_id'] as String?;
        children.addAll([
          Text('Trip complete', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Fare: ${cedi(ride['fare_final'] ?? ride['fare_estimate'])}'),
          Text(_paid
              ? 'Paid ✓'
              : 'Please pay your rider ${cedi(ride['fare_final'] ?? ride['fare_estimate'])} in cash or Mobile Money.'),
          const Divider(height: 24),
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
          Text('Ride cancelled', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => _dismiss(ride), child: const Text('OK')),
        ]);
      default: // no_rider_found
        children.addAll([
          Text('No rider available nearby', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Please try again in a few minutes.'),
          const SizedBox(height: 12),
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
    if (info == null) return const SizedBox(height: 8);
    final count = int.tryParse('${info['rating_count']}') ?? 0;
    final rating = count == 0 ? 'New rider' : '★ ${info['rating_avg']} ($count)';
    final phone = info['phone'] as String?;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const CircleAvatar(child: Icon(Icons.two_wheeler)),
      title: Text(info['full_name'] ?? 'Your rider'),
      subtitle: Text('${info['vehicle_make'] ?? ''} · ${info['vehicle_color'] ?? ''} · ${info['plate_number'] ?? ''}\n$rating'),
      isThreeLine: true,
      trailing: phone == null ? null : IconButton(icon: const Icon(Icons.call), onPressed: () => _call(phone)),
    );
  }
}
