import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.asRider ? 'My trips' : 'My rides')),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _rides,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(children: const [
                Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Could not load rides.'))),
              ]);
            }
            final rides = snap.data!;
            if (rides.isEmpty) {
              return ListView(children: const [
                Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No rides yet.'))),
              ]);
            }

            final completed = rides.where((r) => r['status'] == 'completed').toList();
            final earned = completed
                .where((r) => r['rider_id'] == _uid)
                .fold<num>(0, (sum, r) => sum + (num.tryParse('${r['rider_amount']}') ?? 0));
            final spent = completed
                .where((r) => r['customer_id'] == _uid)
                .fold<num>(0, (sum, r) => sum + (num.tryParse('${r['fare_final']}') ?? 0));

            return ListView.separated(
              itemCount: rides.length + 1,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                if (i == 0) {
                  return ListTile(
                    title: Text('${completed.length} completed'),
                    subtitle: Text(widget.asRider ? 'Total earned ${cedi(earned)}' : 'Total spent ${cedi(spent)}'),
                  );
                }
                final r = rides[i - 1];
                final status = r['status'] as String;
                final isRiderSide = r['rider_id'] == _uid;
                final amount = status == 'completed'
                    ? cedi(isRiderSide ? r['rider_amount'] : r['fare_final'])
                    : cedi(r['fare_estimate']);
                return ListTile(
                  title: Text(r['dropoff_address'] ?? 'Trip'),
                  subtitle: Text('${shortDate(r['created_at'] as String?)}\n${_statusLabel(status)}'),
                  isThreeLine: true,
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(amount, style: TextStyle(color: _statusColor(status), fontWeight: FontWeight.w600)),
                      if (isRiderSide && status == 'completed')
                        const Text('earned', style: TextStyle(fontSize: 11)),
                    ],
                  ),
                  onTap: () => _details(r),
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
            Text('Ride details', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(shortDate(r['created_at'] as String?)),
            Text('From: ${r['pickup_address'] ?? '-'}'),
            Text('To: ${r['dropoff_address'] ?? '-'}'),
            Text('Status: ${r['status']}'),
            Text('Fare: ${cedi(r['fare_final'] ?? r['fare_estimate'])}'),
            if (isRiderSide && r['status'] == 'completed') ...[
              Text('OKADA commission: ${cedi(r['commission_amount'])}'),
              Text('You earned: ${cedi(r['rider_amount'])}'),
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
