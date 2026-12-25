import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/config.dart';
import '../../core/fare.dart';
import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/okada_map.dart';
import '../../core/prefs.dart';
import '../../core/route_line.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../customer/pay_and_rate.dart' show GreenHeader;
import '../history/report_screen.dart';
import '../safety/safety_screen.dart';
import 'approved_screen.dart';
import 'rider_registration_screen.dart';

/// Rider: go online, receive offers, run the trip, confirm payment, rate.
/// Location is only sent while the app is open (foreground only).
class RiderHomeScreen extends StatefulWidget {
  const RiderHomeScreen({super.key, required this.profile, this.onFullScreen});

  final Map<String, dynamic> profile;

  /// Tells the app shell to hide the bottom tabs during a request or trip.
  final ValueChanged<bool>? onFullScreen;

  @override
  State<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends State<RiderHomeScreen> {
  static const _activeStatuses = ['assigned', 'arriving', 'in_progress'];

  String get _uid => supabase.auth.currentUser!.id;

  Map<String, dynamic>? _rider;
  bool _loading = true;
  bool _failed = false;
  bool _online = false;
  bool _busy = false;
  bool _wasFull = false;
  String? _error;
  LatLng? _me;

  StreamSubscription<List<Map<String, dynamic>>>? _offerSub;
  StreamSubscription<List<Map<String, dynamic>>>? _rideSub;
  StreamSubscription<List<Map<String, dynamic>>>? _paySub;
  Timer? _locTimer;
  Timer? _tick;

  List<Map<String, dynamic>> _pendingOffers = [];
  final Map<String, Map<String, dynamic>> _offerRides = {};
  Map<String, dynamic>? _ride;
  Map<String, dynamic>? _customer;
  String? _customerFor;
  String? _payFor;
  String? _statsFor;
  bool _paid = false;
  final Set<String> _dismissed = {};
  final Set<String> _rated = {};
  final Set<String> _ratedBefore = {}; // already rated when this screen opened

  /// Rides where the rider pressed "I have arrived" on this phone.
  final Set<String> _arrived = {};

  // Completed trips today.
  int _tripsToday = 0;
  double _keptToday = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _offerSub?.cancel();
    _rideSub?.cancel();
    _paySub?.cancel();
    _locTimer?.cancel();
    _tick?.cancel();
    // Leaving while idle: go offline so riders are not matched while their
    // location is no longer being sent.
    if (_online && !_hasActiveRide && supabase.auth.currentUser != null) {
      supabase.from('riders').update({'is_online': false}).eq('id', _uid).then((_) {}, onError: (_) {});
    }
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final rider = await supabase.from('riders').select().eq('id', _uid).maybeSingle();
      _rider = rider;
      _failed = false;
      if (rider != null) {
        _online = rider['is_online'] == true;
        if (_offerSub == null) _watch();
        _loadStats();
        if (_online) {
          _startLocationUpdates();
        } else {
          _locateOnce();
        }
      }
    } catch (_) {
      _failed = _rider == null;
    }
    if (mounted) setState(() => _loading = false);
  }

  void _watch() {
    _offerSub =
        supabase.from('ride_offers').stream(primaryKey: ['id']).eq('rider_id', _uid).listen(_onOffers, onError: (_) {});

    _rideSub = supabase
        .from('rides')
        .stream(primaryKey: ['id'])
        .eq('rider_id', _uid)
        .order('created_at', ascending: false)
        .limit(1)
        .listen(_onRide, onError: (_) {});

    // Re-render every second so offer countdowns tick down.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _pendingOffers.isNotEmpty) setState(() {});
    });
  }

  // ---------------------------------------------------------------- offers

  Future<void> _onOffers(List<Map<String, dynamic>> rows) async {
    final now = DateTime.now();
    final pending = rows.where((o) {
      final exp = DateTime.tryParse(o['expires_at'] as String? ?? '');
      return o['status'] == 'pending' && exp != null && exp.isAfter(now);
    }).toList();

    for (final o in pending) {
      final rideId = o['ride_id'] as String;
      if (_offerRides.containsKey(rideId)) continue;
      try {
        final ride = await supabase
            .from('rides')
            .select('id, pickup_address, dropoff_address, pickup_lat, pickup_lng, dropoff_lat, dropoff_lng, '
                'distance_km, duration_min, fare_estimate, commission_rate')
            .eq('id', rideId)
            .maybeSingle();
        if (ride != null) _offerRides[rideId] = ride;
      } catch (_) {}
    }
    if (mounted) setState(() => _pendingOffers = pending);
  }

  Map<String, dynamic>? get _currentOffer {
    final now = DateTime.now();
    for (final o in _pendingOffers) {
      final exp = DateTime.tryParse(o['expires_at'] as String? ?? '');
      if (exp != null && exp.isAfter(now) && _offerRides.containsKey(o['ride_id'])) return o;
    }
    return null;
  }

  Future<void> _acceptOffer(Map<String, dynamic> offer) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('accept_ride_offer', params: {'p_offer_id': offer['id']});
      // The rider starts moving now, so the customer sees "on the way".
      // If this fails it is sent again with "I have arrived".
      try {
        await supabase.rpc('update_ride_status', params: {'p_ride_id': offer['ride_id'], 'p_new_status': 'arriving'});
      } catch (_) {}
    } catch (_) {
      _error = 'That ride is no longer available.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _declineOffer(Map<String, dynamic> offer) async {
    setState(() => _pendingOffers = _pendingOffers.where((o) => o['id'] != offer['id']).toList());
    try {
      await supabase.rpc('decline_ride_offer', params: {'p_offer_id': offer['id']});
    } catch (_) {}
  }

  // ------------------------------------------------------------ active ride

  void _onRide(List<Map<String, dynamic>> rows) {
    final ride = rows.isEmpty ? null : rows.first;
    if (!mounted) return;
    setState(() => _ride = ride);
    if (ride == null) return;

    if (ride['status'] == 'completed' && ride['id'] != _statsFor) {
      _statsFor = ride['id'] as String;
      _loadStats();
      RatingService.alreadyRated(ride['id'] as String).then((done) {
        if (done && mounted) setState(() => _ratedBefore.add(ride['id'] as String));
      });
    }
    final customerId = ride['customer_id'] as String;
    if (customerId != _customerFor) {
      _customerFor = customerId;
      _customer = null;
      _loadCustomer(customerId);
    }
    if (ride['status'] == 'completed' && ride['id'] != _payFor) {
      _payFor = ride['id'] as String;
      _paid = false;
      _paySub?.cancel();
      _paySub = supabase.from('payments').stream(primaryKey: ['id']).eq('ride_id', _payFor!).listen((payments) {
            if (mounted) setState(() => _paid = payments.any((p) => p['status'] == 'paid'));
          }, onError: (_) {});
    }
  }

  Future<void> _loadStats() async {
    try {
      final today = dateOnly(DateTime.now());
      final rows = await supabase
          .from('rides')
          .select('rider_amount')
          .eq('rider_id', _uid)
          .eq('status', 'completed')
          .gte('completed_at', today.toUtc().toIso8601String());
      if (!mounted) return;
      setState(() {
        _tripsToday = rows.length;
        _keptToday = rows.fold(0, (sum, r) => sum + (toDouble(r['rider_amount']) ?? 0));
      });
    } catch (_) {}
  }

  Future<void> _loadCustomer(String id) async {
    try {
      final p = await supabase.from('profiles').select('full_name, phone').eq('id', id).maybeSingle();
      if (mounted) setState(() => _customer = p);
    } catch (_) {}
  }

  Future<bool> _advance(String newStatus) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      final updated =
          await supabase.rpc('update_ride_status', params: {'p_ride_id': _ride!['id'], 'p_new_status': newStatus});
      if (updated is Map && updated['id'] == _ride?['id']) _onRide([Map<String, dynamic>.from(updated)]);
      ok = true;
    } catch (_) {
      _error = 'Could not update the trip. Try again.';
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _haveArrived(Map<String, dynamic> ride) async {
    if (ride['status'] == 'assigned' && !await _advance('arriving')) return;
    if (mounted) setState(() => _arrived.add(ride['id'] as String));
  }

  Future<void> _cancelRide({String reason = 'Cancelled by rider'}) async {
    final ok = await confirmDialog(
      context,
      title: 'Cancel this trip?',
      text: 'The customer sees that you cancelled.',
      confirm: 'Cancel trip',
      cancel: 'Keep trip',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('update_ride_status', params: {
        'p_ride_id': _ride!['id'],
        'p_new_status': 'cancelled',
        'p_cancel_reason': reason,
      });
    } catch (_) {
      _error = 'Could not cancel. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmPayment() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('rider_confirm_payment', params: {'p_ride_id': _ride!['id'], 'p_method': 'mobile_money'});
      _paid = true;
    } catch (_) {
      _error = 'Could not save the payment. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _rateGood(Map<String, dynamic> ride) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await RatingService.save(
      rideId: ride['id'] as String,
      rateeId: ride['customer_id'] as String,
      score: 5,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (error == null) _rated.add(ride['id'] as String);
    });
  }

  Future<void> _directions(LatLng? to) async {
    if (to == null) return;
    if (!await navigateTo(to.latitude, to.longitude) && mounted) {
      showMessage(context, 'Could not open a map app on this phone.');
    }
  }

  // --------------------------------------------------------- online / location

  Future<bool> _ensureLocation() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return false;
    return Geolocator.isLocationServiceEnabled();
  }

  /// Centres the map while offline. Nothing is sent to the server.
  Future<void> _locateOnce() async {
    try {
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) return;
      final at = await Geolocator.getCurrentPosition();
      if (mounted) setState(() => _me = LatLng(at.latitude, at.longitude));
    } catch (_) {}
  }

  Future<void> _pushLocation() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (mounted) setState(() => _me = LatLng(p.latitude, p.longitude));
      await supabase.from('rider_locations').upsert({
        'rider_id': _uid,
        'location': 'SRID=4326;POINT(${p.longitude} ${p.latitude})',
        'heading': p.heading,
      });
    } catch (_) {
      // Network or GPS hiccup: the next tick tries again.
    }
  }

  void _startLocationUpdates() {
    _locTimer?.cancel();
    _pushLocation();
    _locTimer = Timer.periodic(const Duration(seconds: 10), (_) => _pushLocation());
  }

  Future<void> _setOnline(bool value) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (value) {
        if (!await _ensureLocation()) {
          _error = 'Turn on location and allow access to go online.';
          if (mounted) setState(() => _busy = false);
          return;
        }
        await _pushLocation(); // fresh location first so matching can see you
        _startLocationUpdates();
      } else {
        _locTimer?.cancel();
      }
      await supabase.from('riders').update({'is_online': value}).eq('id', _uid);
      _online = value;
    } catch (_) {
      if (value) _locTimer?.cancel();
      _error = 'Could not change your status. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  // ------------------------------------------------------------------- build

  bool get _hasActiveRide => _ride != null && _activeStatuses.contains(_ride!['status']);

  bool _finishedNow(Map<String, dynamic>? ride) =>
      ride != null &&
      ride['status'] == 'completed' &&
      !_dismissed.contains(ride['id']) &&
      !(_paid && _ratedBefore.contains(ride['id'])) &&
      isRecent(ride['updated_at'] as String?, const Duration(hours: 12));

  void _tellShell(bool full) {
    if (full == _wasFull) return;
    _wasFull = full;
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onFullScreen?.call(full));
  }

  String get _customerFirst => firstName(_customer?['full_name'], fallback: 'the customer');

  void _openSafety() => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SafetyScreen(asRider: true, ride: _hasActiveRide ? _ride : null, bike: _rider),
      ));

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final offer = _hasActiveRide ? null : _currentOffer;
    final approved = _rider?['status'] == 'approved';
    final welcome = approved && !Prefs.approvalSeen(_uid) && !_hasActiveRide;
    final finished = _finishedNow(ride);
    _tellShell(!_loading && approved && (_hasActiveRide || finished || offer != null || welcome));

    if (_loading) return _shell(online: false, sheet: _loadingSheet());
    if (_failed) {
      return PinnedPage(children: [EmptyState.error('Could not load your rider account', _retry)]);
    }
    if (!approved) {
      return RiderRegistrationScreen(embedded: true, onCheckResult: _init);
    }
    if (_hasActiveRide) {
      if (ride!['status'] == 'in_progress') return _onTrip(ride);
      return _arrived.contains(ride['id']) ? _startTrip(ride) : _toPickup(ride);
    }
    if (finished) return _done(ride!);
    if (welcome) {
      return ApprovedScreen(
        firstName: firstName(widget.profile['full_name']),
        onContinue: () => setState(() => Prefs.setApprovalSeen(_uid)),
      );
    }
    if (offer != null) return _request(offer);
    return _idle();
  }

  void _retry() {
    setState(() => _loading = true);
    _init();
  }

  Widget _loadingSheet() => const SheetPanel(
        safeBottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Skeleton(width: 180, height: 26),
          SizedBox(height: 14),
          Skeleton(height: 64, radius: kButtonRadius),
          SizedBox(height: 18),
          Skeleton(width: 220),
        ]),
      );

  Widget _shell({required bool online, required Widget sheet}) => Scaffold(
        body: MapWithSheet(
          map: (padding) => OkadaMap(
            center: _me ?? kHo,
            fit: [if (_me != null) _me!],
            padding: padding,
            faded: !online,
            markers: {if (_me != null) OkadaPins.rider(_me!, title: 'You', alpha: online ? 1 : 0.6)},
          ),
          top: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const WordmarkChip(),
              MapCard(
                color: online ? OkadaColors.forest : OkadaColors.white,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: online ? OkadaColors.reflective : OkadaColors.muted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      online ? 'Online' : 'Offline',
                      style:
                          archivo(15, weight: 650, height: 1.35, color: online ? OkadaColors.white : OkadaColors.ink),
                    ),
                  ]),
                ),
              ),
            ]),
          ],
          sheet: sheet,
        ),
      );

  Widget _idle() {
    final stats = StatRow([StatCell('Trips today', '$_tripsToday'), StatCell('You keep', cedi(_keptToday))]);
    return _shell(
      online: _online,
      sheet: SheetPanel(
        safeBottom: false,
        child: _online
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Waiting for a request', style: OkadaText.h3),
                const SizedBox(height: 4),
                Text('Keep this app open to get requests.', style: OkadaText.bodyMuted),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 14),
                stats,
                ErrorLine(_error),
                const SizedBox(height: 18),
                AppButton(
                  'Go offline',
                  icon: 'power',
                  kind: ButtonKind.outline,
                  busy: _busy,
                  onPressed: () => _setOnline(false),
                ),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('You are offline', style: OkadaText.h3),
                const SizedBox(height: 4),
                Text('Customers cannot see you.', style: OkadaText.bodyMuted),
                const SizedBox(height: 14),
                AppButton('Go online', icon: 'power', big: true, busy: _busy, onPressed: () => _setOnline(true)),
                ErrorLine(_error),
                const SizedBox(height: 18),
                const Divider(),
                const SizedBox(height: 14),
                stats,
              ]),
      ),
    );
  }

  Widget _request(Map<String, dynamic> offer) {
    final ride = _offerRides[offer['ride_id']]!;
    final exp = DateTime.parse(offer['expires_at'] as String);
    final made = DateTime.tryParse('${offer['created_at']}');
    final total = made == null ? 20 : exp.difference(made).inSeconds.clamp(1, 120);
    final left = exp.difference(DateTime.now()).inSeconds.clamp(0, total);
    final fare = toDouble(ride['fare_estimate']) ?? 0;
    final rate = toDouble(ride['commission_rate']) ?? 0;
    final fee = double.parse((fare * rate).toStringAsFixed(2));
    final pickup = latLngOf(ride, 'pickup_'), drop = latLngOf(ride, 'dropoff_');
    final away = _me == null || pickup == null ? null : TripEstimate.roadKm(_me!, pickup);
    final minutes = (toDouble(ride['duration_min']) ?? 0).round();
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: pickup ?? kHo,
          fit: [if (_me != null) _me!, if (pickup != null) pickup, if (drop != null) drop],
          padding: padding,
          markers: {
            if (pickup != null) OkadaPins.pickup(pickup),
            if (drop != null) OkadaPins.dropoff(drop),
            if (_me != null) OkadaPins.rider(_me!, title: 'You'),
          },
          polylines: {...routeLine(pickup, drop), ...routeLine(_me, pickup, done: true)},
        ),
        sheet: SheetPanel(
          alwaysPin: true,
          maxHeightFactor: 0.8,
          actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppButton('Accept', big: true, busy: _busy, onPressed: () => _acceptOffer(offer)),
            const SizedBox(height: 4),
            AppButton('Decline', kind: ButtonKind.text, onPressed: _busy ? null : () => _declineOffer(offer)),
          ]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('You keep', style: archivo(15, color: OkadaColors.muted, height: 1.3)),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(cedi(fare - fee), style: OkadaText.fare)),
                ]),
              ),
              const SizedBox(width: 12),
              Semantics(
                label: '$left seconds left',
                excludeSemantics: true,
                child: SizedBox(
                  width: 62,
                  height: 62,
                  child: Stack(fit: StackFit.expand, children: [
                    CircularProgressIndicator(
                      value: left / total,
                      strokeWidth: 6,
                      strokeAlign: BorderSide.strokeAlignInside,
                      color: OkadaColors.forest,
                      backgroundColor: OkadaColors.line,
                    ),
                    Center(
                      child: Text(
                        '$left',
                        textScaler: TextScaler.noScaling,
                        style: archivo(22, weight: 700, height: 1, tabular: true),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 4),
            Text('Fare ${cedi(fare)}, less ${percent(rate)} OKADA fee', style: archivo(15, color: OkadaColors.muted)),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 10),
            RouteRows(
              pickup: '${ride['pickup_address'] ?? 'Pin on the map'}',
              dropoff: '${ride['dropoff_address'] ?? 'Pin on the map'}',
              pickupLabel: away == null ? 'Pickup' : 'Pickup, ${TripEstimate.minutesFor(away)} min away',
              dropoffLabel: 'Drop-off, $minutes min ride',
              pickupTrailing: away == null ? null : km(away),
              dropoffTrailing: km(toDouble(ride['distance_km'])),
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 12),
            Row(children: [
              const AppIcon('wallet-cards', size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text('Pays by MoMo', style: archivo(15.5, height: 1.3))),
            ]),
            ErrorLine(_error),
          ]),
        ),
      ),
    );
  }

  /// Green card at the top of the map that opens turn-by-turn directions.
  Widget _directionsCard(String text, LatLng? to, String icon) => MapCard(
        color: OkadaColors.forest,
        onTap: to == null ? null : () => _directions(to),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
          child: Row(children: [
            AppIcon(icon, color: OkadaColors.white, size: 34),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Directions', style: archivo(21, weight: 750, width: 110, height: 1.2, color: OkadaColors.white)),
                Text(text, style: archivo(15.5, height: 1.35, color: OkadaColors.white)),
              ]),
            ),
            const AppIcon('chevron-right', color: OkadaColors.white),
          ]),
        ),
      );

  Widget _sheetTitle(String title, String? right) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(title, style: OkadaText.h3),
          if (right != null) Text(right, style: archivo(16, weight: 600, tabular: true)),
        ],
      );

  Widget _toPickup(Map<String, dynamic> ride) {
    final pickup = latLngOf(ride, 'pickup_');
    final away = _me == null || pickup == null ? null : TripEstimate.roadKm(_me!, pickup);
    final phone = _customer?['phone'] as String?;
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: pickup ?? kHo,
          fit: [if (_me != null) _me!, if (pickup != null) pickup],
          padding: padding + const EdgeInsets.only(top: 50),
          markers: {
            if (pickup != null) OkadaPins.pickup(pickup),
            if (_me != null) OkadaPins.rider(_me!, title: 'You'),
          },
          polylines: routeLine(_me, pickup),
        ),
        top: [_directionsCard('Open the way to the pickup', pickup, 'corner-up-right')],
        sheet: SheetPanel(
          alwaysPin: true,
          actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppButton('I have arrived', big: true, busy: _busy, onPressed: () => _haveArrived(ride)),
            const SizedBox(height: 4),
            AppButton('Cancel trip', kind: ButtonKind.text, onPressed: _busy ? null : _cancelRide),
          ]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sheetTitle(
              'Pick up $_customerFirst',
              away == null ? null : '${TripEstimate.minutesFor(away)} min, ${km(away)}',
            ),
            const SizedBox(height: 4),
            Text('${ride['pickup_address'] ?? 'Pin on the map'}', style: archivo(15.5, color: OkadaColors.muted)),
            const SizedBox(height: 14),
            ButtonPair(
              AppButton(
                'Call',
                icon: 'phone',
                kind: ButtonKind.outline,
                onPressed: phone == null ? null : () => callPhone(phone),
              ),
              AppButton(
                'Message',
                icon: 'message-square',
                kind: ButtonKind.outline,
                onPressed: phone == null ? null : () => messagePhone(phone),
              ),
            ),
            ErrorLine(_error),
          ]),
        ),
      ),
    );
  }

  Widget _startTrip(Map<String, dynamic> ride) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _arrived.remove(ride['id']));
      },
      child: PinnedPage(
        header: TopBar(onBack: () => setState(() => _arrived.remove(ride['id']))),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        actions: [
          AppButton('Start trip', big: true, busy: _busy, onPressed: () => _advance('in_progress')),
          AppButton(
            '${_customer == null ? 'The customer' : _customerFirst} is not here',
            kind: ButtonKind.text,
            onPressed: _busy ? null : () => _cancelRide(reason: 'Cancelled by rider: customer was not at the pickup'),
          ),
        ],
        children: [
          Text('Is $_customerFirst wearing a helmet?', style: OkadaText.h2),
          const SizedBox(height: 14),
          Text('Check that it is strapped on before you start.', style: OkadaText.bodyMuted),
          const SizedBox(height: 40),
          const Illustration('helmets', height: 124),
          const SizedBox(height: 18),
          Text(
            'No helmet, no trip. You can cancel without a penalty.',
            style: archivo(15.5, color: OkadaColors.muted, height: 1.45),
            textAlign: TextAlign.center,
          ),
          ErrorLine(_error),
        ],
      ),
    );
  }

  Widget _onTrip(Map<String, dynamic> ride) {
    final pickup = latLngOf(ride, 'pickup_'), drop = latLngOf(ride, 'dropoff_');
    final left = _me == null || drop == null ? null : TripEstimate.roadKm(_me!, drop);
    final minutes = left == null ? null : TripEstimate.minutesFor(left);
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => OkadaMap(
          center: _me ?? drop ?? kHo,
          fit: [if (_me != null) _me! else if (pickup != null) pickup, if (drop != null) drop],
          padding: padding + const EdgeInsets.only(top: 50),
          markers: {
            if (drop != null) OkadaPins.dropoff(drop),
            if (_me != null) OkadaPins.rider(_me!, title: 'You'),
          },
          polylines: {...routeLine(pickup, _me, done: true), ...routeLine(_me ?? pickup, drop)},
        ),
        top: [_directionsCard('Open the way to the drop-off', drop, 'corner-up-left')],
        sheet: SheetPanel(
          alwaysPin: true,
          actions: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppButton('End trip', big: true, busy: _busy, onPressed: () => _endTrip(left)),
            const SizedBox(height: 10),
            AppButton('Emergency', icon: 'siren', kind: ButtonKind.dangerOutline, onPressed: _openSafety),
          ]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sheetTitle(
              minutes == null ? 'On the trip' : 'Arrive ${clock(DateTime.now().add(Duration(minutes: minutes)))}',
              minutes == null ? null : '$minutes min, ${km(left)}',
            ),
            const SizedBox(height: 4),
            Text('${ride['dropoff_address'] ?? 'Pin on the map'}', style: archivo(15.5, color: OkadaColors.muted)),
            ErrorLine(_error),
          ]),
        ),
      ),
    );
  }

  /// Ending is final, so ask when the drop-off is still far away.
  Future<void> _endTrip(double? left) async {
    if (left != null && left > 0.5) {
      final ok = await confirmDialog(
        context,
        title: 'End the trip here?',
        text: 'The drop-off is still ${km(left)} away.',
        confirm: 'End trip',
        cancel: 'Keep going',
      );
      if (!ok || !mounted) return;
    }
    await _advance('completed');
  }

  Widget _done(Map<String, dynamic> ride) {
    final id = ride['id'] as String;
    final fare = toDouble(ride['fare_final'] ?? ride['fare_estimate']) ?? 0;
    final first = _customerFirst;
    final cap = first[0].toUpperCase() + first.substring(1);
    void next() => setState(() => _dismissed.add(id));

    final buttons = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!_paid)
        AppButton('MoMo received', big: true, busy: _busy, onPressed: _confirmPayment)
      else ...[
        AppButton('Next trip', onPressed: _busy ? null : next),
        if (_online) ...[
          const SizedBox(height: 10),
          AppButton(
            'Go offline',
            kind: ButtonKind.text,
            onPressed: _busy
                ? null
                : () {
                    next();
                    _setOnline(false);
                  },
          ),
        ],
      ],
    ]);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kLightStatusBar,
      child: Scaffold(
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              GreenHeader(
                icon: _paid ? 'circle-check' : 'clock-3',
                line: _paid ? '$cap has paid. You keep' : 'Trip done. You keep',
                amount: cedi(ride['rider_amount']),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ValueRow('Fare', cedi(fare)),
                  ValueRow('OKADA fee, ${percent(ride['commission_rate'])}', '– ${cedi(ride['commission_amount'])}'),
                  ValueRow('You keep', cedi(ride['rider_amount']), strong: true),
                  ValueRow('Reference', rideRef(id), divider: false),
                  const SizedBox(height: 14),
                  if (!_paid) ...[
                    Text('Ask $first to send ${cedi(fare)}', style: OkadaText.section),
                    const SizedBox(height: 6),
                    Text(
                      'Give your MoMo number. Press the button when the money is on your phone.',
                      style: OkadaText.bodyMuted,
                    ),
                  ] else if (_rated.contains(id))
                    Row(children: [
                      const AppIcon('circle-check'),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Thank you. Your rating is saved.', style: OkadaText.row)),
                    ])
                  else ...[
                    Text('How was $first?', style: OkadaText.section),
                    const SizedBox(height: 10),
                    ButtonPair(
                      AppButton(
                        'Good',
                        icon: 'thumbs-up',
                        kind: ButtonKind.outline,
                        onPressed: _busy ? null : () => _rateGood(ride),
                      ),
                      AppButton(
                        'Problem',
                        icon: 'thumbs-down',
                        kind: ButtonKind.outline,
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => ReportScreen(ride: ride, asRider: true)),
                                ),
                      ),
                    ),
                  ],
                  ErrorLine(_error),
                  if (largeText(context)) ...[const SizedBox(height: 20), buttons],
                ]),
              ),
            ]),
          ),
          if (!largeText(context))
            SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), child: buttons)),
        ]),
      ),
    );
  }
}
