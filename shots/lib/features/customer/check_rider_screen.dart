import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/ui.dart';
import '../history/report_screen.dart';

/// What the customer checks before getting on.
class CheckRiderScreen extends StatelessWidget {
  const CheckRiderScreen({super.key, required this.ride, required this.rider, required this.onSafety});
  final Map<String, dynamic> ride;
  final Map<String, dynamic>? rider;
  final VoidCallback onSafety;

  @override
  Widget build(BuildContext context) {
    final plate = '${rider?['plate_number'] ?? ''}';
    final name = personName(rider?['full_name'], fallback: 'your rider');
    return PinnedPage(
      header: TopBar(
        trailing: IconButton(
          tooltip: 'Safety',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const AppIcon('shield-check'),
          onPressed: onSafety,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      actions: [
        AppButton('Everything matches', onPressed: () => Navigator.of(context).pop()),
        AppButton(
          'Something is wrong',
          kind: ButtonKind.dangerText,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ReportScreen(ride: ride, asRider: false)),
          ),
        ),
      ],
      children: [
        Text('Check before\nyou get on', style: OkadaText.h1),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (plate.isNotEmpty) PlateChip(plate, big: true),
          Text(bikeName(rider), style: OkadaText.bodyMuted),
        ]),
        const SizedBox(height: 18),
        const Divider(),
        ListRow(icon: 'scan-face', title: 'The rider is $name', subtitle: 'Ask for the name before you get on'),
        const ListRow(
            icon: 'rectangle-ellipsis', title: 'The plate matches', subtitle: 'Do not ride if it is different'),
        const ListRow(
          icon: 'hard-hat',
          title: 'You have a helmet, strapped on',
          subtitle: 'The law asks you and your rider to wear one',
        ),
      ],
    );
  }
}
