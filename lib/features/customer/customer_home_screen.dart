import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/config.dart';
import '../../core/fare.dart';
import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/okada_map.dart';
import '../../core/places.dart';
import '../../core/ui.dart';
import '../safety/safety_screen.dart';
import 'check_rider_screen.dart';
import 'pay_and_rate.dart';
import 'search_screen.dart';

/// Customer: pick a destination, request a ride, follow it live, pay, rate.
class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({super.key, this.onFullScreen, this.standalone = false});

  /// Tells the app shell to hide the bottom tabs while booking or riding.
  final ValueChanged<bool>? onFullScreen;

  /// Opened on its own page (a rider booking a ride), so it needs a way back.
  final bool standalone;

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  Place _pickup = const Place(kHo, 'Ho');
  Place? _dropoff;
  bool _located = false;
  bool _locationOff = false;
  Map<String, dynamic>? _fares;
  List<Place> _recent = [];

  // Live state
  Map<String, dynamic>? _ride; // most recent ride
  Map<String, dynamic>? _riderInfo;
  String? _riderInfoFor;
  LatLng? _riderPos;
  bool _paid = false;
  String? _payFor;
  final Set<String> _dismissed = {};
  final Set<String> _rateNow = {}; // rides the customer rates before the payment is confirmed

  // The rider who has the request now (only known while this screen is open).
  String? _offerFor;
  int _offerCount = 0;
  DateTime? _offerEnds;
  int _offerSeconds = 20;

  StreamSubscription<List<Map<String, dynamic>>>? _rideSub;
  StreamSubscription<List<Map<String, dynamic>>>? _riderLocSub;
  StreamSubscription<List<Map<String, dynamic>>>? _paySub;
  Timer? _dispatchTimer;
  Timer? _tick;

  bool _loading = true;
  bool _busy = false;
  bool _wasFull = false;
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
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    _rideSub = supabase
        .from('rides')
        .stream(primaryKey: ['id'])
        .eq('customer_id', supabase.auth.currentUser!.id)
        .order('created_at', ascending: false)
        .limit(1)
        .listen(_onRides, onError: (_) {});

    await Future.wait([_locate(), _loadFares(), _loadRecent()]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadFares() async {
    try {
      _fares = await supabase.from('fare_settings').select().eq('id', 1).maybeSingle();
    } catch (_) {
      // The fare is asked for again before a trip is confirmed.
    }
  }

  /// Last three different drop-offs of this customer, newest first.
  Future<void> _loadRecent() async {
    try {
      final rows = await supabase
          .from('rides')
          .select('dropoff_address, dropoff_lat, dropoff_lng, created_at')
          .eq('customer_id', supabase.auth.currentUser!.id)
          .order('created_at', ascending: false)
          .limit(20);
      final out = <Place>[];
      for (final r in rows) {
        final name = (r['dropoff_address'] as String?)?.trim() ?? '';
        final at = latLngOf(r, 'dropoff_');
        if (name.isEmpty || at == null || out.any((e) => e.name == name)) continue;
        out.add(Place(at, name, lastTrip: localTime(r['created_at'])));
        if (out.length == 3) break;
      }
      _recent = out;
    } catch (_) {}
  }

  Future<void> _locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      final denied = permission == LocationPermission.denied || permission == LocationPermission.deniedForever;
      if (denied || !await Geolocator.isLocationServiceEnabled()) {
        _locationOff = true;
        return;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      final at = LatLng(p.latitude, p.longitude);
      _pickup = await placeAt(at) ?? Place(at, 'Your location');
      _located = true;
      _locationOff = false;
    } catch (_) {
      _locationOff = true;
    }
  }

  Future<void> _recenter() async {
    await _locate();
    if (!mounted) return;
    setState(() {});
    if (_locationOff) showMessage(context, 'Turn on location and allow access, or choose your pickup.');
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
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _dispatchTimer?.cancel();
      _dispatchTimer = null;
      _tick?.cancel();
      _tick = null;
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
      _riderInfo = null;
      _riderPos = null;
      _loadRiderInfo(riderId);
      _riderLocSub?.cancel();
      _riderLocSub =
          supabase.from('rider_locations').stream(primaryKey: ['rider_id']).eq('rider_id', riderId).listen((rows) {
                final at = rows.isEmpty ? null : latLngOf(rows.first);
                if (at != null && mounted) setState(() => _riderPos = at);
              }, onError: (_) {});
    }

    // Payment status for a finished ride.
    if (status == 'completed' && ride!['id'] != _payFor) {
      _payFor = ride['id'] as String;
      _paid = false;
      _paySub?.cancel();
      _paySub = supabase.from('payments').stream(primaryKey: ['id']).eq('ride_id', _payFor!).listen((rows) {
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
      _noteOffer(
        ride['id'] as String,
        await supabase.rpc('dispatch_next_rider', params: {'p_ride_id': ride['id']}),
      );
    } catch (_) {}
  }

  /// The server answers with the new offer when it asks another rider.
  void _noteOffer(String rideId, Object? offer) {
    if (offer is! Map || offer['id'] == null) return;
    final ends = localTime(offer['expires_at']);
    if (ends == null || !mounted) return;
    setState(() {
      if (_offerFor != rideId) _offerCount = 0;
      _offerFor = rideId;
      _offerCount++;
      _offerEnds = ends;
      _offerSeconds = ends.difference(DateTime.now()).inSeconds.clamp(1, 120);
    });
  }

  // ----------------------------------------------------------------- request

  Future<void> _search({bool changePickup = false, Place? pickup, Place? dropoff}) async {
    final picked = await Navigator.of(context).push<TripPlaces>(MaterialPageRoute(
      builder: (_) => SearchScreen(
        pickup: pickup ?? _pickup,
        dropoff: dropoff,
        recent: _recent,
        fares: _fares,
        changePickup: changePickup,
      ),
    ));
    if (picked == null || !mounted) return;
    setState(() {
      final ride = _ride;
      if (ride != null && !activeRideStatuses.contains(ride['status'])) _dismissed.add(ride['id'] as String);
      _pickup = picked.pickup;
      _dropoff = picked.dropoff;
      _error = null;
    });
    _refreshFares();
  }

  Future<void> _refreshFares() async {
    await _loadFares();
    if (mounted) setState(() {});
  }

  void _choose(Place p) {
    setState(() {
      _dropoff = p;
      _error = null;
    });
    _refreshFares();
  }

  Future<void> _requestRide() async {
    final drop = _dropoff!;
    final trip = TripEstimate.between(_pickup.at, drop.at);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ride = await supabase.rpc('request_ride', params: {
        'p_pickup_lat': _pickup.at.latitude,
        'p_pickup_lng': _pickup.at.longitude,
        'p_pickup_address': _pickup.name,
        'p_dropoff_lat': drop.at.latitude,
        'p_dropoff_lng': drop.at.longitude,
        'p_dropoff_address': drop.name,
        'p_distance_km': trip.km,
        'p_duration_min': trip.minutes,
      });
      final id = (ride as Map)['id'] as String;
      if (mounted) setState(() => _ride = Map<String, dynamic>.from(ride));
      _noteOffer(id, await supabase.rpc('dispatch_next_rider', params: {'p_ride_id': id}));
    } catch (e) {
      final m = e.toString();
      _error = m.contains('Invalid trip')
          ? 'That trip is too far. Rides are limited to 100 km.'
          : m.contains('active ride')
              ? 'You already have an active ride.'
              : m.contains('suspended')
                  ? 'Your account is suspended.'
                  : 'Could not request a ride. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancelRide() async {
    final waiting = _ride!['status'] == 'requested';
    if (!waiting) {
      final ok = await confirmDialog(
        context,
        title: 'Cancel this ride?',
        text: 'Your rider is already on the way.',
        confirm: 'Cancel ride',
        cancel: 'Keep ride',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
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
    _loadRecent().then((_) {
      if (mounted) setState(() {});
    });
  }

  /// Puts a ride that found no rider, or was cancelled, back on the confirm page.
  (Place, Place)? _placesOf(Map<String, dynamic> ride) {
    final a = latLngOf(ride, 'pickup_'), b = latLngOf(ride, 'dropoff_');
    if (a == null || b == null) return null;
    return (Place(a, '${ride['pickup_address'] ?? 'Pickup'}'), Place(b, '${ride['dropoff_address'] ?? 'Drop-off'}'));
  }

  void _again(Map<String, dynamic> ride) {
    final places = _placesOf(ride);
    setState(() {
      _dismissed.add(ride['id'] as String);
      _error = null;
      if (places != null) {
        _pickup = places.$1;
        _dropoff = places.$2;
      }
    });
    if (places != null) _requestRide();
  }

  void _openSafety() {
    final ride = _ride;
    final onTrip = ride != null && const ['assigned', 'arriving', 'in_progress'].contains(ride['status']);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SafetyScreen(
        ride: onTrip ? ride : null,
        otherPerson: onTrip ? personName(_riderInfo?['full_name']) : null,
        bike: onTrip ? _riderInfo : null,
      ),
    ));
  }

  // ------------------------------------------------------------------- build

  /// Is there a ride the screen should show instead of the request panel?
  bool _showable(Map<String, dynamic>? ride) {
    if (ride == null || _dismissed.contains(ride['id'])) return false;
    final s = ride['status'] as String;
    if (activeRideStatuses.contains(s)) return true;
    final within = s == 'completed' ? const Duration(hours: 12) : const Duration(minutes: 3);
    return isRecent(ride['updated_at'] as String?, within);
  }

  void _tellShell(bool full) {
    if (full == _wasFull) return;
    _wasFull = full;
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onFullScreen?.call(full));
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final showRide = _showable(ride);
    _tellShell(showRide || _dropoff != null);

    if (showRide) {
      return switch (ride!['status'] as String) {
        'requested' => _finding(ride),
        'assigned' || 'arriving' => _onTheWay(ride),
        'in_progress' => _onTrip(ride),
        'completed' => _finished(ride),
        'cancelled' => _cancelled(ride),
        _ => _noRider(ride),
      };
    }
    if (_dropoff != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) setState(() => _dropoff = null);
        },
        child: _confirm(_dropoff!),
      );
    }
    return _home();
  }

  Widget _back(VoidCallback onPressed) =>
      Align(alignment: Alignment.centerLeft, child: MapButton(icon: 'arrow-left', label: 'Back', onPressed: onPressed));

  Widget get _shield =>
      MapButton(icon: 'shield-check', label: 'Safety', color: OkadaColors.forest, onPressed: _openSafety);

  Widget _home() {
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: _pickup.at,
          fit: _loading ? const [] : [_pickup.at],
          padding: padding,
          markers: _loading ? const {} : {OkadaPins.pickup(_pickup.at)},
          showMe: _located,
        ),
        top: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            widget.standalone
                ? MapButton(icon: 'arrow-left', label: 'Back', onPressed: () => Navigator.of(context).maybePop())
                : const WordmarkChip(),
            _shield,
          ]),
        ],
        aboveSheet: MapButton(icon: 'locate-fixed', label: 'Go to my location', onPressed: _recenter),
        sheet: SheetPanel(
          safeBottom: widget.standalone,
          maxHeightFactor: 0.6,
          child: _loading
              ? const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Align(alignment: Alignment.centerLeft, child: Skeleton(width: 170)),
                  SizedBox(height: 14),
                  Skeleton(height: 60, radius: kButtonRadius),
                  SizedBox(height: 18),
                  Align(alignment: Alignment.centerLeft, child: Skeleton(width: 210)),
                  SizedBox(height: 14),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                    _located ? 'Pickup: ${_pickup.name}' : 'Your location is off. You can still type your pickup.',
                    style: archivo(15, color: OkadaColors.muted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 10),
                  Material(
                    color: OkadaColors.quiet,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(kButtonRadius),
                      side: const BorderSide(color: OkadaColors.fieldBorder, width: 1.4),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _search(changePickup: !_located),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 60),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(children: [
                            const AppIcon('search'),
                            const SizedBox(width: 12),
                            Text('Where to?', style: archivo(19, weight: 650, height: 1.3)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  for (var i = 0; i < _recent.length && i < 2; i++)
                    ListRow(
                      icon: 'history',
                      title: _recent[i].name,
                      subtitle: _recentDetail(_recent[i]),
                      divider: i == 0 && _recent.length > 1,
                      chevron: false,
                      onTap: () => _choose(_recent[i]),
                    ),
                ]),
        ),
      ),
    );
  }

  String _recentDetail(Place p) {
    final trip = TripEstimate.between(_pickup.at, p.at);
    final fare = trip.tooFar ? null : FareParts.of(_fares, trip.km, trip.minutes);
    return [km(trip.km), if (fare != null) cedi(fare.total)].join(' · ');
  }

  Widget _confirm(Place drop) {
    final trip = TripEstimate.between(_pickup.at, drop.at);
    final fare = FareParts.of(_fares, trip.km, trip.minutes);
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: _pickup.at,
          fit: [_pickup.at, drop.at],
          padding: padding,
          markers: {OkadaPins.pickup(_pickup.at), OkadaPins.dropoff(drop.at)},
          polylines: routeLine(_pickup.at, drop.at),
        ),
        top: [_back(() => setState(() => _dropoff = null))],
        sheet: SheetPanel(
          actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (trip.tooFar)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: ErrorLine('That trip is too far. Rides are limited to 100 km.', top: 0),
              )
            else if (_error != null)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: ErrorLine(_error, top: 0)),
            AppButton('Request okada', busy: _busy, onPressed: trip.tooFar || fare == null ? null : _requestRide),
          ]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Your fare', style: archivo(15, color: OkadaColors.muted, height: 1.3)),
            Row(children: [
              Expanded(
                child: fare == null
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 8), child: Skeleton(width: 170, height: 32)),
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(cedi(fare.total), style: OkadaText.fare),
                      ),
              ),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(km(trip.km), style: OkadaText.small.copyWith(fontSize: 15)),
                Text('About ${trip.minutes.round()}\u00A0min', style: OkadaText.small.copyWith(fontSize: 15)),
              ]),
            ]),
            const SizedBox(height: 10),
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: InkWell(
                onTap: () => _search(dropoff: drop),
                child: Text('${_pickup.name} to ${drop.name}', style: OkadaText.row),
              ),
            ),
            const Divider(),
            if (fare == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: AppButton('Get the fare again', kind: ButtonKind.text, onPressed: _refreshFares),
              )
            else if (fare.isMinimum)
              ValueRow('Lowest fare', cedi(fare.minimum))
            else ...[
              ValueRow('Starting fare', cedi(fare.base)),
              ValueRow('${km(trip.km)} at ${cedi(fare.perKm)} per km', cedi(fare.distancePart)),
              if (fare.perMin > 0)
                ValueRow('${trip.minutes.round()} min at ${cedi(fare.perMin)} per min', cedi(fare.timePart)),
            ],
            const ListRow(icon: 'wallet-cards', title: 'Mobile Money', subtitle: 'Pay after the ride'),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(children: [
                const AppIcon('hard-hat', size: 22),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Your rider brings a helmet for you. Wear it for the whole ride.',
                    style: archivo(15, height: 1.4),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _finding(Map<String, dynamic> ride) {
    final pickup = latLngOf(ride, 'pickup_');
    final ends = _offerFor == ride['id'] ? _offerEnds : null;
    final left = ends?.difference(DateTime.now()).inSeconds ?? 0;
    final live = ends != null && left > 0;
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: pickup ?? kHo,
          zoom: 14,
          fit: [if (pickup != null) pickup],
          padding: padding,
          markers: {if (pickup != null) OkadaPins.pickup(pickup)},
        ),
        sheet: SheetPanel(
          actions: AppButton('Cancel request', kind: ButtonKind.outline, busy: _busy, onPressed: _cancelRide),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Asking the nearest riders', style: OkadaText.h3),
            const SizedBox(height: 8),
            Text('If one rider cannot come, we ask the next one.', style: OkadaText.bodyMuted),
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: live ? (1 - left / _offerSeconds).clamp(0.04, 1.0) : (reduceMotion(context) ? 0.5 : null),
                minHeight: 8,
                color: OkadaColors.forest,
                backgroundColor: OkadaColors.line,
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child:
                    Text(live ? 'Rider $_offerCount has the request' : 'Looking for a rider', style: OkadaText.small),
              ),
              if (live)
                Text(
                  '0:${left.toString().padLeft(2, '0')} left',
                  style: archivo(14, color: OkadaColors.muted, tabular: true),
                ),
            ]),
            const SizedBox(height: 14),
            const Divider(),
            ValueRow('To ${ride['dropoff_address'] ?? 'your drop-off'}', cedi(ride['fare_estimate']), divider: false),
            ErrorLine(_error, top: 4),
          ]),
        ),
      ),
    );
  }

  Widget _riderRow() {
    final info = _riderInfo;
    if (info == null) {
      return const Row(children: [
        Skeleton(width: 56, height: 56, radius: 28),
        SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(width: 140),
            SizedBox(height: 8),
            Skeleton(width: 100, height: 12),
          ]),
        ),
      ]);
    }
    final name = personName(info['full_name'], fallback: 'Your rider');
    final phone = info['phone'] as String?;
    return Row(children: [
      Avatar(name: name),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: archivo(17, weight: 600, height: 1.3)),
          RatingLine(rating: info['rating_avg'], count: info['rating_count']),
        ]),
      ),
      if (phone != null) ...[
        const SizedBox(width: 10),
        SquareButton(icon: 'message-square', label: 'Send a message', onPressed: () => messagePhone(phone)),
        const SizedBox(width: 12),
        SquareButton(icon: 'phone', label: 'Call', onPressed: () => callPhone(phone)),
      ],
    ]);
  }

  Widget _onTheWay(Map<String, dynamic> ride) {
    final pickup = latLngOf(ride, 'pickup_');
    final first = firstName(_riderInfo?['full_name'], fallback: 'Your rider');
    final away = _riderPos == null || pickup == null ? null : TripEstimate.roadKm(_riderPos!, pickup);
    final plate = '${_riderInfo?['plate_number'] ?? ''}';
    final title = away == null
        ? '$first is on the way'
        : away < 0.15
            ? '$first is here'
            : '$first is ${TripEstimate.minutesFor(away)} min away';
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: pickup ?? kHo,
          fit: [if (pickup != null) pickup, if (_riderPos != null) _riderPos!],
          padding: padding,
          markers: {
            if (pickup != null) OkadaPins.pickup(pickup),
            if (_riderPos != null) OkadaPins.rider(_riderPos!, title: 'Your rider'),
          },
          polylines: routeLine(_riderPos, pickup),
        ),
        top: [Align(alignment: Alignment.centerRight, child: _shield)],
        sheet: SheetPanel(
          actions: ButtonPair(
            AppButton('Cancel ride', kind: ButtonKind.outline, busy: _busy, onPressed: _cancelRide),
            AppButton(
              'Rider is here',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CheckRiderScreen(ride: ride, rider: _riderInfo, onSafety: _openSafety),
              )),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: OkadaText.h3),
            if (_riderInfo != null) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (plate.isNotEmpty) PlateChip(plate),
                Text(bikeName(_riderInfo), style: OkadaText.bodyMuted),
              ]),
            ],
            const SizedBox(height: 14),
            const Divider(),
            const SizedBox(height: 14),
            _riderRow(),
            const SizedBox(height: 14),
            const Divider(),
            const ListRow(
              icon: 'badge-check',
              title: 'Licence and motorbike checked',
              subtitle: "Rider's licence, DVLA, insurance",
              divider: false,
            ),
            ErrorLine(_error, top: 4),
          ]),
        ),
      ),
    );
  }

  Widget _onTrip(Map<String, dynamic> ride) {
    final pickup = latLngOf(ride, 'pickup_'), drop = latLngOf(ride, 'dropoff_');
    final at = _riderPos;
    final left = at == null || drop == null ? null : TripEstimate.minutesFor(TripEstimate.roadKm(at, drop));
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: at ?? pickup ?? kHo,
          fit: [if (at != null) at else if (pickup != null) pickup, if (drop != null) drop],
          padding: padding,
          markers: {
            if (drop != null) OkadaPins.dropoff(drop),
            if (at != null) OkadaPins.rider(at, title: 'You are here'),
          },
          polylines: {...routeLine(pickup, at, done: true), ...routeLine(at ?? pickup, drop)},
        ),
        sheet: SheetPanel(
          actions: AppButton('Emergency', icon: 'siren', kind: ButtonKind.dangerOutline, onPressed: _openSafety),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  left == null
                      ? 'You are on your way'
                      : 'Arriving at ${clock(DateTime.now().add(Duration(minutes: left)))}',
                  style: OkadaText.h3,
                ),
                if (left != null) Text('$left min left', style: OkadaText.small.copyWith(fontSize: 15)),
              ],
            ),
            const SizedBox(height: 4),
            Text('${ride['dropoff_address'] ?? 'Your drop-off'}', style: archivo(15.5, color: OkadaColors.muted)),
            const SizedBox(height: 14),
            const Divider(),
            const SizedBox(height: 14),
            _riderRow(),
            const SizedBox(height: 14),
            const Divider(),
            ValueRow('Fare, paid when you arrive', cedi(ride['fare_estimate']), divider: false),
          ]),
        ),
      ),
    );
  }

  Widget _finished(Map<String, dynamic> ride) {
    final id = ride['id'] as String;
    if (_paid || _rateNow.contains(id)) {
      return RatePage(
        key: ValueKey('rate-$id'),
        ride: ride,
        rider: _riderInfo,
        paid: _paid,
        onDone: () => _dismiss(ride),
      );
    }
    return PayPage(ride: ride, rider: _riderInfo, onRate: () => setState(() => _rateNow.add(id)));
  }

  Widget _noRider(Map<String, dynamic> ride) {
    return PinnedPage(
      header: TopBar(onBack: () => _dismiss(ride)),
      padding: EdgeInsets.zero,
      actions: [
        AppButton('Try again', busy: _busy, onPressed: () => _again(ride)),
        AppButton('Change pickup point', kind: ButtonKind.outline, onPressed: _busy ? null : () => _changePickup(ride)),
      ],
      children: [
        LayoutBuilder(builder: (context, box) {
          return Illustration('no-rider', width: box.maxWidth, fit: BoxFit.fitWidth);
        }),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 30, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('No rider is\nfree right now', style: OkadaText.h2),
            const SizedBox(height: 14),
            Text('We asked the riders near your pickup. Nothing has been charged.', style: OkadaText.bodyMuted),
          ]),
        ),
      ],
    );
  }

  void _changePickup(Map<String, dynamic> ride) {
    final places = _placesOf(ride);
    _search(changePickup: true, pickup: places?.$1, dropoff: places?.$2);
  }

  Widget _cancelled(Map<String, dynamic> ride) {
    final byRider = '${ride['cancel_reason'] ?? ''}'.toLowerCase().contains('rider');
    return PinnedPage(
      header: TopBar(onBack: () => _dismiss(ride)),
      actions: [
        AppButton('Request again', busy: _busy, onPressed: () => _again(ride)),
        AppButton('Done', kind: ButtonKind.text, onPressed: _busy ? null : () => _dismiss(ride)),
      ],
      children: [
        Text(byRider ? 'Your rider cancelled' : 'Your ride is cancelled', style: OkadaText.h2),
        const SizedBox(height: 14),
        Text('Nothing has been charged.', style: OkadaText.bodyMuted),
        const SizedBox(height: 20),
        const Divider(),
        ValueRow('To', '${ride['dropoff_address'] ?? 'Your drop-off'}'),
      ],
    );
  }
}
