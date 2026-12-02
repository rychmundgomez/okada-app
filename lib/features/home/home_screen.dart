import 'package:flutter/material.dart';

import '../account/account_screen.dart';
import '../admin/admin_dashboard_screen.dart';
import '../admin/rider_approvals_screen.dart';
import '../customer/customer_home_screen.dart';
import '../history/ride_history_screen.dart';
import '../rider/rider_home_screen.dart';

/// App shell: bottom navigation with 3-4 destinations depending on role.
/// Tabs are built the first time they are opened and then kept alive, so the
/// map and the rider's live state survive switching tabs.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.profile, required this.onRefresh});

  final Map<String, dynamic> profile;

  /// Reloads the profile (role can change after rider registration).
  final VoidCallback onRefresh;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon, this.build);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() build;
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  final Set<int> _opened = {0};
  int _historyVersion = 0;

  String get _role => widget.profile['role'] as String;

  List<_Tab> get _tabs {
    final account = _Tab(
      'Account',
      Icons.person_outline,
      Icons.person,
      () => AccountScreen(profile: widget.profile, onRefresh: widget.onRefresh),
    );
    switch (_role) {
      case 'admin':
        return [
          _Tab('Dashboard', Icons.dashboard_outlined, Icons.dashboard, () => const AdminDashboardScreen()),
          _Tab('Approvals', Icons.verified_user_outlined, Icons.verified_user, () => const RiderApprovalsScreen()),
          account,
        ];
      case 'rider':
        return [
          _Tab('Ride', Icons.local_taxi_outlined, Icons.local_taxi, () => const CustomerHomeScreen()),
          _Tab('Drive', Icons.two_wheeler_outlined, Icons.two_wheeler, () => const RiderHomeScreen()),
          _Tab('Trips', Icons.receipt_long_outlined, Icons.receipt_long,
              () => RideHistoryScreen(key: ValueKey(_historyVersion), asRider: true)),
          account,
        ];
      default:
        return [
          _Tab('Ride', Icons.local_taxi_outlined, Icons.local_taxi, () => const CustomerHomeScreen()),
          _Tab('Rides', Icons.receipt_long_outlined, Icons.receipt_long,
              () => RideHistoryScreen(key: ValueKey(_historyVersion), asRider: false)),
          account,
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    if (_index >= tabs.length) _index = 0;
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < tabs.length; i++) _opened.contains(i) ? tabs[i].build() : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFC9B898)))),
        child: NavigationBar(
          selectedIndex: _index,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) => setState(() {
            _index = i;
            _opened.add(i);
            if (tabs[i].label == 'Rides' || tabs[i].label == 'Trips') _historyVersion++;
          }),
          destinations: [
            for (final t in tabs)
              NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selectedIcon), label: t.label),
          ],
        ),
      ),
    );
  }
}
