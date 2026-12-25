import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../history/report_screen.dart';

/// The trip has ended: the customer sends the fare by Mobile Money and the
/// rider confirms it. The next page opens by itself when that happens.
class PayPage extends StatelessWidget {
  const PayPage({super.key, required this.ride, required this.rider, required this.onRate});
  final Map<String, dynamic> ride;
  final Map<String, dynamic>? rider;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final fare = cedi(ride['fare_final'] ?? ride['fare_estimate']);
    final first = firstName(rider?['full_name'], fallback: 'your rider');
    final phone = rider?['phone'] as String?;
    return PinnedPage(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
      actions: [
        if (phone != null)
          AppButton('Call $first', icon: 'phone', kind: ButtonKind.outline, onPressed: () => callPhone(phone)),
        AppButton('Rate your ride', kind: ButtonKind.text, onPressed: onRate),
      ],
      children: [
        const Illustration('payment', height: 200),
        const SizedBox(height: 26),
        Text('Pay $fare\nto $first', style: OkadaText.h2, textAlign: TextAlign.center),
        const SizedBox(height: 14),
        Text(
          'Send it by Mobile Money to the number $first gives you. Enter your MoMo PIN on your own phone, never in this app.',
          style: OkadaText.bodyMuted,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 22),
        const Divider(),
        ValueRow('To', personName(rider?['full_name'], fallback: 'Your rider')),
        ValueRow('Reference', rideRef(ride['id'])),
        ValueRow('Status', 'Waiting for $first', divider: false),
      ],
    );
  }
}

/// Stars and quick tags after a ride.
class RatePage extends StatefulWidget {
  const RatePage({super.key, required this.ride, required this.rider, required this.paid, required this.onDone});
  final Map<String, dynamic> ride;
  final Map<String, dynamic>? rider;
  final bool paid;
  final VoidCallback onDone;

  @override
  State<RatePage> createState() => _RatePageState();
}

class _RatePageState extends State<RatePage> {
  static const _tags = ['Rode safely', 'Clean helmet', 'On time', 'Knew the way', 'Polite'];
  final Set<String> _picked = {};
  int _score = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    RatingService.alreadyRated(widget.ride['id'] as String).then((done) {
      if (done && mounted) widget.onDone();
    });
  }

  Future<void> _send() async {
    if (_score == 0) {
      setState(() => _error = 'Tap the stars first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await RatingService.save(
      rideId: widget.ride['id'] as String,
      rateeId: widget.ride['rider_id'] as String,
      score: _score,
      comment: _tags.where(_picked.contains).join(', '),
    );
    if (!mounted) return;
    if (error == null) return widget.onDone();
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;
    final first = firstName(widget.rider?['full_name'], fallback: 'your rider');
    final start = localTime(ride['started_at']), end = localTime(ride['completed_at']);
    final minutes = start == null || end == null ? null : end.difference(start).inMinutes.clamp(1, 999);
    final distance = km(toDouble(ride['distance_km']));
    final buttons = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppButton('Send rating', busy: _busy, onPressed: _send),
      const SizedBox(height: 10),
      AppButton('Skip', kind: ButtonKind.text, onPressed: _busy ? null : widget.onDone),
    ]);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kLightStatusBar,
      child: Scaffold(
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              GreenHeader(
                icon: widget.paid ? 'circle-check' : 'clock-3',
                line: widget.paid ? 'Paid with Mobile Money' : 'Waiting for $first to confirm',
                amount: cedi(ride['fare_final'] ?? ride['fare_estimate']),
                note: [
                  '${ride['dropoff_address'] ?? 'Your drop-off'}',
                  minutes == null ? distance : '$distance in $minutes min',
                ].join(', '),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('How was your\nride with $first?', style: OkadaText.h3),
                  const SizedBox(height: 14),
                  Transform.translate(
                    offset: const Offset(-4, 0),
                    child: Row(children: [
                      for (var i = 1; i <= 5; i++)
                        Semantics(
                          button: true,
                          selected: i <= _score,
                          label: '$i ${i == 1 ? 'star' : 'stars'}',
                          child: InkResponse(
                            radius: 28,
                            onTap: () => setState(() {
                              _score = i;
                              _error = null;
                            }),
                            child: SizedBox(
                              width: 54,
                              height: 54,
                              child: Center(
                                child: AppIcon(
                                  i <= _score ? 'star-filled' : 'star',
                                  size: 42,
                                  color: i <= _score ? OkadaColors.forest : OkadaColors.fieldBorder,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final t in _tags)
                      _TagChip(
                        t,
                        selected: _picked.contains(t),
                        onTap: () => setState(() => _picked.contains(t) ? _picked.remove(t) : _picked.add(t)),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ReportScreen(ride: ride, asRider: false)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      child: Text(
                        'Report a problem instead',
                        style: archivo(16, weight: 650, color: OkadaColors.forest),
                      ),
                    ),
                  ),
                  ErrorLine(_error, top: 4),
                  if (largeText(context)) ...[const SizedBox(height: 20), SizedBox(width: double.infinity, child: buttons)],
                ]),
              ),
            ]),
          ),
          if (!largeText(context))
            SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), child: buttons)),
        ]),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? OkadaColors.leaf : OkadaColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: selected ? OkadaColors.forest : OkadaColors.fieldBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    label,
                    style: archivo(15, weight: 600, color: selected ? OkadaColors.forest : OkadaColors.ink, height: 1.3),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Green block with an amount, at the top of the pages after a trip.
class GreenHeader extends StatelessWidget {
  const GreenHeader({super.key, required this.icon, required this.line, required this.amount, this.note});
  final String icon;
  final String line;
  final String amount;
  final String? note;

  @override
  Widget build(BuildContext context) => Container(
        color: OkadaColors.forest,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                AppIcon(icon, color: OkadaColors.white),
                const SizedBox(width: 10),
                Expanded(child: Text(line, style: archivo(16, weight: 600, color: OkadaColors.white, height: 1.3))),
              ]),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(amount, style: OkadaText.fareBig.copyWith(color: OkadaColors.white)),
              ),
              if (note != null) ...[
                const SizedBox(height: 6),
                Text(note!, style: archivo(15.5, color: OkadaColors.white, height: 1.35)),
              ],
            ]),
          ),
        ),
      );
}
