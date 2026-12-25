import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/ui.dart';
import '../rider/rider_repository.dart';
import 'rider_approvals_screen.dart';

const _riderColumns = 'id, status, is_online, plate_number, vehicle_make, vehicle_color, rating_avg, rating_count, '
    'created_at, approved_at, profiles!riders_id_fkey(full_name, phone, is_suspended)';

(String, Tone) _riderState(Map<String, dynamic> r) {
  if (r['status'] == 'suspended' || (r['profiles'] as Map?)?['is_suspended'] == true) return ('Suspended', Tone.alert);
  return switch (r['status']) {
    'pending' => ('Waiting', Tone.waiting),
    'rejected' => ('Rejected', Tone.alert),
    _ => r['is_online'] == true ? ('Online', Tone.good) : ('Offline', Tone.neutral),
  };
}

/// Admin: every rider, with a search and simple filters.
class AdminRidersScreen extends StatefulWidget {
  const AdminRidersScreen({super.key});

  @override
  State<AdminRidersScreen> createState() => _AdminRidersScreenState();
}

class _AdminRidersScreenState extends State<AdminRidersScreen> {
  static const _filters = ['All', 'Approved', 'Waiting', 'Suspended'];
  final _search = TextEditingController();
  int _filter = 0;
  late Future<List<Map<String, dynamic>>> _items = _load();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase.from('riders').select(_riderColumns).order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _items = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  bool _matches(Map<String, dynamic> r) {
    final state = _riderState(r).$1;
    final inFilter = switch (_filter) {
      1 => r['status'] == 'approved' && state != 'Suspended',
      2 => r['status'] == 'pending',
      3 => state == 'Suspended',
      _ => true,
    };
    final q = _search.text.trim().toLowerCase();
    if (!inFilter || q.isEmpty) return inFilter;
    final p = r['profiles'] as Map<String, dynamic>?;
    final digits = q.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp('^0'), '');
    return '${p?['full_name'] ?? ''} ${r['plate_number'] ?? ''}'.toLowerCase().contains(q) ||
        (digits.length > 2 && '${p?['phone'] ?? ''}'.contains(digits));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _items,
      builder: (context, snap) {
        final loading = snap.connectionState != ConnectionState.done;
        final all = snap.data ?? const <Map<String, dynamic>>[];
        int count(String state) => all.where((r) => _riderState(r).$1 == state).length;
        final approved = all.where((r) => r['status'] == 'approved' && _riderState(r).$1 != 'Suspended').length;
        final shown = all.where(_matches).toList();
        return PinnedPage(
          onRefresh: _reload,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: [
            Text('Riders', style: OkadaText.h1),
            if (!loading && !snap.hasError) ...[
              const SizedBox(height: 4),
              Text('$approved approved, ${count('Waiting')} waiting, ${count('Suspended')} suspended',
                  style: OkadaText.small),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _search,
              style: OkadaText.body,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Name, plate or phone',
                prefixIcon: Padding(
                  padding: EdgeInsets.only(left: 14, right: 10),
                  child: AppIcon('search', size: 22, color: OkadaColors.muted),
                ),
                prefixIconConstraints: BoxConstraints(),
              ),
            ),
            const SizedBox(height: 6),
            UnderlineTabs(labels: _filters, index: _filter, onTap: (i) => setState(() => _filter = i)),
            if (loading)
              const SkeletonList()
            else if (snap.hasError)
              EmptyState.error('Could not load riders', _reload)
            else if (shown.isEmpty)
              EmptyState(icon: 'motorbike', title: all.isEmpty ? 'No riders yet' : 'No rider matches')
            else
              for (final r in shown) _row(r),
          ],
        );
      },
    );
  }

  Widget _row(Map<String, dynamic> r) {
    final p = r['profiles'] as Map<String, dynamic>?;
    final name = personName(p?['full_name'], fallback: 'No name');
    final (label, tone) = _riderState(r);
    final ratings = int.tryParse('${r['rating_count']}') ?? 0;
    return InkWell(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => r['status'] == 'pending' ? RiderReviewScreen(rider: r) : RiderProfileScreen(rider: r),
        ));
        if (mounted) _reload();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))),
        child: Row(children: [
          Avatar(name: name, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: OkadaText.row.copyWith(color: OkadaColors.forest)),
              Text(
                [
                  '${r['plate_number'] ?? ''}',
                  ratings == 0 ? 'no ratings' : '${(toDouble(r['rating_avg']) ?? 0).toStringAsFixed(1)} rating',
                ].where((e) => e.isNotEmpty).join(' · '),
                style: OkadaText.small,
              ),
            ]),
          ),
          const SizedBox(width: 10),
          StatusBadge(label, tone: tone),
        ]),
      ),
    );
  }
}

