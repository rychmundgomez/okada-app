import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/ui.dart';

/// Admin: open complaints, oldest first.
class ComplaintsScreen extends StatefulWidget {
  const ComplaintsScreen({super.key});

  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  bool _closed = false;
  late Future<List<Map<String, dynamic>>> _items = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final query = supabase.from('complaints').select(
        'id, ride_id, category, description, status, reporter_id, against_id, created_at, resolution_notes, resolved_at, '
        'reporter:profiles!complaints_reporter_id_fkey(full_name, phone, role), '
        'against:profiles!complaints_against_id_fkey(full_name, phone, role)');
    final rows = _closed
        ? await query.eq('status', 'resolved').order('resolved_at', ascending: false).limit(50)
        : await query.neq('status', 'resolved').order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _items = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  void _show(bool closed) {
    if (closed == _closed) return;
    _closed = closed;
    _reload();
  }

  Future<void> _close(Map<String, dynamic> c) async {
    final notes = await askText(
      context,
      title: 'Write what happened before closing',
      hint: 'What you found and what you did',
      confirm: 'Close complaint',
    );
    if (notes == null) return;
    try {
      await supabase.from('complaints').update({
        'status': 'resolved',
        'resolution_notes': notes,
        'resolved_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', c['id'] as Object);
      _reload();
    } catch (_) {
      if (mounted) showMessage(context, 'Could not close the complaint. Try again.');
    }
  }

  Future<void> _suspend(Map<String, dynamic> c) async {
    final reason = await askText(context, title: 'Why do you suspend this person?', confirm: 'Suspend');
    if (reason == null) return;
    try {
      await supabase.rpc('set_user_suspended', params: {
        'p_user_id': c['against_id'],
        'p_suspended': true,
        'p_reason': reason,
      });
      if (mounted) showMessage(context, 'Suspended.');
    } catch (_) {
      if (mounted) showMessage(context, 'Could not suspend this person. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PinnedPage(
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('Complaints', style: OkadaText.h1),
        const SizedBox(height: 10),
        UnderlineTabs(labels: const ['Open', 'Closed'], index: _closed ? 1 : 0, onTap: (i) => _show(i == 1)),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _items,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const SkeletonList();
            if (snap.hasError) return EmptyState.error('Could not load complaints', _reload);
            final items = snap.data!;
            if (items.isEmpty) {
              return EmptyState(
                icon: 'circle-check',
                title: _closed ? 'No closed complaints' : 'No open complaints',
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final c in items) _item(c)]);
          },
        ),
      ],
    );
  }

  Widget _person(String label, Map<String, dynamic>? p) {
    final phone = p?['phone'] as String?;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: OkadaText.small),
            Text(personName(p?['full_name'], fallback: 'No name'), style: OkadaText.row),
            if (phone != null) Text(phoneLocal(phone), style: OkadaText.small),
          ]),
        ),
        if (phone != null)
          SquareButton(
            icon: 'phone',
            label: 'Call ${personName(p?['full_name'])}',
            onPressed: () => callPhone(phone),
          ),
      ]),
    );
  }

  Widget _item(Map<String, dynamic> c) {
    final reporter = c['reporter'] as Map<String, dynamic>?;
    final against = c['against'] as Map<String, dynamic>?;
    final notes = '${c['resolution_notes'] ?? ''}'.trim();
    final description = '${c['description'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text('${c['category']}', style: OkadaText.section)),
          const SizedBox(width: 10),
          _closed ? const StatusBadge('Closed', tone: Tone.neutral) : const StatusBadge('Open', tone: Tone.waiting),
        ]),
        const SizedBox(height: 2),
        Text(
          [if (c['ride_id'] != null) rideRef(c['ride_id']), whenLabel(c['created_at'])].join(' · '),
          style: OkadaText.small,
        ),
        if (description.isNotEmpty && description != c['category']) ...[
          const SizedBox(height: 10),
          Text(description, style: OkadaText.body),
        ],
        _person(reporter?['role'] == 'rider' ? 'From the rider' : 'From the customer', reporter),
        if (against != null) _person(against['role'] == 'rider' ? 'About the rider' : 'About the customer', against),
        if (_closed && notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('What happened', style: OkadaText.small),
          Text(notes, style: OkadaText.body),
        ],
        if (!_closed) ...[
          const SizedBox(height: 14),
          AppButton('Close complaint', onPressed: () => _close(c)),
          if (c['against_id'] != null) ...[
            const SizedBox(height: 10),
            AppButton(
              against?['role'] == 'rider' ? 'Suspend rider while checking' : 'Suspend customer while checking',
              icon: 'ban',
              kind: ButtonKind.dangerOutline,
              onPressed: () => _suspend(c),
            ),
          ],
        ],
      ]),
    );
  }
}
