import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Motion tokens (ease-out for things appearing, short durations).
class OkadaMotion {
  static const quick = Duration(milliseconds: 150);
  static const panel = Duration(milliseconds: 260);
  static const easeOut = Cubic(0.32, 0.72, 0, 1);
}

bool reduceMotion(BuildContext c) => MediaQuery.disableAnimationsOf(c);

/// Rounded panel that sits at the bottom of a map (booking / trip sheets).
class SheetPanel extends StatelessWidget {
  const SheetPanel({super.key, required this.child, this.maxHeightFactor = 0.7});

  final Widget child;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * maxHeightFactor),
      decoration: const BoxDecoration(
        color: OkadaColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        border: Border(top: BorderSide(color: OkadaColors.line)),
        boxShadow: [BoxShadow(color: Color(0x262E2A1F), blurRadius: 24, offset: Offset(0, -6))],
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: OkadaColors.clay, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              AnimatedSize(
                duration: reduceMotion(context) ? Duration.zero : OkadaMotion.panel,
                curve: OkadaMotion.easeOut,
                alignment: Alignment.topCenter,
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round icon button used over the map.
class RoundButton extends StatelessWidget {
  const RoundButton({super.key, required this.icon, required this.onPressed, required this.label});

  final IconData icon;
  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: OkadaColors.card,
        shape: const CircleBorder(side: BorderSide(color: OkadaColors.line)),
        elevation: 2,
        shadowColor: const Color(0x402E2A1F),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(width: 48, height: 48, child: Icon(icon, color: OkadaColors.ink)),
        ),
      ),
    );
  }
}

/// Pickup dot -> dashed line -> drop-off pin, with the two addresses.
class RouteRows extends StatelessWidget {
  const RouteRows({super.key, required this.pickup, required this.dropoff, this.onTapDropoff});

  final String pickup;
  final String dropoff;
  final VoidCallback? onTapDropoff;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 20,
          child: Column(children: [
            const SizedBox(height: 6),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: OkadaColors.card,
                border: Border.all(color: OkadaColors.moss, width: 3),
              ),
            ),
            Expanded(child: CustomPaint(size: const Size(2, double.infinity), painter: _DashPainter())),
            const Icon(Icons.location_on, size: 20, color: OkadaColors.terracotta),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Pickup', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
            Text(pickup, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
            const SizedBox(height: 14),
            Text('Drop-off', style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
            Text(dropoff, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall),
          ]),
        ),
      ]),
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = OkadaColors.clay
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var y = 4.0; y < size.height - 4; y += 7) {
      canvas.drawLine(Offset(size.width / 2, y), Offset(size.width / 2, math.min(y + 3, size.height)), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// Label + value row for fare breakdowns and settings-like lists.
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.title, this.value, this.subtitle, this.onTap, this.trailing});

  final IconData icon;
  final String title;
  final String? value;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Icon(icon, color: OkadaColors.inkSoft, size: 24),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.titleSmall),
                if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: OkadaColors.inkSoft)),
              ]),
            ),
            if (value != null) Text(value!, style: t.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            if (trailing != null) trailing!,
            if (onTap != null && trailing == null && value == null)
              const Icon(Icons.chevron_right, color: OkadaColors.clay),
          ]),
        ),
      ),
    );
  }
}

/// Initials in a circle.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.size = 48, this.icon});

  final String name;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final initials = parts.isEmpty ? '' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: OkadaColors.oat),
      child: initials.isEmpty || icon != null
          ? Icon(icon ?? Icons.person, color: OkadaColors.ink, size: size * 0.5)
          : Text(initials, style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.36, color: OkadaColors.ink)),
    );
  }
}

/// Number plate chip, like the one in Bolt's driver sheet.
class PlateChip extends StatelessWidget {
  const PlateChip(this.plate, {super.key});
  final String plate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: OkadaColors.sand,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: OkadaColors.ink, width: 1.5),
      ),
      child: Text(plate.toUpperCase(),
          style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2, color: OkadaColors.ink)),
    );
  }
}

/// Small status label: icon + text, never colour alone.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}

/// Grey shape that stands in for content while it loads.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 10});
  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: Color.lerp(OkadaColors.oat, OkadaColors.line, still ? 0.3 : _c.value * 0.6),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// A list of skeleton rows shaped like ride / trip rows.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 5});
  final int rows;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      for (var i = 0; i < rows; i++)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12, horizontal: 20),
          child: Row(children: [
            Skeleton(width: 44, height: 44, radius: 22),
            SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Skeleton(width: 180, height: 14),
                SizedBox(height: 8),
                Skeleton(width: 110, height: 12),
              ]),
            ),
            Skeleton(width: 56, height: 14),
          ]),
        ),
    ]);
  }
}

/// Seven thin bars, the last one (today) highlighted.
class Sparkbars extends StatelessWidget {
  const Sparkbars({super.key, required this.values, this.height = 44});
  final List<double> values;
  final double height;

  @override
  Widget build(BuildContext context) {
    final maxV = values.fold<double>(0, math.max);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: maxV == 0 ? 4 : math.max(4, height * values[i] / maxV),
                decoration: BoxDecoration(
                  color: i == values.length - 1 ? OkadaColors.terracotta : OkadaColors.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dot that breathes while something is live (searching, online).
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, this.color = OkadaColors.terracotta});
  final Color color;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    return SizedBox(
      width: 24,
      height: 24,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Stack(alignment: Alignment.center, children: [
          if (!still)
            Container(
              width: 10 + 14 * _c.value,
              height: 10 + 14 * _c.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color.withValues(alpha: 0.35 * (1 - _c.value)),
              ),
            ),
          Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
        ]),
      ),
    );
  }
}

String initialsOf(String name) => name.trim().isEmpty ? '' : name.trim()[0].toUpperCase();