/// Admin: one rider's numbers, papers, latest trips and suspension.
class RiderProfileScreen extends StatefulWidget {
  const RiderProfileScreen({super.key, required this.rider});
  final Map<String, dynamic> rider;

  @override
  State<RiderProfileScreen> createState() => _RiderProfileScreenState();
}

class _RiderProfileScreenState extends State<RiderProfileScreen> {
  static const _reasons = [
    'Unsafe riding',
    'No helmet for passenger',
    'Asked for more money',
    'Papers ended',
    'Something else'
  ];

  late Map<String, dynamic> _rider = widget.rider;
  late Future<(List<Map<String, dynamic>>, Map<String, Map<String, dynamic>>)> _data = _load();
  bool _busy = false;

  String get _id => _rider['id'] as String;

  Future<(List<Map<String, dynamic>>, Map<String, Map<String, dynamic>>)> _load() async {
    final rides = await supabase
        .from('rides')
        .select('id, status, pickup_address, dropoff_address, distance_km, fare_estimate, fare_final, rider_amount, '
            'cancel_reason, created_at, completed_at')
        .eq('rider_id', _id)
        .order('created_at', ascending: false)
        .limit(500);
    final docs = await supabase
        .from('rider_documents')
        .select('type, status, reviewed_at, created_at')
        .eq('rider_id', _id)
        .order('created_at', ascending: false);
    final latest = <String, Map<String, dynamic>>{};
    for (final d in docs) {
      latest.putIfAbsent(d['type'] as String, () => d);
    }
    return (List<Map<String, dynamic>>.from(rides), latest);
  }

  Future<void> _reload() async {
    try {
      final fresh = await supabase.from('riders').select(_riderColumns).eq('id', _id).maybeSingle();
      if (fresh != null) _rider = fresh;
    } catch (_) {}
    if (mounted) {
      setState(() {
        _data = _load();
      });
    }
  }

