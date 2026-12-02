import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/push_service.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../rider/rider_registration_screen.dart';

/// Profile, rider account entry and sign out.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.profile, required this.onRefresh});

  final Map<String, dynamic> profile;
  final VoidCallback onRefresh;

  String _titleCase(String s) => s
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final role = profile['role'] as String;
    final isRider = role == 'rider';
    final isAdmin = role == 'admin';
    final name = _titleCase('${profile['full_name'] ?? ''}');
    final phone = '${profile['phone'] ?? ''}';
    final roleLabel = switch (role) { 'admin' => 'Admin', 'rider' => 'Rider', _ => 'Customer' };

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            Row(children: [
              Avatar(name: name, size: 72),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: t.headlineSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  if (phone.isNotEmpty) Text(phone, style: t.bodyMedium?.copyWith(color: OkadaColors.inkSoft)),
                  const SizedBox(height: 8),
                  StatusPill(label: roleLabel, color: OkadaColors.moss, icon: Icons.verified_outlined),
                ]),
              ),
            ]),
            const SizedBox(height: 28),
            if (!isAdmin) ...[
              _Group(children: [
                InfoRow(
                  icon: Icons.badge_outlined,
                  title: isRider ? 'Rider account' : 'Become a rider',
                  subtitle: isRider ? 'Vehicle details and documents' : 'Earn with your motorbike',
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiderRegistrationScreen()));
                    onRefresh();
                  },
                ),
              ]),
              const SizedBox(height: 16),
            ],
            _Group(children: [
              InfoRow(
                icon: Icons.logout,
                title: 'Sign out',
                onTap: () async {
                  await PushService.unregister();
                  await supabase.auth.signOut();
                },
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: OkadaColors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: OkadaColors.line),
      ),
      child: Column(children: children),
    );
  }
}
