import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/ui.dart';

enum _Step { welcome, phone, code }

/// Welcome, phone number, then the 6-digit SMS code.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const _resendAfter = 60; // seconds; Supabase allows one SMS a minute

  final _phone = TextEditingController();
  final _code = TextEditingController();
  _Step _step = _Step.welcome;
  bool _busy = false;
  String? _error;
  Timer? _timer;
  int _wait = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  void _go(_Step step) => setState(() {
        _step = step;
        _error = null;
      });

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

  Future<void> _sendCode() {
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length < 9) {
      setState(() => _error = 'Enter your full phone number.');
      return Future.value();
    }
    return _run(() async {
      await supabase.auth.signInWithOtp(phone: normalizeGhPhone(_phone.text));
      _code.clear();
      _step = _Step.code;
      _startWait();
    });
  }

  void _startWait() {
    _timer?.cancel();
    _wait = _resendAfter;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  // On success the auth stream in main.dart swaps this screen automatically.
  Future<void> _verify() {
    if (_code.text.length < 6) {
      setState(() => _error = 'Enter all 6 numbers.');
      return Future.value();
    }
    return _run(() async {
      await supabase.auth.verifyOTP(
        phone: normalizeGhPhone(_phone.text),
        token: _code.text.trim(),
        type: OtpType.sms,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == _Step.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _go(_step == _Step.code ? _Step.phone : _Step.welcome);
      },
      child: switch (_step) {
        _Step.welcome => _Welcome(onContinue: () => _go(_Step.phone)),
        _Step.phone => _phonePage(),
        _Step.code => _codePage(),
      },
    );
  }

  Widget _phonePage() => PinnedPage(
        key: const ValueKey('phone'),
        header: TopBar(onBack: () => _go(_Step.welcome)),
        actions: [AppButton('Send code', busy: _busy, onPressed: _sendCode)],
        children: [
          Text('What is your\nphone number?', style: OkadaText.h2),
          const SizedBox(height: 16),
          Text('We send a 6-digit code by SMS to confirm it is you.', style: OkadaText.bodyMuted),
          const SizedBox(height: 22),
          LabeledField(
            label: 'Phone number',
            child: _PhoneField(controller: _phone, onSubmitted: _busy ? null : _sendCode),
          ),
          ErrorLine(_error),
        ],
      );

  Widget _codePage() => PinnedPage(
        key: const ValueKey('code'),
        header: TopBar(onBack: () => _go(_Step.phone)),
        actions: [AppButton('Confirm', busy: _busy, onPressed: _verify)],
        children: [
          Text('Enter the 6-digit code', style: OkadaText.h2),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Sent to ${phoneIntl(normalizeGhPhone(_phone.text))}. ', style: OkadaText.bodyMuted),
            TextLink('Change number', onTap: _busy ? null : () => _go(_Step.phone)),
          ]),
          const SizedBox(height: 6),
          CodeBoxes(controller: _code, length: 6, onChanged: () => setState(() => _error = null), onDone: _verify),
          const SizedBox(height: 6),
          if (_wait > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Send a new code in 0:${_wait.toString().padLeft(2, '0')}', style: OkadaText.small),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink('Send a new code', onTap: _busy ? null : _sendCode),
            ),
          ErrorLine(_error, top: 4),
        ],
      );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onContinue});
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final buttons = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppButton('Create account', onPressed: onContinue),
      const SizedBox(height: 10),
      AppButton('I already have an account', kind: ButtonKind.text, onPressed: onContinue),
    ]);
    final large = largeText(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kDarkStatusBar,
      child: Scaffold(
        body: LayoutBuilder(builder: (context, box) {
          final short = box.maxHeight < 720;
          final top = MediaQuery.paddingOf(context).top;
          final picture = large ? top + 76 : box.maxHeight * (short ? 0.38 : 0.497);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: picture,
              child: Stack(fit: StackFit.expand, children: [
                if (large)
                  const ColoredBox(color: OkadaColors.leaf)
                else if (short)
                  const ClipRect(
                    child: Illustration('scene-wide', fit: BoxFit.cover, alignment: Alignment.centerRight),
                  )
                else
                  const ClipRect(child: Illustration('scene-tall', fit: BoxFit.cover)),
                SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20, box.maxHeight * 0.015, 20, 0),
                      child: Wordmark(width: short && !large ? 124 : 150),
                    ),
                  ),
                ),
              ]),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('A verified okada,\nat the price you\nwere shown', style: OkadaText.h1),
                  const SizedBox(height: 12),
                  Text(
                    'See your fare and your rider before you get on. Pay with Mobile Money when you arrive.',
                    style: OkadaText.bodyMuted,
                  ),
                  if (large) ...[const SizedBox(height: 24), buttons],
                ]),
              ),
            ),
            if (!large)
              SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), child: buttons)),
          ]);
        }),
      ),
    );
  }
}

class _PhoneField extends StatelessWidget {
  const _PhoneField({required this.controller, this.onSubmitted});
  final TextEditingController controller;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final style = archivo(20, weight: 600, height: 1.3, tabular: true);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.phone,
        autofillHints: const [AutofillHints.telephoneNumberNational],
        textInputAction: TextInputAction.done,
        inputFormatters: [_GhPhoneFormatter()],
        onSubmitted: (_) => onSubmitted?.call(),
        style: style,
        decoration: InputDecoration(
          contentPadding: const EdgeInsets.fromLTRB(0, 19, 16, 19),
          prefixIconConstraints: const BoxConstraints(),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('+233', style: style),
              const SizedBox(width: 12),
              Container(width: 1, height: 26, color: OkadaColors.fieldBorder),
              const SizedBox(width: 14),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Groups the number as it is typed: 24 555 0142 (a leading 0 or 233 is fine).
class _GhPhoneFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var d = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('233') && d.length > 9) d = d.substring(3);
    if (d.startsWith('0')) d = d.substring(1);
    if (d.length > 9) d = d.substring(0, 9);
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 2 || i == 5) b.write(' ');
      b.write(d[i]);
    }
    return TextEditingValue(text: '$b', selection: TextSelection.collapsed(offset: b.length));
  }
}

/// One box per digit, with one real text field behind them.
class CodeBoxes extends StatefulWidget {
  const CodeBoxes({super.key, required this.controller, required this.length, this.onChanged, this.onDone});
  final TextEditingController controller;
  final int length;
  final VoidCallback? onChanged;
  final VoidCallback? onDone;

  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    return SizedBox(
      height: 62,
      child: Stack(children: [
        ExcludeSemantics(
          child: Row(children: [
            for (var i = 0; i < widget.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kButtonRadius),
                    border: i == text.length && _focus.hasFocus
                        ? Border.all(color: OkadaColors.forest, width: 2)
                        : Border.all(color: OkadaColors.fieldBorder),
                  ),
                  child: Text(
                    i < text.length ? text[i] : '',
                    textScaler: TextScaler.noScaling,
                    style: archivo(26, weight: 700, height: 1.1, tabular: true),
                  ),
                ),
              ),
            ],
          ]),
        ),
        Positioned.fill(
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            autofocus: true,
            showCursor: false,
            enableInteractiveSelection: false,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(widget.length)],
            style: const TextStyle(color: Colors.transparent, fontSize: 1),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              semanticCounterText: '${widget.length}-digit code',
            ),
            expands: true,
            maxLines: null,
            onChanged: (v) {
              widget.onChanged?.call();
              if (v.length == widget.length) widget.onDone?.call();
            },
          ),
        ),
      ]),
    );
  }
}