  Future<void> _setSuspended(bool suspend) async {
    var reason = 'Reinstated by admin';
    if (suspend) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Suspend this rider', style: OkadaText.bar),
              const SizedBox(height: 4),
              Text('The rider goes offline now. Choose a reason.', style: OkadaText.bodyMuted),
              const SizedBox(height: 8),
              for (final r in _reasons)
                ListRow(title: r, onTap: () => Navigator.pop(context, r), divider: r != _reasons.last),
            ]),
          ),
        ),
      );
      if (picked == null) return;
      reason = picked;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await supabase.rpc('set_user_suspended', params: {'p_user_id': _id, 'p_suspended': suspend, 'p_reason': reason});
      await _reload();
    } catch (_) {
      if (mounted) showMessage(context, 'Could not change this rider. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = _rider['profiles'] as Map<String, dynamic>?;
    final name = personName(p?['full_name'], fallback: 'No name');
    final phone = p?['phone'] as String?;
    final since = localTime(_rider['approved_at'] ?? _rider['created_at']);
    final suspended = p?['is_suspended'] == true;
    final ratings = int.tryParse('${_rider['rating_count']}') ?? 0;
    final (state, tone) = _riderState(_rider);

    return PinnedPage(
      header: const TopBar(title: 'Rider'),
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Text(name, style: OkadaText.h2),
        const SizedBox(height: 6),
        Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          StatusBadge(state, tone: tone),
          Text(since == null ? '' : 'Rider since ${monthYear(since)}', style: OkadaText.small),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if ('${_rider['plate_number'] ?? ''}'.isNotEmpty) PlateChip('${_rider['plate_number']}'),
          Text(bikeName(_rider), style: OkadaText.bodyMuted),
        ]),
        const SizedBox(height: 16),
        if (phone != null)
          ButtonPair(
            AppButton('Call', icon: 'phone', kind: ButtonKind.outline, onPressed: () => callPhone(phone)),
            AppButton('Send SMS',
                icon: 'message-square', kind: ButtonKind.outline, onPressed: () => messagePhone(phone)),
          ),
        const SizedBox(height: 20),
        FutureBuilder<(List<Map<String, dynamic>>, Map<String, Map<String, dynamic>>)>(
          future: _data,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const SkeletonList();
            if (snap.hasError) return EmptyState.error('Could not load this rider', _reload);
            final (rides, docs) = snap.data!;
            return _details(rides, docs, ratings);
          },
        ),
        const SizedBox(height: 24),
        Text(suspended ? 'This rider is suspended' : 'Suspend this rider', style: OkadaText.section),
        const SizedBox(height: 4),
        Text(
          suspended
              ? 'The rider cannot go online until you reinstate the account.'
              : 'The rider goes offline and gets no more requests.',
          style: OkadaText.bodyMuted,
        ),
        const SizedBox(height: 12),
        suspended
            ? AppButton('Reinstate rider', busy: _busy, onPressed: () => _setSuspended(false))
            : AppButton(
                'Suspend rider',
                icon: 'ban',
                kind: ButtonKind.dangerOutline,
                busy: _busy,
                onPressed: () => _setSuspended(true),
              ),
      ],
    );
  }

  Widget _details(List<Map<String, dynamic>> rides, Map<String, Map<String, dynamic>> docs, int ratings) {
    final done = rides.where((r) => r['status'] == 'completed').toList();
    final cancelled = rides.where((r) => r['status'] == 'cancelled').length;
    final week = startOfWeek(DateTime.now());
    final thisWeek = done.where((r) => localTime(r['completed_at'])?.isBefore(week) == false).toList();
    final kept = thisWeek.fold<double>(0, (a, r) => a + (toDouble(r['rider_amount']) ?? 0));
    final total = done.length + cancelled;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      StatRow([
        StatCell('Rides', '${done.length}', note: '${thisWeek.length} this week'),
        StatCell(
          'Rating',
          ratings == 0 ? '–' : (toDouble(_rider['rating_avg']) ?? 0).toStringAsFixed(1),
          note: 'From $ratings ${ratings == 1 ? 'rating' : 'ratings'}',
        ),
      ]),
      const SizedBox(height: 14),
      StatRow([
        StatCell('Completed', total == 0 ? '–' : '${(done.length / total * 100).round()}%',
            note: '$cancelled cancelled'),
        StatCell('Rider kept', cedi(kept), note: 'This week'),
      ]),
      const SizedBox(height: 24),
      Text('Papers', style: OkadaText.section),
      const SizedBox(height: 4),
      for (final t in requiredDocTypes)
        ListRow(
          title: docLabels[t]!,
          subtitle: docs[t]?['reviewed_at'] == null
              ? (docs[t] == null ? 'Not added' : 'Waiting for a check')
              : 'Checked ${longDate(localTime(docs[t]!['reviewed_at'])!)}',
          trailing: switch (docs[t]?['status']) {
            'verified' => const StatusBadge('Accepted'),
            'rejected' => const StatusBadge('Not accepted', tone: Tone.alert),
            'pending' => const StatusBadge('Waiting', tone: Tone.waiting),
            _ => const StatusBadge('Missing', tone: Tone.neutral),
          },
        ),
      const SizedBox(height: 10),
      AppButton(
        'Open the photos',
        icon: 'file-search',
        kind: ButtonKind.text,
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RiderReviewScreen(rider: _rider)));
          if (mounted) _reload();
        },
      ),
      const SizedBox(height: 14),
      Text('Recent trips', style: OkadaText.section),
      const SizedBox(height: 4),
      if (rides.isEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text('No trips yet.', style: OkadaText.bodyMuted)),
      for (final r in rides.take(5))
        ListRow(
          title: '${r['pickup_address'] ?? 'Pickup'} to ${r['dropoff_address'] ?? 'drop-off'}',
          subtitle: '${rideRef(r['id'])} · ${whenLabel(r['created_at'])}',
          trailing: r['status'] == 'cancelled'
              ? const StatusBadge('Cancelled', tone: Tone.neutral)
              : Text(cedi(r['fare_final'] ?? r['fare_estimate']), style: OkadaText.money.copyWith(fontSize: 15)),
        ),
    ]);
  }
}
