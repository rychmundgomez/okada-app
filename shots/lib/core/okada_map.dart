import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'map_style.dart';
import 'theme.dart';

/// Used when the phone's location is off: Ho, Volta Region.
const kHo = LatLng(6.6008, 0.4713);

/// The pins from the brand pack.
class OkadaPins {
  static BitmapDescriptor? _pickup, _dropoff, _rider;
  static bool _started = false;

  static Future<void> load() async {
    if (_started) return;
    _started = true;
    const config = ImageConfiguration(devicePixelRatio: 4);
    try {
      _pickup = await BitmapDescriptor.asset(config, 'assets/markers/pickup.png', width: 64);
      _dropoff = await BitmapDescriptor.asset(config, 'assets/markers/drop-off.png', width: 40);
      _rider = await BitmapDescriptor.asset(config, 'assets/markers/rider.png', width: 46);
    } catch (_) {
      _started = false; // keep Google's own pins, try again next time
    }
  }

  static Marker pickup(LatLng at) => Marker(
        markerId: const MarkerId('pickup'),
        position: at,
        anchor: _pickup == null ? const Offset(0.5, 1) : const Offset(0.5, 0.5),
        icon: _pickup ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: const InfoWindow(title: 'Pickup'),
      );

  static Marker dropoff(LatLng at) => Marker(
        markerId: const MarkerId('dropoff'),
        position: at,
        anchor: const Offset(0.5, 0.97),
        icon: _dropoff ?? BitmapDescriptor.defaultMarker,
        infoWindow: const InfoWindow(title: 'Drop-off'),
      );

  static Marker rider(LatLng at, {String id = 'rider', String title = 'Rider', double alpha = 1}) => Marker(
        markerId: MarkerId(id),
        position: at,
        alpha: alpha,
        zIndexInt: 2,
        anchor: _rider == null ? const Offset(0.5, 1) : const Offset(0.5, 0.5),
        icon: _rider ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(title: title),
      );
}

/// A forest line with a white edge. [done] is the lighter, travelled part.
Set<Polyline> routeLine(LatLng? a, LatLng? b, {bool done = false}) {
  if (a == null || b == null) return {};
  final id = done ? 'done' : 'route';
  return {
    Polyline(polylineId: PolylineId('$id-edge'), points: [a, b], color: OkadaColors.white, width: 9, zIndex: 1),
    Polyline(
      polylineId: PolylineId(id),
      points: [a, b],
      color: done ? OkadaColors.travelled : OkadaColors.forest,
      width: 5,
      zIndex: 2,
    ),
  };
}

LatLng? latLngOf(Map<String, dynamic>? row, [String prefix = '']) {
  final lat = double.tryParse('${row?['${prefix}lat']}');
  final lng = double.tryParse('${row?['${prefix}lng']}');
  return lat == null || lng == null ? null : LatLng(lat, lng);
}

LatLngBounds boundsOf(List<LatLng> points) {
  var s = points.first.latitude, n = s, w = points.first.longitude, e = w;
  for (final p in points) {
    if (p.latitude < s) s = p.latitude;
    if (p.latitude > n) n = p.latitude;
    if (p.longitude < w) w = p.longitude;
    if (p.longitude > e) e = p.longitude;
  }
  return LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e));
}

/// Google Maps with the OKADA style. It keeps [fit] in view and moves the
/// camera again only when those points change.
class OkadaMap extends StatefulWidget {
  const OkadaMap({
    super.key,
    required this.center,
    this.zoom = 15,
    this.fit = const [],
    this.markers = const {},
    this.polylines = const {},
    this.padding = EdgeInsets.zero,
    this.showMe = false,
    this.lite = false,
    this.faded = false,
    this.onTap,
    this.onCreated,
    this.onCameraMove,
  });

  final LatLng center;
  final double zoom;
  final List<LatLng> fit;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final EdgeInsets padding;
  final bool showMe;
  final bool lite;
  final bool faded;
  final ArgumentCallback<LatLng>? onTap;
  final ValueChanged<GoogleMapController>? onCreated;
  final CameraPositionCallback? onCameraMove;

  @override
  State<OkadaMap> createState() => _OkadaMapState();
}

class _OkadaMapState extends State<OkadaMap> {
  GoogleMapController? _map;
  String _fitted = '';

  @override
  void initState() {
    super.initState();
    OkadaPins.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  // About 100 m steps, so a moving rider does not shake the camera.
  String get _key =>
      '${widget.fit.map((p) => '${p.latitude.toStringAsFixed(3)},${p.longitude.toStringAsFixed(3)}').join('|')}'
      '@${widget.padding.bottom.round()}';

  @override
  void didUpdateWidget(OkadaMap old) {
    super.didUpdateWidget(old);
    _fit();
  }

  void _fit() {
    final map = _map;
    if (map == null || widget.fit.isEmpty || _key == _fitted) return;
    _fitted = _key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final update = widget.fit.length == 1
            ? CameraUpdate.newLatLngZoom(widget.fit.first, widget.zoom)
            : CameraUpdate.newLatLngBounds(boundsOf(widget.fit), 56);
        widget.lite ? await map.moveCamera(update) : await map.animateCamera(update);
      } catch (_) {
        _fitted = ''; // closing, or no size yet: try again on the next update
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final map = GoogleMap(
      initialCameraPosition:
          CameraPosition(target: widget.fit.isEmpty ? widget.center : widget.fit.first, zoom: widget.zoom),
      style: kOkadaMapStyle,
      padding: widget.padding,
      markers: widget.markers,
      polylines: widget.polylines,
      myLocationEnabled: widget.showMe,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      compassEnabled: false,
      liteModeEnabled: widget.lite,
      onTap: widget.onTap,
      onCameraMove: widget.onCameraMove,
      onMapCreated: (c) {
        _map = c;
        widget.onCreated?.call(c);
        _fit();
      },
    );
    return ColoredBox(
      color: const Color(0xFFE8EEE9),
      child: widget.faded
          ? Stack(children: [
              Positioned.fill(child: map),
              const Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Color(0x8CF4F7F5)))),
            ])
          : map,
    );
  }
}
