import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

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
            return const SingleChildScrollView(child: SkeletonList());
          }
          if (snap.hasError) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Could not load stats.'))),
            ]);
          }
          final daily = snap.data!['daily'] as List<Map<String, dynamic>>;
          final riders = snap.data!['riders'] as List<Map<String, dynamic>>;
          final t = Theme.of(context).textTheme;

          String dayKey(DateTime d) => d.toIso8601String().substring(0, 10);
          final now = DateTime.now();
          final byDay = {for (final d in daily) '${d['day']}': d};
          num commissionOn(DateTime d) => num.tryParse('${byDay[dayKey(d)]?['commission'] ?? 0}') ?? 0;
          num fieldOn(DateTime d, String k) => num.tryParse('${byDay[dayKey(d)]?[k] ?? 0}') ?? 0;
          final week = [for (var i = 6; i >= 0; i--) commissionOn(now.subtract(Duration(days: i))).toDouble()];
          final today = now;
          final yesterday = now.subtract(const Duration(days: 1));

          num sum(String key) => daily.fold<num>(0, (a, d) => a + (num.tryParse('${d[key]}') ?? 0));
          int count(bool Function(Map<String, dynamic>) f) => riders.where(f).length;
          final open = snap.data!['complaints'] as int;

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: OkadaColors.card,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: OkadaColors.line),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Commission today', style: t.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
                  const SizedBox(height: 4),
                  Text(cedi(commissionOn(today)),
                      style: t.displaySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  Text('${cedi(commissionOn(yesterday))} yesterday',
                      style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                  const SizedBox(height: 16),
                  Sparkbars(values: week),
                  const SizedBox(height: 6),
                  Text('Last 7 days', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                  const Divider(height: 28),
                  InfoRow(icon: Icons.receipt_long_outlined, title: 'Trips today', value: '${fieldOn(today, 'completed_rides').toInt()}'),
                  InfoRow(icon: Icons.payments_outlined, title: 'Fares today', value: cedi(fieldOn(today, 'gross_fares'))),
                ]),
              ),
              const SizedBox(height: 16),
              _Section('Last 30 days'),
              _group([
                InfoRow(icon: Icons.receipt_long_outlined, title: 'Trips', value: '${sum('completed_rides').toInt()}'),
                InfoRow(icon: Icons.payments_outlined, title: 'Fares', value: cedi(sum('gross_fares'))),
                InfoRow(icon: Icons.percent, title: 'Commission', value: cedi(sum('commission'))),
              ]),
              _Section('Riders'),
              _group([
                InfoRow(icon: Icons.circle_outlined, title: 'Online now', value: '${count((r) => r['is_online'] == true)}'),
                InfoRow(icon: Icons.verified_outlined, title: 'Approved', value: '${count((r) => r['status'] == 'approved')}'),
                InfoRow(icon: Icons.hourglass_top, title: 'Pending approval', value: '${count((r) => r['status'] == 'pending')}'),
              ]),
              _Section('Support'),
              _group([
                InfoRow(
                  icon: open == 0 ? Icons.check_circle_outline : Icons.flag_outlined,
                  title: 'Open complaints',
                  value: '$open',
                ),
              ]),
            ],
          );
        },
      ),
    );
  }

  Widget _group(List<Widget> rows) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: OkadaColors.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: OkadaColors.line),
        ),
        child: Column(children: rows),
      );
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
            return const SingleChildScrollView(child: SkeletonList());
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
              final t = Theme.of(context).textTheme;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        StatusPill(label: '${c['category']}', color: OkadaColors.ochre, icon: Icons.flag_outlined),
                        const Spacer(),
                        Text(shortDate(c['created_at'] as String?),
                            style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                      ]),
                      const SizedBox(height: 10),
                      Text('${c['description']}'),
                      const Divider(height: 24),
                      Text('From ${reporter?['full_name'] ?? '-'}  ${reporter?['phone'] ?? ''}',
                          style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                      Text('Against ${against?['full_name'] ?? '-'}  ${against?['phone'] ?? ''}',
                          style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                      const SizedBox(height: 8),
                      Row(children: [
                        FilledButton(
                          style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
                          onPressed: () => _resolve(c),
                          child: const Text('Resolve'),
                        ),
                        if (c['against_id'] != null) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            style: TextButton.styleFrom(foregroundColor: OkadaColors.danger),
                            onPressed: () => _suspend(c),
                            child: const Text('Suspend user'),
                          ),
                        ],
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
            return const SingleChildScrollView(child: SkeletonList());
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
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, i) {
              final r = items[i];
              final p = r['profiles'] as Map<String, dynamic>?;
              final suspended = p?['is_suspended'] == true;
              final count = int.tryParse('${r['rating_count']}') ?? 0;
              final t = Theme.of(context).textTheme;
              final name = '${p?['full_name'] ?? 'Rider'}';
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                child: Row(children: [
                  Avatar(name: name, size: 48),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: t.titleSmall),
                      Text('${p?['phone'] ?? ''} · ${r['plate_number'] ?? ''}',
                          style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
                      const SizedBox(height: 4),
                      Wrap(spacing: 6, children: [
                        Text(count == 0 ? 'No ratings yet' : '★ ${r['rating_avg']} ($count)', style: t.bodySmall),
                        if (suspended)
                          const StatusPill(label: 'Suspended', color: OkadaColors.danger, icon: Icons.block)
                        else if (r['is_online'] == true)
                          const StatusPill(label: 'Online', color: OkadaColors.moss, icon: Icons.circle),
                      ]),
                    ]),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: suspended ? OkadaColors.moss : OkadaColors.danger,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => _toggle(r, !suspended),
                    child: Text(suspended ? 'Reinstate' : 'Suspend'),
                  ),
                ]),
              );
            },
          );
        },
      ),
    );
  }
}
