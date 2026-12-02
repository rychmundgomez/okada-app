import 'package:flutter/material.dart';

import 'theme.dart';

/// Trip progress drawn as a route: solid line for the part already
/// travelled, dashed for what is left, with a pulsing node where the ride is.
class TripStepper extends StatefulWidget {
  const TripStepper({super.key, required this.status});

  final String status;

  static const labels = ['Requested', 'Accepted', 'On the way', 'In trip', 'Complete'];

  static int indexFor(String status) => switch (status) {
        'requested' => 0,
        'assigned' => 1,
        'arriving' => 2,
        'in_progress' => 3,
        'completed' => 4,
        _ => 0,
      };

  @override
  State<TripStepper> createState() => _TripStepperState();
}

class _TripStepperState extends State<TripStepper> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  late final Animation<double> _pulse = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 11);
    final index = TripStepper.indexFor(widget.status);
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) => CustomPaint(
          size: Size(constraints.maxWidth, 56),
          painter: _RoutePainter(index: index, pulse: _pulse.value, labelStyle: labelStyle),
        ),
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter({required this.index, required this.pulse, required this.labelStyle});

  final int index;
  final double pulse;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    const labels = TripStepper.labels;
    const pad = 32.0;
    const y = 12.0;
    final n = labels.length;
    final step = (size.width - 2 * pad) / (n - 1);
    double cx(int i) => pad + i * step;

    final solid = Paint()
      ..color = OkadaColors.terracotta
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final dashed = Paint()
      ..color = OkadaColors.clay
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    // Route segments between nodes.
    for (var i = 0; i < n - 1; i++) {
      final from = cx(i) + 12;
      final to = cx(i + 1) - 12;
      if (i < index) {
        canvas.drawLine(Offset(from, y), Offset(to, y), solid);
      } else {
        for (var x = from; x < to; x += 9) {
          canvas.drawLine(Offset(x, y), Offset((x + 4).clamp(from, to), y), dashed);
        }
      }
    }

    // Nodes and labels.
    for (var i = 0; i < n; i++) {
      final center = Offset(cx(i), y);
      if (i < index) {
        canvas.drawCircle(center, 8, Paint()..color = OkadaColors.terracotta);
      } else if (i == index) {
        canvas.drawCircle(
          center,
          10 + 5 * pulse,
          Paint()..color = OkadaColors.terracotta.withValues(alpha: 0.28 * (1 - pulse) + 0.08),
        );
        canvas.drawCircle(center, 8, Paint()..color = OkadaColors.terracotta);
        canvas.drawCircle(center, 3, Paint()..color = OkadaColors.sand);
      } else {
        canvas.drawCircle(
          center,
          7,
          Paint()
            ..color = OkadaColors.clay
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }

      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: labelStyle.copyWith(
            fontSize: 11,
            color: i <= index ? OkadaColors.ink : OkadaColors.clay,
            fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx(i) - tp.width / 2, y + 22));
    }
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.index != index || old.pulse != pulse;
}
