import 'package:flutter/material.dart';

import 'ui.dart';

/// Pickup ring, line, drop-off square, with a label and a place for each.
class RouteRows extends StatelessWidget {
  const RouteRows({
    super.key,
    required this.pickup,
    required this.dropoff,
    this.pickupLabel = 'Pickup',
    this.dropoffLabel = 'Drop-off',
    this.pickupTrailing,
    this.dropoffTrailing,
  });

  final String pickup;
  final String dropoff;
  final String pickupLabel;
  final String dropoffLabel;
  final String? pickupTrailing;
  final String? dropoffTrailing;

  @override
  Widget build(BuildContext context) => Column(children: [
        RouteStop(first: true, label: pickupLabel, trailing: pickupTrailing, child: _place(pickup)),
        RouteStop(first: false, label: dropoffLabel, trailing: dropoffTrailing, child: _place(dropoff)),
      ]);

  Widget _place(String text) => Text(text, style: OkadaText.row, maxLines: 2, overflow: TextOverflow.ellipsis);
}

class RouteStop extends StatelessWidget {
  const RouteStop({super.key, required this.first, required this.label, required this.child, this.trailing});

  final bool first;
  final String label;
  final Widget child;
  final String? trailing;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _StopPainter(first),
        child: Padding(
          padding: EdgeInsets.only(left: 26, bottom: first ? 8 : 0),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: archivo(13.5, color: OkadaColors.muted, height: 1.35)),
                child,
              ]),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 10),
              Text(trailing!, style: OkadaText.money.copyWith(fontSize: 15))
            ],
          ]),
        ),
      );
}

class _StopPainter extends CustomPainter {
  _StopPainter(this.first);
  final bool first;

  @override
  void paint(Canvas canvas, Size size) {
    const x = 6.0, y = 20.0;
    final line = Paint()
      ..color = OkadaColors.fieldBorder
      ..strokeWidth = 1.6;
    if (first) {
      canvas.drawLine(const Offset(x, y + 10), Offset(x, size.height), line);
      canvas.drawCircle(
        const Offset(x, y),
        4.2,
        Paint()
          ..color = OkadaColors.forest
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.8,
      );
    } else {
      canvas.drawLine(const Offset(x, 0), const Offset(x, y - 9), line);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: const Offset(x, y), width: 12, height: 12), const Radius.circular(2)),
        Paint()..color = OkadaColors.ink,
      );
    }
  }

  @override
  bool shouldRepaint(_StopPainter old) => old.first != first;
}

/// "Step 1 of 3" with one bar per step.
class StepBar extends StatelessWidget {
  const StepBar({super.key, required this.step, required this.total});
  final int step;
  final int total;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: i < step ? OkadaColors.forest : OkadaColors.line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 10),
        Text('Step $step of $total', style: OkadaText.small),
      ]);
}
