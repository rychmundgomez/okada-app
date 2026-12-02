import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'rider_registration_screen.dart';
import '../../core/route_line.dart';

/// Rider: go online, receive offers, run the trip, confirm payment, rate.
/// Location is only sent while this screen is open (foreground only).
class RiderHomeScreen extends StatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  State<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends State<RiderHomeScreen> {
  String get _uid => supabase.auth.currentUser!.id;

  Map<String, dynamic>? _rider;
  bool _loading = true;
  bool _online = false;
  bool _busy = false;
  String? _error;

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

  // Earnings (completed trips), index 6 = today.
  List<double> _daily = List.filled(7, 0);
  int _tripsToday = 0;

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
    // Leaving the screen while idle: go offline so riders are not matched
    // while their location is no longer being sent.
    final busyWithRide = _ride != null && const ['assigned', 'arriving', 'in_progress'].contains(_ride!['status']);
    if (_online && !busyWithRide) {
      supabase.from('riders').update({'is_online': false}).eq('id', _uid).then((_) {}, onError: (_) {});
    }
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final rider = await supabase.from('riders').select().eq('id', _uid).maybeSingle();
      _rider = rider;
      if (rider != null) {
        _online = rider['is_online'] == true;
        _watch();
        _loadStats();
        if (_online) _startLocationUpdates();
      }
    } catch (_) {
      _error = 'Could not load your rider account. Check your network.';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _watch() {
    _offerSub = supabase
        .from('ride_offers')
        .stream(primaryKey: ['id'])
        .eq('rider_id', _uid)
        .listen(_onOffers, onError: (_) {});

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
            .select('id, pickup_address, dropoff_address, distance_km, duration_min, fare_estimate, commission_rate')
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
    }
    final customerId = ride['customer_id'] as String;
    if (customerId != _customerFor) {
      _customerFor = customerId;
      _loadCustomer(customerId);
    }
    if (ride['status'] == 'completed' && ride['id'] != _payFor) {
      _payFor = ride['id'] as String;
      _paid = false;
      _paySub?.cancel();
      _paySub = supabase
          .from('payments')
          .stream(primaryKey: ['id'])
          .eq('ride_id', _payFor!)
          .listen((payments) {
        if (mounted) setState(() => _paid = payments.any((p) => p['status'] == 'paid'));
      }, onError: (_) {});
    }
  }

  Future<void> _loadStats() async {
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final since = today.subtract(const Duration(days: 6));
      final rows = await supabase
          .from('rides')
          .select('rider_amount, updated_at')
          .eq('rider_id', _uid)
          .eq('status', 'completed')
          .gte('updated_at', since.toUtc().toIso8601String());
      final daily = List<double>.filled(7, 0);
      var trips = 0;
      for (final r in rows) {
        final d = DateTime.tryParse('${r['updated_at']}')?.toLocal();
        if (d == null) continue;
        final day = DateTime(d.year, d.month, d.day);
        final i = 6 - today.difference(day).inDays;
        if (i < 0 || i > 6) continue;
        daily[i] += num.tryParse('${r['rider_amount']}')?.toDouble() ?? 0;
        if (i == 6) trips++;
      }
      if (mounted) {
        setState(() {
          _daily = daily;
          _tripsToday = trips;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadCustomer(String id) async {
    try {
      final p = await supabase.from('profiles').select('full_name, phone').eq('id', id).maybeSingle();
      if (mounted) setState(() => _customer = p);
    } catch (_) {}
  }

  Future<void> _advance(String newStatus) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('update_ride_status', params: {'p_ride_id': _ride!['id'], 'p_new_status': newStatus});
    } catch (_) {
      _error = 'Could not update the trip. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancelRide() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cancel this ride?'),
        content: const Text('The customer will be told you cancelled.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep ride')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel ride')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await supabase.rpc('update_ride_status', params: {
        'p_ride_id': _ride!['id'],
        'p_new_status': 'cancelled',
        'p_cancel_reason': 'Cancelled by rider',
      });
    } catch (_) {
      _error = 'Could not cancel. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmPayment(String method) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('rider_confirm_payment', params: {'p_ride_id': _ride!['id'], 'p_method': method});
    } catch (_) {
      _error = 'Could not record the payment. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open that app.');
    }
  }

  void _navigateTo(double? lat, double? lng) {
    if (lat == null || lng == null) return;
    _open(Uri.parse('geo:$lat,$lng?q=$lat,$lng'));
  }

  // --------------------------------------------------------- online / location

  Future<bool> _ensureLocation() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return false;
    return Geolocator.isLocationServiceEnabled();
  }

  Future<void> _pushLocation() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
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
        if (_rider!['status'] != 'approved') {
          _error = 'Your account must be approved before you can go online.';
          setState(() => _busy = false);
          return;
        }
        if (!await _ensureLocation()) {
          _error = 'Turn on location and allow access to go online.';
          setState(() => _busy = false);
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
      _error = 'Could not change your status. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }


  // ------------------------------------------------------------------- build

  static const _activeStatuses = ['assigned', 'arriving', 'in_progress'];
  static const _tabular = [FontFeature.tabularFigures()];

  bool get _hasActiveRide => _ride != null && _activeStatuses.contains(_ride!['status']);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Skeleton(width: 120, height: 14),
                  SizedBox(height: 12),
                  Skeleton(width: 200, height: 40),
                  SizedBox(height: 20),
                  Skeleton(height: 44),
                  SizedBox(height: 24),
                  Skeleton(height: 56),
                  SizedBox(height: 12),
                  Skeleton(height: 56),
                ]),
              )
            : _rider == null
                ? _notRegistered()
                : Column(children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                        children: [
                          ..._body(),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Row(children: [
                                Icon(Icons.error_outline, size: 18, color: Theme.of(context).colorScheme.error),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                                ),
                              ]),
                            ),
                          _earnings(),
                        ],
                      ),
                    ),
                    _statusBar(),
                  ]),
      ),
    );
  }

  Widget _notRegistered() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.two_wheeler, size: 48, color: OkadaColors.terracotta),
            const SizedBox(height: 12),
            Text(_error ?? 'You are not registered as a rider yet.',
                textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RiderRegistrationScreen()),
                );
                setState(() => _loading = true);
                _init();
              },
              child: const Text('Register as a rider'),
            ),
          ],
        ),
      ),
    );
  }

  /// Bottom bar, like Bolt's "Go online": the one primary action of this tab.
  Widget _statusBar() {
    final status = _rider!['status'] as String;
    final approved = status == 'approved';
    final t = Theme.of(context).textTheme;

    Widget inner;
    if (!approved) {
      inner = Row(children: [
        const Icon(Icons.hourglass_top, color: OkadaColors.ochre),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            status == 'pending'
                ? 'Account pending approval. You can go online once approved.'
                : 'Account $status. Contact support.',
            style: t.bodyMedium,
          ),
        ),
      ]);
    } else if (!_online) {
      inner = FilledButton.icon(
        icon: const Icon(Icons.power_settings_new),
        onPressed: _busy ? null : () => _setOnline(true),
        label: const Text('Go online'),
      );
    } else {
      inner = Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        decoration: BoxDecoration(color: OkadaColors.ink, borderRadius: BorderRadius.circular(32)),
        child: Row(children: [
          LiveDot(color: _hasActiveRide ? OkadaColors.ochre : const Color(0xFF9DB05A)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _hasActiveRide ? 'On a trip' : 'Online · waiting for rides',
              style: const TextStyle(color: OkadaColors.sand, fontWeight: FontWeight.w700),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: OkadaColors.sand, minimumSize: const Size(48, 48)),
            onPressed: _busy || _hasActiveRide ? null : () => _setOnline(false),
            child: const Text('Go offline'),
          ),
        ]),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: const BoxDecoration(
        color: OkadaColors.sand,
        border: Border(top: BorderSide(color: OkadaColors.line)),
      ),
      child: inner,
    );
  }

  Widget _earnings() {
    final t = Theme.of(context).textTheme;
    final today = _daily[6], yesterday = _daily[5];
    final week = _daily.fold<double>(0, (a, b) => a + b);
    final rating = int.tryParse('${_rider!['rating_count']}') ?? 0;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: OkadaColors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: OkadaColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Earned today', style: t.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
        const SizedBox(height: 4),
        Text(cedi(today), style: t.displaySmall?.copyWith(fontFeatures: _tabular)),
        const SizedBox(height: 2),
        Text('${cedi(yesterday)} yesterday', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
        const SizedBox(height: 16),
        Sparkbars(values: _daily),
        const SizedBox(height: 6),
        Text('Last 7 days', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
        const Divider(height: 28),
        InfoRow(icon: Icons.receipt_long_outlined, title: 'Trips today', value: '$_tripsToday'),
        InfoRow(icon: Icons.calendar_view_week_outlined, title: 'Earned in 7 days', value: cedi(week)),
        InfoRow(
          icon: Icons.star_outline,
          title: 'Rating',
          value: rating == 0 ? 'New rider' : '${_rider!['rating_avg']} (${rating})',
        ),
      ]),
    );
  }

  List<Widget> _body() {
    final ride = _ride;
    final status = ride?['status'] as String?;

    // An active trip always comes first.
    if (ride != null && _activeStatuses.contains(status)) return [_tripCard(ride), const SizedBox(height: 16)];

    // Just finished trip: collect payment, then rate.
    if (ride != null &&
        status == 'completed' &&
        !_dismissed.contains(ride['id']) &&
        isRecent(ride['updated_at'] as String?, const Duration(hours: 12))) {
      return [_completedCard(ride), const SizedBox(height: 16)];
    }

    final offer = _currentOffer;
    if (offer != null) return [_offerCard(offer), const SizedBox(height: 16)];
    return [];
  }

  Widget _panelCard({required Widget child, Color? color}) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: color ?? OkadaColors.card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: OkadaColors.line),
        ),
        child: child,
      );

  Widget _offerCard(Map<String, dynamic> offer) {
    final t = Theme.of(context).textTheme;
    final ride = _offerRides[offer['ride_id']]!;
    final exp = DateTime.parse(offer['expires_at'] as String);
    final secondsLeft = exp.difference(DateTime.now()).inSeconds.clamp(0, 20);
    final fare = num.tryParse('${ride['fare_estimate']}') ?? 0;
    final rate = num.tryParse('${ride['commission_rate']}') ?? 0;
    final earn = fare - (fare * rate);
    return _panelCard(
      color: OkadaColors.sand,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('New ride request', style: t.titleMedium)),
          SizedBox(
            width: 44,
            height: 44,
            child: Stack(alignment: Alignment.center, children: [
              CircularProgressIndicator(
                value: secondsLeft / 20,
                strokeWidth: 4,
                color: OkadaColors.terracotta,
                backgroundColor: OkadaColors.oat,
              ),
              Text('$secondsLeft', style: t.titleSmall?.copyWith(fontFeatures: _tabular)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Text('You earn about', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
        Text(cedi(earn), style: t.displaySmall?.copyWith(fontFeatures: _tabular)),
        Text(
          'Fare ${cedi(fare)} · ${ride['distance_km']} km · about ${(num.tryParse('${ride['duration_min']}') ?? 0).round()} min',
          style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft),
        ),
        const SizedBox(height: 14),
        RouteRows(pickup: '${ride['pickup_address'] ?? 'Pin on map'}', dropoff: '${ride['dropoff_address'] ?? 'Pin on map'}'),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => _declineOffer(offer),
              child: const Text('Decline'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: _busy ? null : () => _acceptOffer(offer),
              child: const Text('Accept'),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _tripCard(Map<String, dynamic> ride) {
    final t = Theme.of(context).textTheme;
    final status = ride['status'] as String;
    final title = switch (status) {
      'assigned' => 'Ride accepted',
      'arriving' => 'Heading to pickup',
      _ => 'Trip in progress',
    };
    final action = switch (status) {
      'assigned' => ('I am on my way', 'arriving'),
      'arriving' => ('Start trip', 'in_progress'),
      _ => ('Complete trip', 'completed'),
    };
    final heading = status == 'in_progress';
    final phone = _customer?['phone'] as String?;
    final name = '${_customer?['full_name'] ?? 'Customer'}';
    final fare = num.tryParse('${ride['fare_estimate']}') ?? 0;
    final rate = num.tryParse('${ride['commission_rate']}') ?? 0;

    return _panelCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: t.headlineSmall),
        const SizedBox(height: 12),
        Row(children: [
          Avatar(name: name, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: t.titleSmall),
              Text('You earn about ${cedi(fare - fare * rate)}',
                  style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
            ]),
          ),
          if (phone != null)
            RoundButton(icon: Icons.call, label: 'Call customer', onPressed: () => _open(Uri(scheme: 'tel', path: phone))),
        ]),
        const SizedBox(height: 12),
        TripStepper(status: status),
        const SizedBox(height: 8),
        RouteRows(pickup: '${ride['pickup_address'] ?? 'Pin on map'}', dropoff: '${ride['dropoff_address'] ?? 'Pin on map'}'),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.navigation_outlined),
          label: Text(heading ? 'Navigate to drop-off' : 'Navigate to pickup'),
          onPressed: () => heading
              ? _navigateTo(_num(ride['dropoff_lat']), _num(ride['dropoff_lng']))
              : _navigateTo(_num(ride['pickup_lat']), _num(ride['pickup_lng'])),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : () => _advance(action.$2),
          child: Text(action.$1),
        ),
        if (status != 'in_progress')
          TextButton(onPressed: _busy ? null : _cancelRide, child: const Text('Cancel ride')),
      ]),
    );
  }

  double? _num(Object? v) => v == null ? null : double.tryParse('$v');

  Widget _completedCard(Map<String, dynamic> ride) {
    final t = Theme.of(context).textTheme;
    final fare = num.tryParse('${ride['fare_final'] ?? ride['fare_estimate']}') ?? 0;
    final commission = num.tryParse('${ride['commission_amount'] ?? 0}') ?? 0;
    final earned = num.tryParse('${ride['rider_amount'] ?? 0}') ?? 0;
    return _panelCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Trip complete', style: t.headlineSmall)),
          _paid
              ? const StatusPill(label: 'Paid', color: OkadaColors.moss, icon: Icons.check_circle_outline)
              : const StatusPill(label: 'Collect payment', color: OkadaColors.ochre, icon: Icons.schedule),
        ]),
        const SizedBox(height: 8),
        Text('You earned', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
        Text(cedi(earned), style: t.displaySmall?.copyWith(fontFeatures: _tabular)),
        const SizedBox(height: 8),
        InfoRow(icon: Icons.payments_outlined, title: 'Fare', value: cedi(fare)),
        InfoRow(icon: Icons.percent, title: 'OKADA commission', value: cedi(commission)),
        const Divider(height: 24),
        if (!_paid) ...[
          Text('Collect ${cedi(fare)} from the customer.', style: t.titleSmall),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => _confirmPayment('cash'),
                child: const Text('Cash received'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _busy ? null : () => _confirmPayment('mobile_money'),
                child: const Text('MoMo received'),
              ),
            ),
          ]),
        ] else
          RatePanel(
            key: ValueKey(ride['id']),
            rideId: ride['id'] as String,
            rateeId: ride['customer_id'] as String,
            title: 'Rate the customer',
            onDone: () {
              if (mounted) setState(() => _dismissed.add(ride['id'] as String));
            },
          ),
      ]),
    );
  }
}
