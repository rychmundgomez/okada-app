import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/push_service.dart';
import '../../core/ui.dart';
import '../customer/customer_home_screen.dart';
import '../home/app_gate.dart' show NameScreen;
import '../rider/rider_registration_screen.dart';
import '../rider/rider_repository.dart';
import '../safety/safety_screen.dart';

/// Account tab for customers, riders and admins.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.profile, required this.onRefresh});

  final Map<String, dynamic> profile;
  final VoidCallback onRefresh;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Map<String, dynamic>? _rider;
  Map<String, Map<String, dynamic>> _docs = {};
  String? _accepted;
  String? _completed;

  bool get _isRider => widget.profile['role'] == 'rider';

  @override
  void initState() {
    super.initState();
    if (_isRider) _loadRider();
  }

  Future<void> _loadRider() async {
    final uid = supabase.auth.currentUser!.id;
    try {
      final repo = RiderRepository();
      final rider = await repo.myRider();
      final docs = await repo.myLatestDocuments();
      final offers =
          await supabase.from('ride_offers').select('status').eq('rider_id', uid).neq('status', 'pending').limit(500);
      final rides = await supabase
          .from('rides')
          .select('status')
          .eq('rider_id', uid)
          .inFilter('status', ['completed', 'cancelled']).limit(500);
      String? share(List<Map<String, dynamic>> rows, String good) =>
          rows.isEmpty ? null : '${(rows.where((r) => r['status'] == good).length / rows.length * 100).round()}%';
      if (!mounted) return;
      setState(() {
        _rider = rider;
        _docs = docs;
        _accepted = share(offers, 'accepted');
        _completed = share(rides, 'completed');
      });
    } catch (_) {
      // The menu still works without these numbers.
    }
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    widget.onRefresh();
    if (_isRider) _loadRider();
  }

  Future<void> _logOut() async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      text: _isRider ? 'You go offline and stop getting requests.' : 'You need a new SMS code to come back.',
      confirm: 'Log out',
    );
    if (!ok) return;
    if (_isRider) {
      try {
        await supabase.from('riders').update({'is_online': false}).eq('id', supabase.auth.currentUser!.id);
      } catch (_) {}
    }
    await PushService.unregister();
    await supabase.auth.signOut();
  }

  (String, Tone)? get _docBadge {
    if (_rider == null) return null;
    final states = [for (final t in requiredDocTypes) _docs[t]?['status'] as String?];
    if (states.contains('rejected') || states.contains(null)) return ('Check', Tone.waiting);
    if (states.contains('pending')) return ('Checking', Tone.waiting);
    return ('Accepted', Tone.good);
  }

  @override
  Widget build(BuildContext context) {
    final name = personName(widget.profile['full_name']);
    final phone = widget.profile['phone'] as String?;
    final since = localTime(_rider?['approved_at'] ?? _rider?['created_at']);
    final bike = bikeName(_rider);
    final badge = _docBadge;

    return PinnedPage(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Row(children: [
          Avatar(name: name, size: 66),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: OkadaText.h3, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (_isRider && _rider != null)
                RatingLine(rating: _rider!['rating_avg'], count: _rider!['rating_count'])
              else
                Text(phoneIntl(phone), style: archivo(16, color: OkadaColors.muted)),
            ]),
          ),
        ]),
        SizedBox(height: _isRider ? 18 : 22),
        if (_isRider) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(color: OkadaColors.quiet, borderRadius: BorderRadius.circular(kButtonRadius)),
            child: StatRow([
              StatCell('Accepted', _accepted ?? '–'),
              StatCell('Completed', _completed ?? '–'),
              StatCell('Since', since == null ? '–' : monthYear(since)),
            ]),
          ),
          const SizedBox(height: 6),
          ListRow(
            icon: 'id-card',
            title: 'Documents',
            subtitle: 'Licence, DVLA, insurance',
            trailing: badge == null ? null : StatusBadge(badge.$1, tone: badge.$2),
            onTap: () => _push(const RiderRegistrationScreen(open: RegistrationPage.documents)),
          ),
          ListRow(
            icon: 'motorbike',
            title: 'Motorbike',
            subtitle:
                [if (bike.isNotEmpty) bike, '${_rider?['plate_number'] ?? ''}'].where((e) => e.isNotEmpty).join(', '),
            onTap: () => _push(const RiderRegistrationScreen(open: RegistrationPage.motorbike)),
          ),
        ],
        ListRow(
          icon: 'user-round',
          title: 'Personal details',
          onTap: () => _push(NameScreen(
            initial: name,
            isCustomer: !_isRider,
            onDone: () => Navigator.of(context).pop(),
          )),
        ),
        if (widget.profile['role'] == 'customer')
          ListRow(
            icon: 'motorbike',
            title: 'Register as a rider',
            subtitle: 'More trips, and you see what you keep',
            onTap: () => _push(const RiderRegistrationScreen()),
          ),
        if (_isRider)
          ListRow(
            icon: 'map-pin',
            title: 'Request an okada',
            subtitle: 'Book a ride for yourself',
            onTap: () => _push(const CustomerHomeScreen(standalone: true)),
          ),
        ListRow(
          icon: 'bell',
          title: 'Notifications',
          subtitle: 'Open the settings of your phone',
          onTap: () => Geolocator.openAppSettings(),
        ),
        ListRow(
          icon: 'shield-check',
          title: 'Safety',
          subtitle: 'Call 112 for police, fire and ambulance',
          onTap: () => _push(SafetyScreen(asRider: _isRider, bike: _rider)),
        ),
        ListRow(icon: 'log-out', title: 'Log out', divider: false, chevron: false, onTap: _logOut),
      ],
    );
  }
}
