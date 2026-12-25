import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/fare.dart';
import '../../core/format.dart';
import '../../core/okada_map.dart';
import '../../core/route_line.dart';
import '../../core/ui.dart';
import 'report_screen.dart';
import 'ride_history_screen.dart' show tripBadge;

/// One past trip: route, times, money and a way to report a problem.
class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({super.key, required this.ride, required this.asRider});
  final Map<String, dynamic> ride;
  final bool asRider;

  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  String? _other;
  Map<String, dynamic>? _fares;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.asRider ? widget.ride['customer_id'] : widget.ride['rider_id'];
    try {
      final results = await Future.wait<Map<String, dynamic>?>([
        if (id != null) supabase.from('profiles').select('full_name').eq('id', id as Object).maybeSingle(),
        supabase.from('fare_settings').select().eq('id', 1).maybeSingle(),
      ]);
      if (!mounted) return;
      setState(() {
        if (id != null) _other = results.first?['full_name'] as String?;
        _fares = results.last;
      });
    } catch (_) {
      // The trip itself is already on screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ride;
    final status = r['status'] as String;
    final done = status == 'completed';
    final ended = status == 'cancelled' || status == 'no_rider_found';
    final total = toDouble(r['fare_final'] ?? r['fare_estimate']) ?? 0;
    final distance = toDouble(r['distance_km']) ?? 0;
    final pickup = latLngOf(r, 'pickup_'), drop = latLngOf(r, 'dropoff_');
    final badge = tripBadge(r, asRider: widget.asRider);
    final started = localTime(r['started_at'] ?? r['created_at']), finished = localTime(r['completed_at']);

    // Prices may have changed since this trip. Only show the parts when they
    // still add up to what was charged.
    final parts = FareParts.of(_fares, distance, toDouble(r['duration_min']) ?? 0);
    final split = !ended && parts != null && !parts.isMinimum && (parts.total - total).abs() < 0.005;

    return PinnedPage(
      header: const TopBar(title: 'Trip receipt'),
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 16),
      actions: [
        AppButton(
          'Report a problem',
          kind: ButtonKind.outline,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ReportScreen(ride: r, asRider: widget.asRider)),
          ),
        ),
      ],
      children: [
        if (pickup != null && drop != null)
          SizedBox(
            height: 220,
            child: IgnorePointer(
              child: OkadaMap(
                center: pickup,
                fit: [pickup, drop],
                lite: true,
                markers: {OkadaPins.pickup(pickup), OkadaPins.dropoff(drop)},
                polylines: routeLine(pickup, drop),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            RouteRows(
              pickup: '${r['pickup_address'] ?? 'Pickup'}',
              dropoff: '${r['dropoff_address'] ?? 'Drop-off'}',
              pickupLabel: started == null ? 'Pickup' : clock(started),
              dropoffLabel: finished == null ? 'Drop-off' : clock(finished),
            ),
            const SizedBox(height: 12),
            const Divider(),
            ValueRow('Date', '${dayLabel(started ?? DateTime.now())}'),
            if (_other != null)
              ValueRow(
                widget.asRider ? 'Customer' : 'Rider',
                widget.asRider ? firstName(_other) : personName(_other),
              ),
            if (ended)
              ValueRow('Charged', cedi(0), strong: true)
            else ...[
              if (widget.asRider && done) ...[
                ValueRow('You keep', cedi(r['rider_amount']), strong: true),
                ValueRow('Fare', cedi(total)),
                ValueRow('OKADA fee, ${percent(r['commission_rate'])}', '– ${cedi(r['commission_amount'])}'),
              ] else ...[
                if (split) ...[
                  ValueRow('Starting fare', cedi(parts.base)),
                  ValueRow(km(distance), cedi(parts.distancePart)),
                  if (parts.perMin > 0) ValueRow('${parts.minutes.round()} min', cedi(parts.timePart)),
                ] else
                  ValueRow('Distance', km(distance)),
                ValueRow(done && badge == null ? 'Total paid' : 'Fare', cedi(total), strong: true),
              ],
            ],
            Container(
              constraints: const BoxConstraints(minHeight: 45),
              child: Row(children: [
                Expanded(child: Text(rideRef(r['id']), style: OkadaText.bodyMuted)),
                if (badge != null)
                  StatusBadge(badge.$1, tone: badge.$2)
                else
                  Text('Mobile Money', style: OkadaText.money),
              ]),
            ),
          ]),
        ),
      ],
    );
  }
}
