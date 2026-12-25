import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/ui.dart';

/// Sends a complaint about one ride to the OKADA team.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.ride, required this.asRider});
  final Map<String, dynamic> ride;
  final bool asRider;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  static const _other = 'Something else';
  static const _fromCustomer = [
    'Unsafe riding',
    'No helmet for me',
    'I was asked to pay more',
    'Lost item',
    'Payment problem',
    _other,
  ];
  static const _fromRider = ['Unsafe customer', 'Refused to wear a helmet', 'Payment problem', 'Lost item', _other];

  late final List<String> _reasons = widget.asRider ? _fromRider : _fromCustomer;
  late String _reason = _reasons.first;
  final _more = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _more.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _more.text.trim();
    if (_reason == _other && text.length < 5) {
      setState(() => _error = 'Tell us what happened.');
      return;
    }
    final ride = widget.ride;
    final against = widget.asRider ? ride['customer_id'] : ride['rider_id'];
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.from('complaints').insert({
        'ride_id': ride['id'],
        if (against != null) 'against_id': against,
        'category': _reason,
        'description': text.isEmpty ? _reason : text,
      });
      _sent = true;
    } catch (_) {
      _error = 'Could not send your report. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ride;
    if (_sent) {
      return PinnedPage(
        header: const TopBar(),
        actions: [AppButton('Done', onPressed: () => Navigator.of(context).pop())],
        children: [
          const Align(alignment: Alignment.centerLeft, child: AppIcon('circle-check', size: 44)),
          const SizedBox(height: 16),
          Text('We have your report', style: OkadaText.h2),
          const SizedBox(height: 12),
          Text('Our team will read it and look into this trip.', style: OkadaText.bodyMuted),
          const SizedBox(height: 20),
          const Divider(),
          ValueRow('Trip', rideRef(r['id'])),
          ValueRow('Problem', _reason),
        ],
      );
    }
    final when = whenLabel(r['completed_at'] ?? r['created_at']);
    return PinnedPage(
      header: const TopBar(title: 'Report a problem'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      actions: [AppButton('Send report', busy: _busy, onPressed: _send)],
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: OkadaColors.quiet, borderRadius: BorderRadius.circular(kButtonRadius)),
          child: Row(children: [
            const AppIcon('route', size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${r['pickup_address'] ?? 'Pickup'} to ${r['dropoff_address'] ?? 'drop-off'}'
                '${when.isEmpty ? '' : ', ${when.replaceFirst('Today,', 'today')}'}',
                style: archivo(15, height: 1.4),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 20),
        Text('What happened?', style: OkadaText.section),
        const SizedBox(height: 12),
        for (final reason in _reasons)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: ChoiceTile(
              label: reason,
              selected: reason == _reason,
              onTap: () => setState(() {
                _reason = reason;
                _error = null;
              }),
            ),
          ),
        const SizedBox(height: 10),
        LabeledField(
          label: 'Tell us more',
          child: TextField(
            controller: _more,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
          ),
        ),
        ErrorLine(_error),
      ],
    );
  }
}
