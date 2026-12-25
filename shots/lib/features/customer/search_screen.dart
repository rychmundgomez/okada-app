import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/fare.dart';
import '../../core/format.dart';
import '../../core/places.dart';
import '../../core/route_line.dart';
import '../../core/ui.dart';
import 'pick_on_map_screen.dart';

typedef TripPlaces = ({Place pickup, Place dropoff});

/// "Where to?": type a place, pick a past one, or choose on the map.
/// Returns both places once they are known.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.pickup,
    this.dropoff,
    required this.recent,
    required this.fares,
    this.changePickup = false,
  });

  final Place pickup;
  final Place? dropoff;
  final List<Place> recent;
  final Map<String, dynamic>? fares;
  final bool changePickup;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late Place _pickup = widget.pickup;
  late Place? _dropoff = widget.dropoff;
  late final _pickupText = TextEditingController(text: widget.changePickup ? '' : widget.pickup.name);
  late final _dropoffText = TextEditingController(text: widget.changePickup ? (widget.dropoff?.name ?? '') : '');
  final _pickupFocus = FocusNode();
  final _dropoffFocus = FocusNode();
  late bool _onPickup = widget.changePickup;

  Timer? _debounce;
  int _query = 0;
  bool _searching = false;
  bool _failed = false;
  List<Place>? _results; // null = nothing typed yet

  @override
  void initState() {
    super.initState();
    _pickupFocus.addListener(() => _focused(_pickupFocus, _pickupText, true));
    _dropoffFocus.addListener(() => _focused(_dropoffFocus, _dropoffText, false));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pickupText.dispose();
    _dropoffText.dispose();
    _pickupFocus.dispose();
    _dropoffFocus.dispose();
    super.dispose();
  }

  void _focused(FocusNode node, TextEditingController text, bool pickup) {
    if (!node.hasFocus || _onPickup == pickup) return;
    text.selection = TextSelection(baseOffset: 0, extentOffset: text.text.length);
    setState(() {
      _onPickup = pickup;
      _results = null;
      _failed = false;
    });
  }

  void _typed(String value) {
    _debounce?.cancel();
    final text = value.trim();
    if (text.length < 3) {
      setState(() {
        _query++;
        _results = null;
        _searching = false;
        _failed = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 600), () => _search(text));
  }

  Future<void> _search(String text) async {
    final id = ++_query;
    var found = <Place>[];
    var failed = false;
    try {
      found = await searchPlaces(text);
    } catch (_) {
      failed = true;
    }
    if (!mounted || id != _query) return;
    setState(() {
      _results = found;
      _searching = false;
      _failed = failed;
    });
  }

  void _choose(Place p) {
    if (_onPickup) {
      _pickup = p;
      _pickupText.text = p.name;
    } else {
      _dropoff = p;
      _dropoffText.text = p.name;
    }
    final drop = _dropoff;
    if (drop != null) {
      Navigator.of(context).pop<TripPlaces>((pickup: _pickup, dropoff: drop));
      return;
    }
    setState(() => _results = null);
    _dropoffFocus.requestFocus();
  }

  Future<void> _chooseOnMap() async {
    FocusScope.of(context).unfocus();
    final from = _onPickup ? _pickup.at : (_dropoff?.at ?? _pickup.at);
    final p = await Navigator.of(context).push<Place>(
      MaterialPageRoute(builder: (_) => PickOnMapScreen(start: from, forPickup: _onPickup)),
    );
    if (p != null && mounted) _choose(p);
  }

  (String, String?) _trip(LatLng at) {
    final other = _onPickup ? _dropoff?.at : _pickup.at;
    if (other == null) return ('', null);
    final e = _onPickup ? TripEstimate.between(at, other) : TripEstimate.between(other, at);
    final fare = e.tooFar ? null : FareParts.of(widget.fares, e.km, e.minutes);
    return (km(e.km), fare == null ? null : cedi(fare.total));
  }

  @override
  Widget build(BuildContext context) {
    final typed = (_onPickup ? _pickupText : _dropoffText).text.trim().toLowerCase();
    final typing = _results != null || _searching || _failed;
    final past = [
      for (final p in widget.recent)
        if (!typing || p.name.toLowerCase().contains(typed)) p,
    ];
    final found = [
      for (final p in _results ?? const <Place>[])
        if (!past.any((e) => e.name == p.name)) p,
    ];

    return PinnedPage(
      header: const TopBar(title: 'Where to?'),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kButtonRadius),
            border: Border.all(color: OkadaColors.fieldBorder),
          ),
          child: Column(children: [
            RouteStop(first: true, label: 'Pickup', child: _field(_pickupText, _pickupFocus, widget.changePickup)),
            RouteStop(
                first: false, label: 'Drop-off', child: _field(_dropoffText, _dropoffFocus, !widget.changePickup)),
          ]),
        ),
        for (final p in past) _row(p, 'history'),
        for (final p in found) _row(p, 'map-pin'),
        if (_searching)
          const Padding(
            padding: EdgeInsets.only(top: 20, bottom: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Skeleton(width: 180),
              SizedBox(height: 9),
              Skeleton(width: 120, height: 12),
            ]),
          )
        else if (_failed)
          const ErrorLine('We could not search. Check your network, or choose on the map.', top: 16)
        else if (_results != null && found.isEmpty && past.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text('No place with that name. Try another name, or choose on the map.', style: OkadaText.bodyMuted),
          ),
        const SizedBox(height: 10),
        InkWell(
          onTap: _chooseOnMap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Row(children: [
              const AppIcon('map-pinned', size: 23),
              const SizedBox(width: 11),
              Expanded(child: Text('Choose on the map', style: archivo(17, weight: 650, color: OkadaColors.forest))),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _row(Place p, String icon) {
    final (distance, fare) = _trip(p.at);
    final last = p.lastTrip;
    final sub = [
      if (last != null) 'Last trip ${_lastTrip(last)}' else if (p.detail.isNotEmpty) p.detail,
      if (distance.isNotEmpty) distance,
    ].join(' · ');
    return ListRow(
      icon: icon,
      title: p.name,
      subtitle: sub,
      chevron: false,
      trailing: fare == null ? null : Text(fare, style: OkadaText.money.copyWith(fontSize: 15)),
      onTap: () => _choose(p),
    );
  }

  String _lastTrip(DateTime d) {
    final ago = daysAgo(d);
    return ago <= 0
        ? 'today'
        : ago == 1
            ? 'yesterday'
            : ago < 7
                ? weekday(d)
                : longDate(d);
  }

  Widget _field(TextEditingController c, FocusNode f, bool autofocus) => SizedBox(
        height: 30 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
        child: TextField(
          controller: c,
          focusNode: f,
          autofocus: autofocus,
          style: OkadaText.row,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.search,
          onChanged: _typed,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Type a place',
            hintStyle: archivo(16, color: OkadaColors.muted, height: 1.3),
            contentPadding: const EdgeInsets.symmetric(vertical: 3),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      );
}
