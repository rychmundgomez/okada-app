import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/okada_map.dart';
import '../../core/places.dart';
import '../../core/ui.dart';

/// Move the map under the pin, then confirm. Returns a [Place].
class PickOnMapScreen extends StatefulWidget {
  const PickOnMapScreen({super.key, required this.start, required this.forPickup});
  final LatLng start;
  final bool forPickup;

  @override
  State<PickOnMapScreen> createState() => _PickOnMapScreenState();
}

class _PickOnMapScreenState extends State<PickOnMapScreen> {
  late LatLng _at = widget.start;
  Place? _place;
  Timer? _debounce;
  bool _looking = true;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _moved(CameraPosition p) {
    _at = p.target;
    if (!_looking) setState(() => _looking = true);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _look);
  }

  Future<void> _look() async {
    final at = _at;
    final p = await placeAt(at);
    if (!mounted || at != _at) return;
    setState(() {
      _place = p;
      _looking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final what = widget.forPickup ? 'pickup' : 'drop-off';
    return Scaffold(
      body: MapWithSheet(
        map: (padding) => Stack(children: [
          Positioned.fill(
            child: OkadaMap(center: widget.start, zoom: 16, padding: padding, showMe: true, onCameraMove: _moved),
          ),
          // The tip of the pin marks the middle of the visible map.
          Positioned.fill(
            top: padding.top,
            bottom: padding.bottom,
            child: IgnorePointer(
              child: Center(
                child: FractionalTranslation(
                  translation: const Offset(0, -0.47),
                  child: Image.asset('assets/markers/drop-off.png', width: 48),
                ),
              ),
            ),
          ),
        ]),
        top: [
          Align(
            alignment: Alignment.centerLeft,
            child: MapButton(icon: 'arrow-left', label: 'Back', onPressed: () => Navigator.of(context).pop()),
          ),
        ],
        sheet: SheetPanel(
          actions: AppButton(
            'Use this $what',
            onPressed: () => Navigator.of(context).pop(_place != null && !_looking
                ? Place(_at, _place!.name, detail: _place!.detail)
                : Place(_at, 'Place on the map')),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Move the map to the $what', style: OkadaText.small),
            const SizedBox(height: 4),
            if (_looking)
              const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Skeleton(width: 200))
            else
              Text(_place?.name ?? 'Place on the map', style: OkadaText.section),
          ]),
        ),
      ),
    );
  }
}
