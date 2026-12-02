import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/push_service.dart';
import '../../core/theme.dart';
import '../admin/admin_dashboard_screen.dart';
import '../admin/rider_approvals_screen.dart';
import '../customer/customer_home_screen.dart';
import '../history/ride_history_screen.dart';
import '../rider/rider_home_screen.dart';
import '../rider/rider_registration_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.profile, required this.onRefresh});

  final Map<String, dynamic> profile;

  /// Reloads the profile (role can change after rider registration).
  final VoidCallback onRefresh;

  /// "RICHMOND MAKAFUI GAMOR" -> "Richmond"
  String _firstName() {
    final full = ('${profile['full_name'] ?? ''}').trim();
    if (full.isEmpty) return '';
    final first = full.split(RegExp(r'\s+')).first.toLowerCase();
    return first[0].toUpperCase() + first.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final role = profile['role'] as String;
    final isAdmin = role == 'admin';
    final isRider = role == 'rider';
    final roleLabel = switch (role) {
      'admin' => 'Admin',
      'rider' => 'Rider',
      _ => 'Customer',
    };

    Future<void> open(Widget screen) async {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
      onRefresh();
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          children: [
            Row(children: [
              Text('OKADA', style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: 2)),
              const Spacer(),
              IconButton(
                tooltip: 'Sign out',
                icon: const Icon(Icons.logout),
                onPressed: () async {
                  await PushService.unregister();
                  await supabase.auth.signOut();
                },
              ),
            ]),
            const SizedBox(height: 40),
            Text('Hello, ${_firstName()}', style: theme.textTheme.displaySmall),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: OkadaColors.oat, borderRadius: BorderRadius.circular(20)),
                child: Text(roleLabel, style: theme.textTheme.labelLarge),
              ),
            ),
            const SizedBox(height: 40),
            if (isAdmin) ...[
              _Tile(
                icon: Icons.dashboard_outlined,
                label: 'Dashboard',
                primary: true,
                onTap: () => open(const AdminDashboardScreen()),
              ),
              _Tile(
                icon: Icons.verified_user_outlined,
                label: 'Rider approvals',
                onTap: () => open(const RiderApprovalsScreen()),
              ),
            ] else ...[
              _Tile(
                icon: Icons.local_taxi_outlined,
                label: 'Request a ride',
                primary: true,
                onTap: () => open(const CustomerHomeScreen()),
              ),
              if (isRider)
                _Tile(
                  icon: Icons.two_wheeler,
                  label: 'Go online and get rides',
                  onTap: () => open(const RiderHomeScreen()),
                ),
              _Tile(
                icon: Icons.history,
                label: 'My rides',
                onTap: () => open(RideHistoryScreen(asRider: isRider)),
              ),
              _Tile(
                icon: Icons.badge_outlined,
                label: isRider ? 'My rider account' : 'Become a rider',
                onTap: () => open(const RiderRegistrationScreen()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap, this.primary = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final fg = primary ? OkadaColors.sand : OkadaColors.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: primary ? OkadaColors.moss : OkadaColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: primary ? BorderSide.none : const BorderSide(color: OkadaColors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
            child: Row(children: [
              Icon(icon, color: primary ? OkadaColors.sand : OkadaColors.terracotta, size: 28),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: fg, fontSize: 17),
                ),
              ),
              Icon(Icons.chevron_right, color: fg),
            ]),
          ),
        ),
      ),
    );
  }
}
