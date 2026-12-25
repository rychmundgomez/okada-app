import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ui.dart';

/// Shown once, the first time a rider opens the app after approval.
class ApprovedScreen extends StatelessWidget {
  const ApprovedScreen({super.key, required this.firstName, required this.onContinue});
  final String firstName;
  final VoidCallback onContinue;

  static const _rules = [
    ('hard-hat', 'A helmet for every passenger, every ride'),
    ('user-round', 'One passenger at a time'),
    ('traffic-cone', 'Stop at red lights'),
    ('wallet-cards', 'Mobile Money only'),
  ];

  @override
  Widget build(BuildContext context) {
    final lineColor = Color.lerp(OkadaColors.forest, OkadaColors.white, 0.35)!;
    final button = AppButton('Go to my home screen', kind: ButtonKind.white, onPressed: onContinue);
    final large = largeText(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kDarkStatusBar,
      child: Scaffold(
        backgroundColor: OkadaColors.forest,
        body: LayoutBuilder(builder: (context, box) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
                Container(
                  height: box.maxHeight * 0.35,
                  color: OkadaColors.leaf,
                  padding: EdgeInsets.fromLTRB(56, MediaQuery.paddingOf(context).top + 24, 56, 36),
                  child: const Illustration('helmets'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 32, 20, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(
                      firstName.isEmpty ? 'You are\napproved' : 'You are\napproved, $firstName',
                      style: OkadaText.h1.copyWith(color: OkadaColors.white, fontSize: 32),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Before you go online, please remember:',
                      style: archivo(16, weight: 500, color: OkadaColors.white),
                    ),
                    const SizedBox(height: 8),
                    for (final (icon, text) in _rules)
                      Container(
                        constraints: const BoxConstraints(minHeight: 59),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(border: Border(top: BorderSide(color: lineColor))),
                        child: Row(children: [
                          AppIcon(icon, size: 23, color: OkadaColors.reflective),
                          const SizedBox(width: 15),
                          Expanded(
                              child:
                                  Text(text, style: archivo(17, weight: 550, color: OkadaColors.white, height: 1.3))),
                        ]),
                      ),
                    if (large) ...[const SizedBox(height: 16), button],
                  ]),
                ),
              ]),
            ),
            if (!large)
              SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), child: button)),
          ]);
        }),
      ),
    );
  }
}
