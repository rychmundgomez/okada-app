import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// Past rides for the signed-in user, with a "Report a problem" action.
/// [asRider] only changes the wording and which total is shown.
class RideHistoryScreen extends StatefulWidget {
  const RideHistoryScreen({super.key, required this.asRider});
  final bool asRider;

  @override
  State<RideHistoryScreen> createState() => _RideHistoryScreenState();
}

class _RideHistoryScreenState extends State<RideHistoryScreen> {
  String get _uid => supabase.auth.currentUser!.id;
  late Future<List<Map<String, dynamic>>> _rides = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase
        .from('rides')
        .select('id, status, pickup_address, dropoff_address, fare_estimate, fare_final, '
            'rider_amount, commission_amount, created_at, customer_id, rider_id')
        .or('customer_id.eq.$_uid,rider_id.eq.$_uid')
        .order('created_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  void _reload() => setState(() => _rides = _load());

  Color _statusColor(String s) => switch (s) {
        'completed' => OkadaColors.moss,
        'cancelled' || 'no_rider_found' => OkadaColors.danger,
        _ => OkadaColors.ochre,
      };

  String _statusLabel(String s) => switch (s) {
        'no_rider_found' => 'No rider found',
        'in_progress' => 'In progress',
        _ => s[0].toUpperCase() + s.substring(1),
      };

  Future<void> _details(Map<String, dynamic> ride) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RideDetailsSheet(ride: ride, uid: _uid),
    );
  }

  IconData _statusIcon(String s) => switch (s) {
        'completed' => Icons.check_circle_outline,
        'cancelled' || 'no_rider_found' => Icons.cancel_outlined,
        _ => Icons.schedule,
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.asRider ? 'Trips' : 'Rides')),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _rides,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return ListView(physics: const NeverScrollableScrollPhysics(), children: const [
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Skeleton(width: 90, height: 14),
                    SizedBox(height: 10),
                    Skeleton(width: 180, height: 36),
                  ]),
                ),
                SkeletonList(),
              ]);
            }
            if (snap.hasError) {
              return ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(children: [
                    const Icon(Icons.cloud_off_outlined, size: 40, color: OkadaColors.clay),
                    const SizedBox(height: 12),
                    Text('Could not load rides.', style: t.titleMedium),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _reload, child: const Text('Try again')),
                  ]),
                ),
              ]);
            }
            final rides = snap.data!;
            if (rides.isEmpty) {
              return ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(children: [
                    const Icon(Icons.two_wheeler, size: 44, color: OkadaColors.clay),
                    const SizedBox(height: 12),
                    Text('No rides yet', style: t.titleMedium),
                  ]),
                ),
              ]);
            }

            final completed = rides.where((r) => r['status'] == 'completed').toList();
            final earned = completed
                .where((r) => r['rider_id'] == _uid)
                .fold<num>(0, (sum, r) => sum + (num.tryParse('${r['rider_amount']}') ?? 0));
            final spent = completed
                .where((r) => r['customer_id'] == _uid)
                .fold<num>(0, (sum, r) => sum + (num.tryParse('${r['fare_final']}') ?? 0));

            return ListView.builder(
              itemCount: rides.length + 1,
              itemBuilder: (_, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.asRider ? 'Total earned' : 'Total spent',
                          style: t.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
                      Text(cedi(widget.asRider ? earned : spent),
                          style: t.displaySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                      Text('${completed.length} completed',
                          style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                    ]),
                  );
                }
                final r = rides[i - 1];
                final status = r['status'] as String;
                final isRiderSide = r['rider_id'] == _uid;
                final amount = status == 'completed'
                    ? cedi(isRiderSide ? r['rider_amount'] : r['fare_final'])
                    : cedi(r['fare_estimate']);
                return InkWell(
                  onTap: () => _details(r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Row(children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: OkadaColors.oat),
                        child: const Icon(Icons.two_wheeler, color: OkadaColors.ink),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(r['dropoff_address'] ?? 'Trip',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                          const SizedBox(height: 2),
                          Text(shortDate(r['created_at'] as String?),
                              style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(amount,
                            style: t.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                        const SizedBox(height: 4),
                        StatusPill(label: _statusLabel(status), color: _statusColor(status), icon: _statusIcon(status)),
                      ]),
                    ]),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _RideDetailsSheet extends StatefulWidget {
  const _RideDetailsSheet({required this.ride, required this.uid});
  final Map<String, dynamic> ride;
  final String uid;

  @override
  State<_RideDetailsSheet> createState() => _RideDetailsSheetState();
}

class _RideDetailsSheetState extends State<_RideDetailsSheet> {
  static const _categories = ['Safety concern', 'Overcharged', 'Rude behaviour', 'Payment problem', 'Other'];
  String _category = _categories.first;
  final _description = TextEditingController();
  bool _reporting = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_description.text.trim().length < 5) {
      setState(() => _message = 'Please describe what happened.');
      return;
    }
    final ride = widget.ride;
    final against = ride['customer_id'] == widget.uid ? ride['rider_id'] : ride['customer_id'];
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await supabase.from('complaints').insert({
        'ride_id': ride['id'],
        if (against != null) 'against_id': against,
        'category': _category,
        'description': _description.text.trim(),
      });
      _message = 'Thank you. Our team will review your report.';
      _reporting = false;
    } catch (_) {
      _message = 'Could not send your report. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ride;
    final isRiderSide = r['rider_id'] == widget.uid;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ride details', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(shortDate(r['created_at'] as String?),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
            const SizedBox(height: 14),
            RouteRows(pickup: '${r['pickup_address'] ?? '-'}', dropoff: '${r['dropoff_address'] ?? '-'}'),
            const SizedBox(height: 8),
            InfoRow(icon: Icons.info_outline, title: 'Status', value: '${r['status']}'.replaceAll('_', ' ')),
            InfoRow(icon: Icons.payments_outlined, title: 'Fare', value: cedi(r['fare_final'] ?? r['fare_estimate'])),
            if (isRiderSide && r['status'] == 'completed') ...[
              InfoRow(icon: Icons.percent, title: 'OKADA commission', value: cedi(r['commission_amount'])),
              InfoRow(icon: Icons.account_balance_wallet_outlined, title: 'You earned', value: cedi(r['rider_amount'])),
            ],
            const Divider(height: 24),
            if (_message != null)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_message!)),
            if (!_reporting)
              OutlinedButton.icon(
                icon: const Icon(Icons.flag_outlined),
                label: const Text('Report a problem'),
                onPressed: () => setState(() {
                  _reporting = true;
                  _message = null;
                }),
              )
            else ...[
              DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'What went wrong?', border: OutlineInputBorder()),
                items: [for (final c in _categories) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setState(() => _category = v ?? _category),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Describe the problem', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _busy ? null : _submit, child: const Text('Send report')),
            ],
          ],
        ),
      ),
    );
  }
}
