import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/route_line.dart';
import '../../core/ui.dart';
import 'capture_screen.dart';
import 'rider_repository.dart';

enum RegistrationPage { start, documents, motorbike }

enum _View { intro, details, documents, checking }

/// Everything between "I want to ride" and "You are approved".
class RiderRegistrationScreen extends StatefulWidget {
  const RiderRegistrationScreen({
    super.key,
    this.open = RegistrationPage.start,
    this.embedded = false,
    this.onCheckResult,
  });

  final RegistrationPage open;

  /// Shown as the rider's Ride tab while the account waits for approval.
  final bool embedded;
  final Future<void> Function()? onCheckResult;

  @override
  State<RiderRegistrationScreen> createState() => _RiderRegistrationScreenState();
}

class _RiderRegistrationScreenState extends State<RiderRegistrationScreen> {
  final _repo = RiderRepository();
  final _name = TextEditingController();
  final _make = TextEditingController();
  final _color = TextEditingController();
  final _plate = TextEditingController();

  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  String? _error;
  String _savedName = '';
  Map<String, dynamic>? _rider;
  Map<String, Map<String, dynamic>> _docs = {};
  _View _view = _View.intro;

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  @override
  void dispose() {
    _name.dispose();
    _make.dispose();
    _color.dispose();
    _plate.dispose();
    super.dispose();
  }

  Future<void> _load({bool first = false}) async {
    if (first) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final rider = await _repo.myRider();
      final docs = rider == null ? <String, Map<String, dynamic>>{} : await _repo.myLatestDocuments();
      final profile =
          await supabase.from('profiles').select('full_name').eq('id', supabase.auth.currentUser!.id).maybeSingle();
      if (!mounted) return;
      setState(() {
        _rider = rider;
        _docs = docs;
        _loading = false;
        if (first) {
          _savedName = personName(profile?['full_name']);
          _name.text = _savedName;
          _make.text = '${rider?['vehicle_make'] ?? ''}';
          _color.text = '${rider?['vehicle_color'] ?? ''}';
          _plate.text = '${rider?['plate_number'] ?? ''}';
          _view = switch (widget.open) {
            RegistrationPage.motorbike => _View.details,
            RegistrationPage.documents => _View.documents,
            RegistrationPage.start => rider == null
                ? _View.intro
                : _missing.isEmpty && !_hasRejected
                    ? _View.checking
                    : _View.documents,
          };
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (first) _failed = true;
      });
    }
  }

  String? _status(String type) => _docs[type]?['status'] as String?;
  List<String> get _missing => [
        for (final t in requiredDocTypes)
          if (_status(t) == null) t
      ];
  List<String> get _rejected => [
        for (final t in [...requiredDocTypes, ...optionalDocTypes])
          if (_status(t) == 'rejected') t
      ];
  bool get _hasRejected => _rejected.isNotEmpty;
  bool get _approved => _rider?['status'] == 'approved';

