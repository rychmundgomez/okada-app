import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../core/prefs.dart';
import '../../core/push_service.dart';
import '../../core/ui.dart';
import '../auth/splash_screen.dart';
import 'home_screen.dart';

/// Loads the signed-in user's profile, asks for a name on first login,
/// then shows the home screen for their role.
class AppGate extends StatefulWidget {
  const AppGate({super.key});

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> {
  Map<String, dynamic>? _profile;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    PushService.init();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final p = await supabase
          .from('profiles')
          .select('id, role, full_name, phone')
          .eq('id', supabase.auth.currentUser!.id)
          .single();
      Prefs.setLastRole('${p['role']}');
      if (mounted) setState(() => _profile = p);
    } catch (_) {
      // Keep the screen when a later refresh fails.
      if (mounted && _profile == null) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (_failed) {
      return PinnedPage(
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
        actions: [
          AppButton('Try again', onPressed: _load),
          AppButton('Log out', kind: ButtonKind.text, onPressed: () => supabase.auth.signOut()),
        ],
        children: [
          const AppIcon('cloud-off', size: 34, color: OkadaColors.muted),
          const SizedBox(height: 16),
          Text('We could not open your account', style: OkadaText.h2),
          const SizedBox(height: 12),
          Text('Check your network and try again.', style: OkadaText.bodyMuted),
        ],
      );
    }
    if (profile == null) return SplashScreen(rider: Prefs.lastRole == 'rider');
    final name = (profile['full_name'] as String?)?.trim() ?? '';
    if (name.isEmpty) return NameScreen(onDone: _load);
    return HomeScreen(profile: profile, onRefresh: _load);
  }
}

/// Asks for the full name. Used on first login and from Account.
class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.onDone, this.initial, this.isCustomer = true});
  final VoidCallback onDone;

  /// Set when editing a name that already exists.
  final String? initial;
  final bool isCustomer;

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  late final _name = TextEditingController(text: widget.initial);
  bool _busy = false;
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter your full name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.from('profiles').update({'full_name': name}).eq('id', supabase.auth.currentUser!.id);
      widget.onDone();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PinnedPage(
      header: _editing ? const TopBar(title: 'Personal details') : null,
      padding: EdgeInsets.fromLTRB(20, _editing ? 16 : 72, 20, 20),
      actions: [AppButton(_editing ? 'Save' : 'Finish', busy: _busy, onPressed: _save)],
      children: [
        if (!_editing) ...[Text('Your name', style: OkadaText.h2), const SizedBox(height: 20)],
        LabeledField(
          label: 'Full name',
          help: widget.isCustomer ? 'Your rider sees your first name only.' : null,
          child: TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            style: archivo(17, weight: 500),
            onSubmitted: (_) => _busy ? null : _save(),
          ),
        ),
        ErrorLine(_error),
      ],
    );
  }
}
