import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/push_service.dart';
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

  @override
  Widget build(BuildContext context) {
    final role = profile['role'] as String;

    Future<void> open(Widget screen) async {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
      onRefresh();
    }

    Widget primary(IconData icon, String label, Widget screen) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(onPressed: () => open(screen), icon: Icon(icon), label: Text(label)),
        );

    Widget secondary(IconData icon, String label, Widget screen) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(onPressed: () => open(screen), icon: Icon(icon), label: Text(label)),
        );

    final isAdmin = role == 'admin';
    final isRider = role == 'rider';

    return Scaffold(
      appBar: AppBar(
        title: const Text('OKADA'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await PushService.unregister();
              await supabase.auth.signOut();
            },
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Hello ${profile['full_name']}', textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 24),
              if (isAdmin) ...[
                primary(Icons.dashboard, 'Dashboard', const AdminDashboardScreen()),
                primary(Icons.verified_user, 'Rider approvals', const RiderApprovalsScreen()),
              ] else ...[
                if (isRider) primary(Icons.two_wheeler, 'Go online and get rides', const RiderHomeScreen()),
                primary(Icons.local_taxi, 'Request a ride', const CustomerHomeScreen()),
                secondary(Icons.history, 'My rides', RideHistoryScreen(asRider: isRider)),
                secondary(
                  Icons.badge,
                  isRider ? 'My rider account' : 'Become a rider',
                  const RiderRegistrationScreen(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
