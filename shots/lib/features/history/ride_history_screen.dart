import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/ui.dart';
import 'receipt_screen.dart';

/// Trips tab. Customers see what they paid; riders see what they kept.
class RideHistoryScreen extends StatefulWidget {
  const RideHistoryScreen({super.key, required this.asRider});
  final bool asRider;

  @override
  State<RideHistoryScreen> createState() => _RideHistoryScreenState();
}

class _RideHistoryScreenState extends State<RideHistoryScreen> {
  late Future<List<Map<String, dynamic>>> _rides = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final uid = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('rides')
        .select('id, status, pickup_address, dropoff_address, pickup_lat, pickup_lng, dropoff_lat, dropoff_lng, '
            'distance_km, duration_min, fare_estimate, fare_final, rider_amount, commission_amount, commission_rate, '
            'created_at, started_at, completed_at, cancel_reason, customer_id, rider_id, '
            'payments(status, paid_at)')
        // A rider also sees rides they took as a customer.
        .or('customer_id.eq.$uid,rider_id.eq.$uid')
        .order('created_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _rides = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  String _group(DateTime d) {
    if (widget.asRider) return dayLabel(d);
    final week = startOfWeek(DateTime.now());
    if (!d.isBefore(week)) return 'This week';
    if (!d.isBefore(DateTime(week.year, week.month, week.day - 7))) return 'Last week';
    return monthYear(d);
  }

  @override
  Widget build(BuildContext context) {
    return PinnedPage(
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('Trips', style: OkadaText.h1),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _rides,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.only(top: 24), child: SkeletonList(rows: 6));
            }
            if (snap.hasError) return EmptyState.error('Could not load your trips', _reload);
            final rides = snap.data!;
            if (rides.isEmpty) {
              return EmptyState(
                icon: 'route',
                title: 'No trips yet',
                text: widget.asRider ? 'Go online to get your first request.' : 'Your rides show here after you book.',
              );
            }
            final out = <Widget>[];
            String? group;
            for (final r in rides) {
              final d = localTime(r['created_at']) ?? DateTime.now();
              final g = _group(d);
              if (g != group) {
                out.add(GroupLabel(g, top: group == null ? 18 : 24));
                group = g;
              }
              out.add(_TripRow(ride: r, asRider: widget.asRider));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
          },
        ),
      ],
    );
  }
}

/// What a trip's status means for the person looking at it.
(String, Tone)? tripBadge(Map<String, dynamic> ride, {required bool asRider}) {
  final status = ride['status'] as String;
  final payments = List<Map<String, dynamic>>.from(ride['payments'] as List? ?? const []);
  switch (status) {
    case 'cancelled':
      final byRider = '${ride['cancel_reason'] ?? ''}'.toLowerCase().contains('rider');
      if (!asRider) return ('Cancelled', Tone.neutral);
      return (byRider ? 'You cancelled' : 'Customer cancelled', Tone.neutral);
    case 'no_rider_found':
      return ('No rider found', Tone.neutral);
    case 'completed':
      if (payments.any((p) => p['status'] == 'refunded')) return ('Refunded', Tone.waiting);
      if (payments.any((p) => p['status'] == 'paid')) return null;
      return ('Payment due', Tone.waiting);
    case 'requested':
      return ('Looking for a rider', Tone.good);
    default:
      return ('On now', Tone.solid);
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.ride, required this.asRider});
  final Map<String, dynamic> ride;
  final bool asRider;

  @override
  Widget build(BuildContext context) {
    final r = ride;
    final mineAsRider = asRider && r['rider_id'] == supabase.auth.currentUser!.id;
    final status = r['status'] as String;
    final ended = status == 'cancelled' || status == 'no_rider_found';
    final fare = ended ? 0 : (r['fare_final'] ?? r['fare_estimate']);
    final shown = mineAsRider && status == 'completed' ? r['rider_amount'] : fare;
    final badge = tripBadge(r, asRider: mineAsRider);
    final at = localTime(r['started_at'] ?? r['created_at']);
    final from = '${r['pickup_address'] ?? 'Pickup'}', to = '${r['dropoff_address'] ?? 'Drop-off'}';

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ReceiptScreen(ride: r, asRider: mineAsRider)),
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))),
        child: largeText(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _words(from, to, at, ended, mineAsRider),
                const SizedBox(height: 6),
                _money(shown, fare, ended, mineAsRider, status, badge, CrossAxisAlignment.start),
              ])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _words(from, to, at, ended, mineAsRider)),
                const SizedBox(width: 12),
                _money(shown, fare, ended, mineAsRider, status, badge, CrossAxisAlignment.end),
              ]),
      ),
    );
  }

  Widget _words(String from, String to, DateTime? at, bool ended, bool mineAsRider) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(asRider ? '$from to $to' : to, style: OkadaText.row, maxLines: 3, overflow: TextOverflow.ellipsis),
        if (!asRider) Text('From $from', style: OkadaText.small, maxLines: 2, overflow: TextOverflow.ellipsis),
        Text(
          asRider
              ? [
                  if (at != null) clock(at),
                  if (!ended) km(toDouble(ride['distance_km'])),
                  if (!mineAsRider) 'you were the customer',
                ].join(', ')
              : whenLabel(ride['created_at']),
          style: OkadaText.small,
        ),
      ]);

  Widget _money(Object? shown, Object? fare, bool ended, bool mineAsRider, String status, (String, Tone)? badge,
          CrossAxisAlignment align) =>
      Column(crossAxisAlignment: align, children: [
        Text(cedi(shown), style: ended ? OkadaText.money.copyWith(color: OkadaColors.muted) : OkadaText.money),
        if (mineAsRider && status == 'completed') Text('Fare ${amount(fare)}', style: OkadaText.small),
        if (badge != null) ...[const SizedBox(height: 5), StatusBadge(badge.$1, tone: badge.$2)],
      ]);
}
