import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/ui.dart';

/// Payment tab: what OKADA accepts, and the customer's real payments.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  static const _networks = ['MTN MoMo', 'Telecel Cash', 'AT Money'];
  late Future<List<Map<String, dynamic>>> _payments = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase
        .from('payments')
        .select('ride_id, amount, status, paid_at, created_at')
        .eq('customer_id', supabase.auth.currentUser!.id)
        .inFilter('status', ['paid', 'refunded'])
        .order('created_at', ascending: false)
        .limit(20);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _payments = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    return PinnedPage(
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Text('Payment', style: OkadaText.h1),
        const SizedBox(height: 10),
        Text('OKADA takes Mobile Money only. You approve every payment on your own phone.', style: OkadaText.bodyMuted),
        const SizedBox(height: 14),
        const Divider(),
        for (final n in _networks) ListRow(icon: 'wallet-cards', title: n),
        const GroupLabel('Recent payments', top: 28),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _payments,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const SkeletonList(rows: 3);
            if (snap.hasError) return EmptyState.error('Could not load your payments', _reload);
            final rows = snap.data!;
            if (rows.isEmpty) {
              return const EmptyState(
                icon: 'wallet-cards',
                title: 'No payments yet',
                text: 'Your rides show here after you pay.',
              );
            }
            return Column(children: [
              for (final p in rows)
                ListRow(
                  title: '${p['status'] == 'refunded' ? 'Refund' : 'Ride'} ${rideRef(p['ride_id'])}',
                  subtitle: whenLabel(p['paid_at'] ?? p['created_at']),
                  trailing: Text(
                    p['status'] == 'refunded' ? '+ ${cedi(p['amount'])}' : cedi(p['amount']),
                    style: p['status'] == 'refunded'
                        ? OkadaText.money.copyWith(color: OkadaColors.forest)
                        : OkadaText.money,
                  ),
                ),
            ]);
          },
        ),
      ],
    );
  }
}
