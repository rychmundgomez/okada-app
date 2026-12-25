import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/ui.dart';
import '../history/report_screen.dart';

/// Call 112, and the facts to read out when someone answers.
class SafetyScreen extends StatelessWidget {
  const SafetyScreen({super.key, this.ride, this.otherPerson, this.bike, this.asRider = false});

  /// The trip being taken now, if there is one.
  final Map<String, dynamic>? ride;

  /// Rider's name for a customer, customer's first name for a rider.
  final String? otherPerson;

  /// The motorbike on this trip: vehicle_make, vehicle_color, plate_number.
  final Map<String, dynamic>? bike;
  final bool asRider;

  @override
  Widget build(BuildContext context) {
    final plate = '${bike?['plate_number'] ?? ''}'.trim();
    final bikeText = bikeName(bike);
    final who = [
      if (!asRider && (otherPerson ?? '').isNotEmpty) otherPerson!,
      if (bikeText.isNotEmpty) asRider ? bikeText : bikeText[0].toLowerCase() + bikeText.substring(1),
    ].join(', ');

    return PinnedPage(
      header: const TopBar(title: 'Safety'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: OkadaColors.alert, borderRadius: BorderRadius.circular(kButtonRadius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('In danger now?', style: OkadaText.h3.copyWith(color: OkadaColors.white)),
            const SizedBox(height: 6),
            Text(
              'Call 112. It is the free emergency number for police, fire and ambulance.',
              style: OkadaText.body.copyWith(color: OkadaColors.white),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: OkadaColors.white,
                foregroundColor: OkadaColors.alert,
                padding: const EdgeInsets.symmetric(horizontal: 20),
              ),
              onPressed: () async {
                if (!await call112() && context.mounted) {
                  showMessage(context, 'This phone could not start the call. Dial 112.');
                }
              },
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                AppIcon('phone', color: OkadaColors.alert, size: 22),
                SizedBox(width: 10),
                Text('Call 112'),
              ]),
            ),
          ]),
        ),
        if (ride != null) ...[
          const SizedBox(height: 8),
          ListRow(
            icon: 'flag',
            title: asRider ? 'Report this customer' : 'Report this rider',
            subtitle: 'Tell us what happened',
            divider: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ReportScreen(ride: ride!, asRider: asRider)),
            ),
          ),
        ],
        if (who.isNotEmpty || plate.isNotEmpty || ride != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: OkadaColors.quiet, borderRadius: BorderRadius.circular(kButtonRadius)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Read this out if you call', style: OkadaText.small),
              if (who.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(who, style: archivo(17, weight: 600, height: 1.35)),
              ],
              if (ride != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${ride!['pickup_address'] ?? 'Pickup'} to ${ride!['dropoff_address'] ?? 'drop-off'}',
                  style: archivo(15, height: 1.35),
                ),
              ],
              if (plate.isNotEmpty) ...[const SizedBox(height: 10), PlateChip(plate)],
            ]),
          ),
        ],
      ],
    );
  }
}
