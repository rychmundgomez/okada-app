import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/ui.dart';
import '../rider/rider_repository.dart';

/// Admin: riders waiting for their documents to be checked, oldest first.
class RiderApprovalsScreen extends StatefulWidget {
  const RiderApprovalsScreen({super.key});

  @override
  State<RiderApprovalsScreen> createState() => _RiderApprovalsScreenState();
}

class _RiderApprovalsScreenState extends State<RiderApprovalsScreen> {
  late Future<List<Map<String, dynamic>>> _riders = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase
        .from('riders')
        .select('id, status, vehicle_make, vehicle_color, plate_number, created_at, '
            'profiles!riders_id_fkey(full_name, phone), rider_documents(type, status)')
        .eq('status', 'pending')
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() {
      _riders = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _riders,
      builder: (context, snap) {
        final loading = snap.connectionState != ConnectionState.done;
        final riders = snap.data ?? const <Map<String, dynamic>>[];
        return PinnedPage(
          onRefresh: _reload,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: [
            Text('Document checks', style: OkadaText.h1),
            if (!loading && riders.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${riders.length} ${riders.length == 1 ? 'rider' : 'riders'} waiting. Oldest first.',
                style: OkadaText.small,
              ),
            ],
            const SizedBox(height: 12),
            if (loading)
              const SkeletonList()
            else if (snap.hasError)
              EmptyState.error('Could not load riders', _reload)
            else if (riders.isEmpty)
              const EmptyState(icon: 'circle-check', title: 'No riders waiting', text: 'New registrations show here.')
            else ...[
              const Divider(),
              for (final r in riders) _row(r),
            ],
          ],
        );
      },
    );
  }

  Widget _row(Map<String, dynamic> r) {
    final p = r['profiles'] as Map<String, dynamic>?;
    final types = {for (final d in r['rider_documents'] as List? ?? const []) d['type']};
    final added = requiredDocTypes.where(types.contains).length;
    return ListRow(
      title: personName(p?['full_name'], fallback: 'No name'),
      subtitle: '${phoneLocal(p?['phone'] as String?)} · ${ageLabel(r['created_at'])}',
      trailing: added == requiredDocTypes.length
          ? const StatusBadge('Ready')
          : StatusBadge('$added of ${requiredDocTypes.length} added', tone: Tone.waiting),
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RiderReviewScreen(rider: r)));
        if (mounted) _reload();
      },
    );
  }
}

/// Admin: review one rider's documents, then approve or reject.
class RiderReviewScreen extends StatefulWidget {
  const RiderReviewScreen({super.key, required this.rider});
  final Map<String, dynamic> rider;

  @override
  State<RiderReviewScreen> createState() => _RiderReviewScreenState();
}

class _RiderReviewScreenState extends State<RiderReviewScreen> {
  late Future<List<_DocView>> _docs = _load();
  bool _busy = false;

  String get _riderId => widget.rider['id'] as String;
  bool get _approved => widget.rider['status'] == 'approved';

