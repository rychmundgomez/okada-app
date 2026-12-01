import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';

/// Admin: overview numbers, open complaints, and rider management.
class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Complaints'),
            Tab(text: 'Riders'),
          ]),
        ),
        body: const TabBarView(children: [
          _OverviewTab(),
          _ComplaintsTab(),
          _RidersTab(),
        ]),
      ),
    );
  }
}

// -------------------------------------------------------------- Overview

class _OverviewTab extends StatefulWidget {
  const _OverviewTab();

  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab> {
  late Future<Map<String, dynamic>> _data = _load();

  Future<Map<String, dynamic>> _load() async {
    final daily = await supabase.from('admin_daily_stats').select().order('day', ascending: false).limit(30);
    final riders = await supabase.from('riders').select('status, is_online');
    final openComplaints = await supabase.from('complaints').select('id').neq('status', 'resolved');
    return {
      'daily': List<Map<String, dynamic>>.from(daily),
      'riders': List<Map<String, dynamic>>.from(riders),
      'complaints': (openComplaints as List).length,
    };
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => setState(() => _data = _load()),
      child: FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Could not load stats.'))),
            ]);
          }
          final daily = snap.data!['daily'] as List<Map<String, dynamic>>;
          final riders = snap.data!['riders'] as List<Map<String, dynamic>>;
          final today = DateTime.now().toIso8601String().substring(0, 10);
          final todayRow = daily.where((d) => '${d['day']}' == today).firstOrNull;

          num sum(String key) => daily.fold<num>(0, (a, d) => a + (num.tryParse('${d[key]}') ?? 0));

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _Section('Today'),
              _tiles([
                _Stat('Trips', '${todayRow?['completed_rides'] ?? 0}'),
                _Stat('Fares', cedi(todayRow?['gross_fares'] ?? 0)),
                _Stat('Commission', cedi(todayRow?['commission'] ?? 0)),
              ]),
              _Section('Last 30 days'),
              _tiles([
                _Stat('Trips', '${sum('completed_rides').toInt()}'),
                _Stat('Fares', cedi(sum('gross_fares'))),
                _Stat('Commission', cedi(sum('commission'))),
              ]),
              _Section('Riders'),
              _tiles([
                _Stat('Online now', '${riders.where((r) => r['is_online'] == true).length}'),
                _Stat('Approved', '${riders.where((r) => r['status'] == 'approved').length}'),
                _Stat('Pending', '${riders.where((r) => r['status'] == 'pending').length}'),
              ]),
              _Section('Support'),
              _tiles([_Stat('Open complaints', '${snap.data!['complaints']}')]),
            ],
          );
        },
      ),
    );
  }

  Widget _tiles(List<_Stat> stats) => Row(
        children: [
          for (final s in stats)
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                  child: Column(children: [
                    Text(s.value, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
                    const SizedBox(height: 4),
                    Text(s.label, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
                  ]),
                ),
              ),
            ),
        ],
      );
}

class _Stat {
  _Stat(this.label, this.value);
  final String label;
  final String value;
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

// ------------------------------------------------------------ Complaints

class _ComplaintsTab extends StatefulWidget {
  const _ComplaintsTab();

  @override
  State<_ComplaintsTab> createState() => _ComplaintsTabState();
}

class _ComplaintsTabState extends State<_ComplaintsTab> {
  late Future<List<Map<String, dynamic>>> _items = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase
        .from('complaints')
        .select('id, ride_id, category, description, status, against_id, created_at, '
            'reporter:profiles!complaints_reporter_id_fkey(full_name, phone), '
            'against:profiles!complaints_against_id_fkey(full_name, phone)')
        .neq('status', 'resolved')
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  void _reload() => setState(() => _items = _load());

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<String?> _ask(String title) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, maxLines: 3),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Confirm')),
        ],
      ),
    );
  }

  Future<void> _resolve(Map<String, dynamic> c) async {
    final notes = await _ask('Resolution notes');
    if (notes == null) return;
    try {
      await supabase.from('complaints').update({
        'status': 'resolved',
        'resolution_notes': notes,
        'resolved_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', c['id']);
      _reload();
    } catch (_) {
      _toast('Could not resolve the complaint.');
    }
  }

  Future<void> _suspend(Map<String, dynamic> c) async {
    final reason = await _ask('Reason for suspending this user');
    if (reason == null) return;
    try {
      await supabase.rpc('set_user_suspended', params: {
        'p_user_id': c['against_id'],
        'p_suspended': true,
        'p_reason': reason,
      });
      _toast('User suspended.');
    } catch (_) {
      _toast('Could not suspend the user.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Could not load complaints.'))),
            ]);
          }
          final items = snap.data!;
          if (items.isEmpty) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No open complaints.'))),
            ]);
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final c = items[i];
              final reporter = c['reporter'] as Map<String, dynamic>?;
              final against = c['against'] as Map<String, dynamic>?;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${c['category']}', style: Theme.of(context).textTheme.titleSmall),
                      Text(shortDate(c['created_at'] as String?), style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 8),
                      Text('${c['description']}'),
                      const SizedBox(height: 8),
                      Text('From: ${reporter?['full_name'] ?? '-'} ${reporter?['phone'] ?? ''}'),
                      Text('Against: ${against?['full_name'] ?? '-'} ${against?['phone'] ?? ''}'),
                      Row(children: [
                        TextButton(onPressed: () => _resolve(c), child: const Text('Resolve')),
                        if (c['against_id'] != null)
                          TextButton(onPressed: () => _suspend(c), child: const Text('Suspend user')),
                      ]),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- Riders

class _RidersTab extends StatefulWidget {
  const _RidersTab();

  @override
  State<_RidersTab> createState() => _RidersTabState();
}

class _RidersTabState extends State<_RidersTab> {
  late Future<List<Map<String, dynamic>>> _items = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase
        .from('riders')
        .select('id, status, is_online, plate_number, rating_avg, rating_count, '
            'profiles!riders_id_fkey(full_name, phone, is_suspended)')
        .inFilter('status', ['approved', 'suspended'])
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  void _reload() => setState(() => _items = _load());

  Future<void> _toggle(Map<String, dynamic> rider, bool suspend) async {
    try {
      await supabase.rpc('set_user_suspended', params: {
        'p_user_id': rider['id'],
        'p_suspended': suspend,
        'p_reason': suspend ? 'Suspended by admin' : 'Reinstated by admin',
      });
      _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not update the rider.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Could not load riders.'))),
            ]);
          }
          final items = snap.data!;
          if (items.isEmpty) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No approved riders yet.'))),
            ]);
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = items[i];
              final p = r['profiles'] as Map<String, dynamic>?;
              final suspended = p?['is_suspended'] == true;
              final count = int.tryParse('${r['rating_count']}') ?? 0;
              return ListTile(
                title: Text(p?['full_name'] ?? 'Rider'),
                subtitle: Text('${p?['phone'] ?? ''} · ${r['plate_number'] ?? ''}\n'
                    '${count == 0 ? 'No ratings yet' : '★ ${r['rating_avg']} ($count)'}'
                    '${r['is_online'] == true ? ' · Online' : ''}'),
                isThreeLine: true,
                trailing: TextButton(
                  onPressed: () => _toggle(r, !suspended),
                  child: Text(suspended ? 'Reinstate' : 'Suspend'),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
