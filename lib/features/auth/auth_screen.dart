import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/legacy_ui.dart';
import '../../core/config.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Something went wrong. Check your network and try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendCode() => _run(() async {
        await supabase.auth.signInWithOtp(phone: normalizeGhPhone(_phone.text));
        _codeSent = true;
      });

  // On success the auth stream in main.dart swaps this screen automatically.
  Future<void> _verify() => _run(() async {
        await supabase.auth.verifyOTP(
          phone: normalizeGhPhone(_phone.text),
          token: _code.text.trim(),
          type: OtpType.sms,
        );
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 48, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(color: OkadaColors.terracotta, shape: BoxShape.circle),
                  child: const Icon(Icons.two_wheeler, color: OkadaColors.sand, size: 26),
                ),
                const SizedBox(width: 12),
                Text('OKADA', style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: 2)),
              ]),
              const SizedBox(height: 64),
              Text(_codeSent ? 'Enter your code' : 'Sign in', style: theme.textTheme.displaySmall),
              const SizedBox(height: 8),
              Text(
                _codeSent
                    ? 'We sent a 6-digit code to +233 ${_phone.text.trim()}.'
                    : 'Sign in with your phone number.',
                style: theme.textTheme.bodyLarge?.copyWith(color: OkadaColors.inkSoft),
              ),
              const SizedBox(height: 32),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                switchInCurve: Curves.easeInOut,
                child: !_codeSent
                    ? TextField(
                        key: const ValueKey('phone'),
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone number',
                          hintText: '024 123 4567',
                          prefixText: '+233 ',
                        ),
                      )
                    : TextField(
                        key: const ValueKey('code'),
                        controller: _code,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(labelText: '6-digit code', counterText: ''),
                      ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : (_codeSent ? _verify : _sendCode),
                child: _busy
                    ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: OkadaColors.sand),
                      )
                    : Text(_codeSent ? 'Verify' : 'Send code'),
              ),
              if (_codeSent)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _codeSent = false),
                  child: const Text('Use a different number'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