  Future<List<_DocView>> _load() async {
    final rows = await supabase
        .from('rider_documents')
        .select()
        .eq('rider_id', _riderId)
        .order('created_at', ascending: false);

    // Latest document per type only.
    final latest = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      latest.putIfAbsent(row['type'] as String, () => row);
    }
    return Future.wait(latest.values.map((doc) async {
      String? url;
      try {
        url = await supabase.storage.from('rider-documents').createSignedUrl(doc['file_path'] as String, 300);
      } catch (_) {
        // The row still shows, without its photo.
      }
      return _DocView(doc, url);
    }));
  }

  void _reload() => setState(() {
        _docs = _load();
      });

  Future<void> _reviewDoc(String docId, String status) async {
    String? notes;
    if (status == 'rejected') {
      notes = await askText(
        context,
        title: 'Ask for a new photo',
        hint: 'Tell the rider what is wrong',
        confirm: 'Send',
      );
      if (notes == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await supabase.rpc('review_document', params: {'p_doc_id': docId, 'p_status': status, 'p_notes': notes});
      if (mounted) _reload();
    } catch (_) {
      if (mounted) showMessage(context, 'Could not save. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setRiderStatus(String status) async {
    String? notes;
    if (status == 'rejected') {
      notes = await askText(context, title: 'Why do you reject this rider?', confirm: 'Reject rider');
      if (notes == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await supabase.rpc('set_rider_status', params: {'p_rider_id': _riderId, 'p_status': status, 'p_notes': notes});
      if (mounted) Navigator.of(context).pop();
      return;
    } catch (e) {
      // The database explains e.g. "All 4 required documents must be verified first".
      if (mounted) {
        showMessage(
          context,
          e.toString().contains('required documents')
              ? 'Accept all ${requiredDocTypes.length} required documents first.'
              : 'Could not change this rider. Try again.',
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  void _zoom(_DocView view, String title) => Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          backgroundColor: OkadaColors.ink,
          body: SafeArea(
            child: Column(children: [
              TopBar(title: title, close: true, color: OkadaColors.white),
              Expanded(
                child: InteractiveViewer(maxScale: 6, child: Center(child: Image.network(view.url!, fit: BoxFit.contain))),
              ),
            ]),
          ),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final p = widget.rider['profiles'] as Map<String, dynamic>?;
    final phone = p?['phone'] as String?;
    return PinnedPage(
      header: const TopBar(title: 'Document check'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(personName(p?['full_name'], fallback: 'No name'), style: OkadaText.h3),
              Text(phoneLocal(phone), style: OkadaText.bodyMuted),
            ]),
          ),
          if (phone != null) SquareButton(icon: 'phone', label: 'Call this rider', onPressed: () => callPhone(phone)),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if ('${widget.rider['plate_number'] ?? ''}'.isNotEmpty) PlateChip('${widget.rider['plate_number']}'),
          Text(bikeName(widget.rider), style: OkadaText.bodyMuted),
        ]),
        const SizedBox(height: 20),
        Text('Check against the form', style: OkadaText.section),
        const SizedBox(height: 6),
        for (final t in const [
          'Name matches the Ghana Card',
          'Plate matches DVLA registration',
          'Covers commercial passengers',
          'Not ended',
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              const AppIcon('chevron-right', size: 18, color: OkadaColors.muted),
              const SizedBox(width: 6),
              Expanded(child: Text(t, style: archivo(15, height: 1.3))),
            ]),
          ),
        const SizedBox(height: 12),
        FutureBuilder<List<_DocView>>(
          future: _docs,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const SkeletonList();
            if (snap.hasError) return EmptyState.error('Could not load the documents', _reload);
            final docs = snap.data!;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final type in [...requiredDocTypes, ...optionalDocTypes])
                _doc(type, docs.where((d) => d.doc['type'] == type).firstOrNull),
            ]);
          },
        ),
        if (!_approved) ...[
          const Divider(),
          const SizedBox(height: 20),
          Text('When all ${requiredDocTypes.length} are accepted', style: OkadaText.section),
          const SizedBox(height: 12),
          AppButton('Approve rider', busy: _busy, onPressed: () => _setRiderStatus('approved')),
          if (widget.rider['status'] != 'rejected') ...[
            const SizedBox(height: 10),
            AppButton(
              'Reject rider',
              icon: 'x',
              kind: ButtonKind.dangerOutline,
              onPressed: _busy ? null : () => _setRiderStatus('rejected'),
            ),
          ],
        ],
      ],
    );
  }

  Widget _doc(String type, _DocView? view) {
    final status = view?.doc['status'] as String?;
    final id = view?.doc['id'] as String?;
    final notes = '${view?.doc['notes'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: OkadaColors.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(docLabels[type]!, style: OkadaText.row)),
          const SizedBox(width: 10),
          switch (status) {
            'verified' => const StatusBadge('Accepted'),
            'rejected' => const StatusBadge('Not accepted', tone: Tone.alert),
            'pending' => const StatusBadge('Waiting', tone: Tone.waiting),
            _ => StatusBadge(optionalDocTypes.contains(type) ? 'Not added, optional' : 'Not added', tone: Tone.neutral),
          },
        ]),
        if (view != null) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(kButtonRadius),
            child: Material(
              color: const Color(0xFF2B3B32),
              child: InkWell(
                onTap: view.url == null ? null : () => _zoom(view, docLabels[type]!),
                child: SizedBox(
                  height: 210,
                  child: view.url == null
                      ? _noPhoto
                      : Image.network(
                          view.url!,
                          fit: BoxFit.contain,
                          semanticLabel: 'Photo of the ${docLabels[type]}',
                          errorBuilder: (_, __, ___) => _noPhoto,
                        ),
                ),
              ),
            ),
          ),
          if (status == 'rejected' && notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('You asked: $notes', style: OkadaText.small),
          ],
          if (status != 'verified') ...[
            const SizedBox(height: 12),
            AppButton('Accept', icon: 'check', onPressed: _busy ? null : () => _reviewDoc(id!, 'verified')),
          ],
          if (status != 'rejected') ...[
            const SizedBox(height: 10),
            AppButton(
              'Ask for a new photo',
              icon: 'camera',
              kind: ButtonKind.outline,
              onPressed: _busy ? null : () => _reviewDoc(id!, 'rejected'),
            ),
          ],
        ],
      ]),
    );
  }

  Widget get _noPhoto => Center(
        child: Text('This photo could not open', style: archivo(15, color: OkadaColors.white)),
      );
}

class _DocView {
  _DocView(this.doc, this.url);
  final Map<String, dynamic> doc;
  final String? url;
}
