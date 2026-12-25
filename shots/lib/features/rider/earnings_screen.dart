import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/ui.dart';

/// Earnings tab: this week, Monday to Sunday, from completed trips.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _Week {
  final List<double> kept = List.filled(7, 0);
  double fares = 0;
  double fee = 0;
  int trips = 0;
  final Set<String> rates = {};
  double get total => kept.fold(0, (a, b) => a + b);
}

class _EarningsScreenState extends State<EarningsScreen> {
  late Future<_Week> _week = _load();

  Future<_Week> _load() async {
    final monday = startOfWeek(DateTime.now());
    final rows = await supabase
        .from('rides')
        .select('fare_final, commission_amount, commission_rate, rider_amount, completed_at')
        .eq('rider_id', supabase.auth.currentUser!.id)
        .eq('status', 'completed')
        .gte('completed_at', monday.toUtc().toIso8601String());
    final w = _Week();
    for (final r in rows) {
      final d = localTime(r['completed_at']);
      if (d == null) continue;
      w.kept[d.weekday - 1] += toDouble(r['rider_amount']) ?? 0;
      w.fares += toDouble(r['fare_final']) ?? 0;
      w.fee += toDouble(r['commission_amount']) ?? 0;
      w.rates.add(percent(r['commission_rate']));
      w.trips++;
    }
    return w;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _week = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    return PinnedPage(
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('Earnings', style: OkadaText.h1),
        const SizedBox(height: 16),
        FutureBuilder<_Week>(
          future: _week,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Skeleton(width: 160),
                SizedBox(height: 12),
                Skeleton(width: 240, height: 40),
                SizedBox(height: 28),
                Skeleton(height: 150),
                SizedBox(height: 16),
                SkeletonList(rows: 3),
              ]);
            }
            if (snap.hasError) return EmptyState.error('Could not load your earnings', _reload);
            final w = snap.data!;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('You keep, this week so far', style: OkadaText.bodyMuted.copyWith(height: 1.3)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(cedi(w.total), style: OkadaText.fare.copyWith(fontSize: 46)),
              ),
              const SizedBox(height: 18),
              _Bars(values: w.kept),
              const SizedBox(height: 14),
              const Divider(),
              ValueRow('Fares from ${w.trips} ${w.trips == 1 ? 'trip' : 'trips'}', cedi(w.fares)),
              ValueRow('OKADA fee${w.rates.length == 1 ? ', ${w.rates.first}' : ''}', '– ${cedi(w.fee)}'),
              ValueRow('You keep', cedi(w.total), strong: true),
              const ValueRow('Paid by Mobile Money', 'After each trip', divider: false),
            ]);
          },
        ),
      ],
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.values});
  final List<double> values;

  @override
  Widget build(BuildContext context) {
    final top = values.fold<double>(0, math.max);
    final today = DateTime.now().weekday - 1;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < 7; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: Semantics(
            label: '${weekdayShort(i + 1)}, ${cedi(values[i])}',
            excludeSemantics: true,
            child: Column(children: [
              if (values[i] > 0)
                FittedBox(
                  child: Text(
                    values[i].round().toString(),
                    textScaler: scaler,
                    style: archivo(14, weight: 650, tabular: true),
                  ),
                ),
              const SizedBox(height: 6),
              Container(
                height: values[i] <= 0 || top == 0 ? 2 : math.max(6, 122 * values[i] / top),
                decoration: BoxDecoration(
                  color: values[i] <= 0
                      ? OkadaColors.line
                      : i == today
                          ? OkadaColors.forest
                          : OkadaColors.travelled,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                weekdayShort(i + 1),
                textScaler: scaler,
                style: archivo(
                  13.5,
                  weight: i == today ? 700 : 400,
                  color: i == today ? OkadaColors.ink : OkadaColors.muted,
                  height: 1.2,
                ),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }
}
