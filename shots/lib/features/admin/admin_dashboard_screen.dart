import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/okada_map.dart';
import '../../core/ui.dart';

class _Live {
  int onTheRoad = 0;
  int free = 0;
  int online = 0;
  int completedToday = 0;
  num faresToday = 0;
  num commissionToday = 0;
  int openComplaints = 0;
  Object? oldestComplaint;
  int waitingRiders = 0;
  Object? oldestRider;
  int unpaidTrips = 0;
  num unpaidTotal = 0;
  int monthTrips = 0;
  num monthFares = 0;
  num monthCommission = 0;
  final List<({LatLng at, bool busy, String id})> riders = [];
}

/// Admin: what is happening now, and what needs attention.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, required this.onOpenTab});

  /// Opens another admin tab: 2 = Documents, 3 = Complaints.
  final ValueChanged<int> onOpenTab;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late Future<_Live> _data = _load();

  Future<_Live> _load() async {
    final live = _Live();
    final today = dateOnly(DateTime.now()).toUtc().toIso8601String();
    final monthAgo = DateTime.now().subtract(const Duration(days: 29)).toIso8601String().substring(0, 10);
    final results = await Future.wait<List<Map<String, dynamic>>>([
      supabase.from('rides').select('rider_id').inFilter('status', ['assigned', 'arriving', 'in_progress']),
      supabase.from('riders').select('id, status, is_online, created_at').order('created_at'),
      supabase
          .from('rides')
          .select('fare_final, commission_amount')
          .eq('status', 'completed')
          .gte('completed_at', today),
      supabase.from('complaints').select('created_at').neq('status', 'resolved').order('created_at'),
      supabase
          .from('rides')
          .select('fare_final, payments(status)')
          .eq('status', 'completed')
          .order('completed_at', ascending: false)
          .limit(200),
      supabase.from('rider_locations').select('rider_id, lat, lng, updated_at'),
      supabase.from('admin_daily_stats').select().gte('day', monthAgo),
    ]);

    final busy = {for (final r in results[0]) r['rider_id']};
    live.onTheRoad = results[0].length;
    final onlineIds = <Object?>{};
    for (final r in results[1]) {
      if (r['status'] == 'approved' && r['is_online'] == true) onlineIds.add(r['id']);
      if (r['status'] == 'pending') {
        live.waitingRiders++;
        live.oldestRider ??= r['created_at'];
      }
    }
    live.online = onlineIds.length;
    live.free = onlineIds.difference(busy).length;
    live.completedToday = results[2].length;
    for (final r in results[2]) {
      live.faresToday += toDouble(r['fare_final']) ?? 0;
      live.commissionToday += toDouble(r['commission_amount']) ?? 0;
    }
    live.openComplaints = results[3].length;
    if (results[3].isNotEmpty) live.oldestComplaint = results[3].first['created_at'];
    for (final r in results[4]) {
      final payments = r['payments'] as List? ?? const [];
      if (payments.any((p) => p['status'] == 'paid' || p['status'] == 'refunded')) continue;
      live.unpaidTrips++;
      live.unpaidTotal += toDouble(r['fare_final']) ?? 0;
    }
    for (final r in results[5]) {
      final at = latLngOf(r);
      final id = r['rider_id'];
      if (at == null || !(onlineIds.contains(id) || busy.contains(id))) continue;
      live.riders.add((at: at, busy: busy.contains(id), id: '$id'));
    }
    for (final r in results[6]) {
      live.monthTrips += int.tryParse('${r['completed_rides']}') ?? 0;
      live.monthFares += toDouble(r['gross_fares']) ?? 0;
      live.monthCommission += toDouble(r['commission']) ?? 0;
    }
    return live;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _data = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return PinnedPage(
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('Live now', style: OkadaText.h1),
        const SizedBox(height: 4),
        Text('${weekday(now)} ${longDate(now)}, ${clock(now)}. Pull down to update.', style: OkadaText.small),
        const SizedBox(height: 18),
        FutureBuilder<_Live>(
          future: _data,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Skeleton(width: 120),
                SizedBox(height: 10),
                Skeleton(width: 70, height: 50),
                SizedBox(height: 20),
                Skeleton(height: 60),
                SizedBox(height: 20),
                SkeletonList(rows: 4),
              ]);
            }
            if (snap.hasError) return EmptyState.error('Could not load the numbers', _reload);
            return _body(snap.data!);
          },
        ),
      ],
    );
  }

  Widget _body(_Live d) {
    final share =
        d.faresToday > 0 ? '${percent(d.commissionToday / d.faresToday)} of ${cedi(d.faresToday)}' : 'No fares yet';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Trips on the road', style: archivo(15, color: OkadaColors.muted, height: 1.3)),
      Text('${d.onTheRoad}', style: archivo(56, weight: 800, width: 114, height: 1.1, tabular: true)),
      const SizedBox(height: 14),
      StatRow([
        StatCell('Riders free', '${d.free}', note: '${d.online} online'),
        StatCell('Completed today', '${d.completedToday}'),
      ]),
      const SizedBox(height: 14),
      StatCell('Commission today', cedi(d.commissionToday), note: share),
      const SizedBox(height: 22),
      Text('Riders and trips', style: OkadaText.section),
      const SizedBox(height: 10),
      ClipRRect(
        borderRadius: BorderRadius.circular(kButtonRadius),
        child: SizedBox(
          height: 220,
          child: OkadaMap(
            center: kHo,
            zoom: 13,
            fit: [for (final r in d.riders) r.at],
            markers: {
              for (final r in d.riders)
                OkadaPins.rider(r.at, id: r.id, title: r.busy ? 'On a trip' : 'Free', alpha: r.busy ? 1 : 0.55),
            },
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        d.riders.isEmpty ? 'No rider is online now.' : 'Dark pins are on a trip. Light pins are free.',
        style: OkadaText.small,
      ),
      const SizedBox(height: 22),
      Text('Needs you', style: OkadaText.section),
      const SizedBox(height: 4),
      if (d.openComplaints == 0 && d.waitingRiders == 0 && d.unpaidTrips == 0)
        const ListRow(icon: 'circle-check', title: 'Nothing is waiting', divider: false),
      if (d.openComplaints > 0)
        ListRow(
          icon: 'message-square-warning',
          title: '${d.openComplaints} open ${d.openComplaints == 1 ? 'complaint' : 'complaints'}',
          subtitle: 'Oldest: ${ageLabel(d.oldestComplaint)}',
          onTap: () => widget.onOpenTab(3),
        ),
      if (d.waitingRiders > 0)
        ListRow(
          icon: 'file-search',
          title: '${d.waitingRiders} ${d.waitingRiders == 1 ? 'rider' : 'riders'} waiting for checks',
          subtitle: 'Oldest: ${ageLabel(d.oldestRider)}',
          onTap: () => widget.onOpenTab(2),
        ),
      if (d.unpaidTrips > 0)
        ListRow(
          icon: 'wallet-cards',
          title: '${d.unpaidTrips} ${d.unpaidTrips == 1 ? 'payment' : 'payments'} not confirmed',
          subtitle: '${cedi(d.unpaidTotal)} in total',
        ),
      const SizedBox(height: 22),
      Text('Last 30 days', style: OkadaText.section),
      ValueRow('Trips', '${d.monthTrips}'),
      ValueRow('Fares', cedi(d.monthFares)),
      ValueRow('Commission', cedi(d.monthCommission), divider: false),
    ]);
  }
}
