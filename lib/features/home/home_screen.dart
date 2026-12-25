import 'package:flutter/material.dart';

import '../../core/ui.dart';
import '../account/account_screen.dart';
import '../admin/admin_dashboard_screen.dart';
import '../admin/admin_riders_screen.dart';
import '../admin/complaints_screen.dart';
import '../admin/rider_approvals_screen.dart';
import '../customer/customer_home_screen.dart';
import '../customer/payment_screen.dart';
import '../history/ride_history_screen.dart';
import '../rider/earnings_screen.dart';
import '../rider/rider_home_screen.dart';

/// App shell: bottom tabs for the person's role.
/// The first tab stays alive so the map and live trip survive switching;
/// list tabs reload each time they are opened.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.profile, required this.onRefresh});

  final Map<String, dynamic> profile;

  /// Reloads the profile (role can change after rider registration).
  final VoidCallback onRefresh;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _Tab {
  const _Tab(this.label, this.icon, this.build);
  final String label;
  final String icon;
  final Widget Function(Key key) build;
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  final Map<int, int> _visits = {0: 0}; // tab -> times opened
  bool _fullScreen = false;

  String get _role => widget.profile['role'] as String;

  void _setFullScreen(bool value) {
    if (!mounted || value == _fullScreen) return;
    setState(() {
      _fullScreen = value;
      if (value) _index = 0; // a request or trip always comes to the front
    });
  }

  @override
  void didUpdateWidget(HomeScreen old) {
    super.didUpdateWidget(old);
    if (old.profile['role'] != _role) {
      _index = 0;
      _fullScreen = false;
    }
  }

  void _open(int i) => setState(() {
        _index = i;
        if (i != 0) _visits[i] = (_visits[i] ?? 0) + 1;
      });

  List<_Tab> get _tabs {
    final account = _Tab(
      'Account',
      'circle-user-round',
      (k) => AccountScreen(key: k, profile: widget.profile, onRefresh: widget.onRefresh),
    );
    return switch (_role) {
      'admin' => [
          _Tab('Live', 'radar', (k) => AdminDashboardScreen(key: k, onOpenTab: _open)),
          _Tab('Riders', 'motorbike', (k) => AdminRidersScreen(key: k)),
          _Tab('Documents', 'file-search', (k) => RiderApprovalsScreen(key: k)),
          _Tab('Complaints', 'message-square-warning', (k) => ComplaintsScreen(key: k)),
          account,
        ],
      'rider' => [
          _Tab('Ride', 'map', (k) => RiderHomeScreen(key: k, profile: widget.profile, onFullScreen: _setFullScreen)),
          _Tab('Earnings', 'banknote', (k) => EarningsScreen(key: k)),
          _Tab('Trips', 'clock-3', (k) => RideHistoryScreen(key: k, asRider: true)),
          account,
        ],
      _ => [
          _Tab('Ride', 'map', (k) => CustomerHomeScreen(key: k, onFullScreen: _setFullScreen)),
          _Tab('Trips', 'clock-3', (k) => RideHistoryScreen(key: k, asRider: false)),
          _Tab('Payment', 'wallet-cards', (k) => PaymentScreen(key: k)),
          account,
        ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open(0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            for (var i = 0; i < tabs.length; i++)
              _visits.containsKey(i) ? tabs[i].build(ValueKey('$_role-$i-${_visits[i]}')) : const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: _fullScreen ? null : _TabBar(tabs: tabs, index: _index, onTap: _open),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tabs, required this.index, required this.onTap});
  final List<_Tab> tabs;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    // Labels grow with the phone's text size, but not so far that they collide.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: tabs.length > 4 ? 1.0 : 1.2);
    return Container(
      decoration: const BoxDecoration(
        color: OkadaColors.white,
        border: Border(top: BorderSide(color: OkadaColors.line)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Row(children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        AppIcon(
                          i == index ? '${tabs[i].icon}-active' : tabs[i].icon,
                          size: 23,
                          color: i == index ? OkadaColors.forest : OkadaColors.muted,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tabs[i].label,
                          maxLines: 1,
                          textScaler: scaler,
                          style: archivo(
                            13,
                            weight: i == index ? 700 : 500,
                            width: tabs.length > 4 ? 88 : 100,
                            height: 1.2,
                            color: i == index ? OkadaColors.forest : OkadaColors.muted,
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