  Future<void> _saveDetails() async {
    final name = _name.text.trim(), make = _make.text.trim(), color = _color.text.trim();
    final plate = _plate.text.trim().toUpperCase();
    if (name.length < 2 || make.isEmpty || color.isEmpty || plate.length < 4) {
      setState(() => _error = 'Fill in every box, with the full plate number.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (name != _savedName) {
        await supabase.from('profiles').update({'full_name': name}).eq('id', supabase.auth.currentUser!.id);
        _savedName = name;
      }
      if (_rider == null) {
        await _repo.register(make: make, color: color, plate: plate);
      } else {
        await _repo.updateVehicle(make: make, color: color, plate: plate);
      }
      if (widget.open == RegistrationPage.motorbike) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      await _load();
      _view = _View.documents;
    } catch (_) {
      _error = 'Could not save. Try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _capture(String type) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => CaptureScreen(type: type)));
    if (saved != true || !mounted) return;
    await _load();
    if (!mounted) return;
    showMessage(context, '${docLabels[type]} added.');
  }

  Future<void> _seeResult() async {
    setState(() => _busy = true);
    await _load();
    await widget.onCheckResult?.call();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (_hasRejected || _missing.isNotEmpty) _view = _View.documents;
    });
    if (_approved) {
      if (!widget.embedded) Navigator.of(context).pop();
    } else if (!_hasRejected && _rider?['status'] == 'pending') {
      showMessage(context, 'We are still checking. Please come back later.');
    }
  }

  Widget? _bar(String title, {VoidCallback? onBack}) {
    if (!widget.embedded || onBack != null) return TopBar(title: title, onBack: onBack);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(title, style: OkadaText.bar),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return PinnedPage(header: _bar('Register'), children: const [Skeleton(width: 220, height: 26), SkeletonList()]);
    }
    if (_failed) {
      return PinnedPage(
        header: _bar('Register'),
        children: [EmptyState.error('Could not load your rider account', () => _load(first: true))],
      );
    }
    return switch (_view) {
      _View.intro => _intro(),
      _View.details => _details(),
      _View.documents => _hasRejected ? _fix() : _documents(),
      _View.checking => _checking(),
    };
  }

  Widget _intro() {
    const needs = [
      ('calendar-check', 'You are 21 or older', null),
      ('id-card', 'Ghana Card', null),
      ('badge-check', "Commercial rider's licence", 'From DVLA, renewed every two years'),
      ('users-round', "Membership of a riders' union", null),
      ('motorbike', 'DVLA registration', 'For commercial use, in good condition'),
      ('file-check-2', 'Insurance certificate', null),
      ('hard-hat', 'Two helmets and a reflective vest', 'One helmet is for your passenger'),
    ];
    return PinnedPage(
      header: const TopBar(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      actions: [AppButton('Start registration', onPressed: () => setState(() => _view = _View.details))],
      children: [
        Text('What you need to\nride with OKADA', style: OkadaText.h2),
        const SizedBox(height: 12),
        for (var i = 0; i < needs.length; i++)
          ListRow(icon: needs[i].$1, title: needs[i].$2, subtitle: needs[i].$3, divider: i < needs.length - 1),
      ],
    );
  }

  Widget _details() {
    final editing = widget.open == RegistrationPage.motorbike;
    Widget field(String label, TextEditingController c, {String? hint, String? help, bool caps = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: LabeledField(
            label: label,
            help: help,
            child: TextField(
              controller: c,
              style: archivo(17, weight: 500),
              textCapitalization: caps ? TextCapitalization.characters : TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(hintText: hint),
            ),
          ),
        );
    return PinnedPage(
      header: TopBar(
        title: editing ? 'Motorbike' : 'Register',
        onBack: editing || _rider != null && !widget.embedded
            ? null
            : () => setState(() => _view = _rider == null ? _View.intro : _View.documents),
      ),
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
      actions: [AppButton(editing ? 'Save' : 'Continue', busy: _busy, onPressed: _saveDetails)],
      children: [
        if (!editing) ...[
          const StepBar(step: 1, total: 3),
          const SizedBox(height: 16),
          field('Full name, as on your Ghana Card', _name),
        ],
        field('Motorbike make and model', _make, hint: 'Honda CG 125'),
        field('Colour', _color, hint: 'Green'),
        field('Plate number', _plate, hint: 'M-26-VR 0000', caps: true, help: 'As on your DVLA registration.'),
        ErrorLine(_error, top: 0),
      ],
    );
  }

  Widget _documents() {
    final all = [...requiredDocTypes, ...optionalDocTypes];
    final added = all.where((t) => _status(t) != null).length;
    final next = _missing.isNotEmpty ? _missing.first : null;
    final registering = !_approved;
    return PinnedPage(
      header: _bar(registering ? 'Register' : 'Documents'),
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
      actions: [
        if (next != null) ...[
          Text('$added of ${all.length} added. We save as you go.', style: OkadaText.small),
          AppButton(
            'Add ${docLabels[next]!.startsWith(RegExp('Ghana|DVLA')) ? docLabels[next] : docLabels[next]!.toLowerCase()}',
            onPressed: () => _capture(next),
          ),
        ] else if (registering)
          AppButton('Continue', onPressed: () => setState(() => _view = _View.checking)),
      ],
      children: [
        if (registering) ...[const StepBar(step: 2, total: 3), const SizedBox(height: 14)],
        Text(registering ? 'Add your documents' : 'Your documents', style: OkadaText.h3),
        const SizedBox(height: 6),
        if (_rider?['status'] == 'suspended' || _rider?['status'] == 'rejected')
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ErrorLine(
              _rider!['status'] == 'suspended'
                  ? 'Your rider account is suspended. You cannot go online.'
                  : 'Your registration was not accepted. Add new photos so we can check again.',
              top: 6,
            ),
          ),
        for (final t in all) _docRow(t, all.last != t),
        if (registering && _rider != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextLink('Change my details', onTap: () => setState(() => _view = _View.details)),
            ),
          ),
      ],
    );
  }

  Widget _docRow(String type, bool divider) {
    final status = _status(type);
    final sub = switch (status) {
      null => optionalDocTypes.contains(type) ? 'Not added, you can skip it' : 'Not added',
      _ when type == 'vehicle_registration' => '${_rider?['plate_number'] ?? ''}',
      _ => 'Added ${whenLabel(_docs[type]?['created_at']).replaceFirst('Today', 'today')}',
    };
    return ListRow(
      icon: docIcons[type],
      title: docLabels[type]!,
      subtitle: sub,
      divider: divider,
      onTap: status == 'verified' ? null : () => _capture(type),
      trailing: switch (status) {
        'verified' => const StatusBadge('Accepted'),
        'pending' => StatusBadge(_approved ? 'Checking' : 'Added', tone: _approved ? Tone.waiting : Tone.good),
        'rejected' => const StatusBadge('Not accepted', tone: Tone.alert),
        _ => Text('Add', style: archivo(16, weight: 650, color: OkadaColors.forest)),
      },
    );
  }

  Widget _fix() {
    final bad = _rejected;
    final rest = [
      for (final t in [...requiredDocTypes, ...optionalDocTypes])
        if (!bad.contains(t)) t
    ];
    return PinnedPage(
      header: _bar('Documents'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        Text(
          bad.length == 1 ? 'One document\nneeds a new photo' : '${bad.length} documents\nneed a new photo',
          style: OkadaText.h3,
        ),
        const SizedBox(height: 14),
        const Divider(),
        for (final t in bad)
          Container(
            padding: const EdgeInsets.only(top: 14, bottom: 16),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                AppIcon(docIcons[t]!, size: 22, color: OkadaColors.alert),
                const SizedBox(width: 14),
                Expanded(child: Text(docLabels[t]!, style: OkadaText.row)),
                if (!largeText(context)) const StatusBadge('Not accepted', tone: Tone.alert),
              ]),
              if (largeText(context))
                const Padding(
                  padding: EdgeInsets.only(left: 36, top: 6),
                  child: StatusBadge('Not accepted', tone: Tone.alert),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 36, top: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                    '${_docs[t]?['notes'] ?? ''}'.trim().isEmpty
                        ? 'We could not accept this photo. Take the photo in daylight, without a shadow on the page.'
                        : '${_docs[t]!['notes']}',
                    style: archivo(15.5, height: 1.45),
                  ),
                  const SizedBox(height: 14),
                  AppButton('Take new photo', onPressed: () => _capture(t)),
                ]),
              ),
            ]),
          ),
        for (final t in rest) _docRow(t, t != rest.last),
      ],
    );
  }

  Widget _checking() {
    final sent = [for (final d in _docs.values) localTime(d['created_at'])].whereType<DateTime>().toList()..sort();
    final short = MediaQuery.sizeOf(context).height < 720;
    final rejected = _rider?['status'] == 'rejected', suspended = _rider?['status'] == 'suspended';
    return PinnedPage(
      header: widget.embedded ? null : const TopBar(),
      padding: EdgeInsets.fromLTRB(20, widget.embedded ? (short ? 12 : 36) : 4, 20, 20),
      actions: [
        AppButton('See my result', kind: ButtonKind.outline, busy: _busy, onPressed: _seeResult),
        AppButton(
          'See my documents',
          kind: ButtonKind.text,
          onPressed: _busy ? null : () => setState(() => _view = _View.documents),
        ),
      ],
      children: [
        Illustration('documents', height: short ? 110 : 190),
        SizedBox(height: short ? 16 : 28),
        Text(
          suspended
              ? 'Your rider account\nis suspended'
              : rejected
                  ? 'We did not accept\nyour registration'
                  : 'We are checking\nyour documents',
          style: OkadaText.h2,
        ),
        const SizedBox(height: 12),
        Text(
          suspended
              ? 'You cannot go online now.'
              : rejected
                  ? 'Open your documents and add new photos. Then we check again.'
                  : '${sent.isEmpty ? '' : 'Sent ${whenLabel(sent.last.toIso8601String()).replaceFirst('Today,', 'today at').replaceFirst(',', ' at')}. '}'
                      'We reply within two working days in this app.',
          style: OkadaText.bodyMuted,
        ),
        if (!suspended && !rejected) ...[
          const SizedBox(height: 18),
          const Divider(),
          const ListRow(icon: 'circle-check', title: 'Documents received', trailing: StatusBadge('Done')),
          const ListRow(
            icon: 'search-check',
            title: 'OKADA team checks each one',
            trailing: StatusBadge('Now', tone: Tone.waiting),
          ),
          const ListRow(
            icon: 'hard-hat',
            title: 'Bring your motorbike and helmets',
            subtitle: 'We tell you when and where',
            divider: false,
          ),
        ],
      ],
    );
  }
}
