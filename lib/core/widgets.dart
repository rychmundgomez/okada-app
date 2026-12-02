import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'theme.dart';

/// 1-5 star rating for the other person on a completed ride.
/// Skips itself (calls [onDone]) if the signed-in user already rated this ride.
class RatePanel extends StatefulWidget {
  const RatePanel({
    super.key,
    required this.rideId,
    required this.rateeId,
    required this.title,
    required this.onDone,
  });

  final String rideId;
  final String rateeId;
  final String title;
  final VoidCallback onDone;

  @override
  State<RatePanel> createState() => _RatePanelState();
}

class _RatePanelState extends State<RatePanel> {
  int _score = 0;
  bool _checking = true;
  bool _busy = false;
  String? _error;
  final _comment = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkExisting();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _checkExisting() async {
    try {
      final row = await supabase
          .from('ratings')
          .select('id')
          .eq('ride_id', widget.rideId)
          .eq('rater_id', supabase.auth.currentUser!.id)
          .maybeSingle();
      if (row != null) {
        widget.onDone();
        return;
      }
    } catch (_) {
      // If the check fails just show the form; the database blocks duplicates.
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.from('ratings').insert({
        'ride_id': widget.rideId,
        'ratee_id': widget.rateeId,
        'score': _score,
        if (_comment.text.trim().isNotEmpty) 'comment': _comment.text.trim(),
      });
      widget.onDone();
      return;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        widget.onDone(); // already rated
        return;
      }
      _error = 'Could not save your rating. Try again.';
    } catch (_) {
      _error = 'Could not save your rating. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) return const SizedBox(height: 40, child: Center(child: CircularProgressIndicator()));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleSmall),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                iconSize: 36,
                icon: Icon(i <= _score ? Icons.star : Icons.star_border, color: OkadaColors.ochre),
                onPressed: _busy ? null : () => setState(() => _score = i),
              ),
          ],
        ),
        TextField(
          controller: _comment,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'Comment (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextButton(onPressed: _busy ? null : widget.onDone, child: const Text('Skip'))),
          Expanded(
            child: FilledButton(
              onPressed: _busy || _score == 0 ? null : _submit,
              child: const Text('Submit'),
            ),
          ),
        ]),
      ],
    );
  }
}
