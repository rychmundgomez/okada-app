import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ui.dart';

/// Shown while the account loads. Riders get the dark version.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.rider = false});
  final bool rider;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kLightStatusBar,
      child: Scaffold(
        backgroundColor: rider ? OkadaColors.deepForest : OkadaColors.forest,
        body: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth * 0.835;
          return Stack(children: [
            Positioned.fill(child: Illustration(rider ? 'road-rider' : 'road-dark', fit: BoxFit.fill)),
            Positioned(
              left: box.maxWidth * 0.082,
              right: box.maxWidth * 0.082,
              top: box.maxHeight * 0.28,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wordmark(width: wide, white: true),
                const SizedBox(height: 14),
                if (rider)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(color: OkadaColors.reflective, borderRadius: BorderRadius.circular(5)),
                    child: Text('Rider',
                        textScaler: TextScaler.noScaling,
                        style: archivo(20, weight: 650, color: OkadaColors.deepForest, height: 1.2)),
                  )
                else
                  Text(
                    'Ride Easy. Ride OKADA.',
                    textScaler: TextScaler.noScaling,
                    style: archivo(20, weight: 600, width: 104, color: OkadaColors.white, height: 1.3),
                  ),
              ]),
            ),
          ]);
        }),
      ),
    );
  }
}
