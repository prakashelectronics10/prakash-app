import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'address.dart';
import 'data.dart';
import 'ui.dart';

export 'data.dart' show indianMobile, validMobile;

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.store, required this.signup});
  final StoreState store;
  final bool signup;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _form = GlobalKey<FormState>();
  late bool _signup = widget.signup;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final phone = indianMobile(_phone.text);
    final name = _signup ? _name.text.trim() : '';
    try {
      final challenge = await _requestCode(widget.store, phone, name);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      final verified = await Navigator.of(context).push<bool>(
        nativeRoute(
          VerificationPage(
            store: widget.store,
            phone: phone,
            name: name,
            challenge: challenge,
          ),
        ),
      );
      if (verified != true || !mounted) return;
      if (_signup && widget.store.address.isEmpty) {
        await editAddress(context, widget.store, signup: true);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthLayout(
    title: _signup ? 'Create your account' : 'Welcome back',
    description: _signup
        ? 'Verify your WhatsApp number to track orders and save your address.'
        : 'We’ll send a six-digit code to your WhatsApp.',
    step: _signup ? 1 : null,
    icon: _signup
        ? Icons.person_add_alt_1_outlined
        : Icons.lock_outline_rounded,
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeInOutCubic,
            child: !_signup
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: TextFormField(
                      controller: _name,
                      enabled: !_busy,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                      inputFormatters: [LengthLimitingTextInputFormatter(100)],
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                      validator: (value) => (value ?? '').trim().length < 2
                          ? 'Enter your full name.'
                          : null,
                    ),
                  ),
          ),
          TextFormField(
            controller: _phone,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'WhatsApp number',
              prefixText: '+91  ',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            maxLength: 18,
            buildCounter: (
              _, {
              required currentLength,
              required isFocused,
              maxLength,
            }) => null,
            onFieldSubmitted: (_) => _send(),
            validator: (value) => validMobile(value ?? '')
                ? null
                : 'Enter a valid Indian mobile number.',
          ),
          if (_error != null) FormNotice(_error!),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _send,
            icon: _busy
                ? const ButtonProgress()
                : const Icon(Icons.arrow_forward_rounded, size: 18),
            label: Text(_busy ? 'Sending code…' : 'Send WhatsApp code'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _signup = !_signup;
                    _error = null;
                  }),
            child: Text(
              _signup
                  ? 'Already have an account? Sign in'
                  : 'New here? Create an account',
            ),
          ),
        ],
      ),
    ),
  );
}

Future<Data> _requestCode(
  StoreState store,
  String phone,
  String name, {
  String? challenge,
}) async {
  final data = mapOf(
    await store.api.request(
      '/customer-app/otp/send',
      method: 'POST',
      timeout: const Duration(seconds: 75),
      body: {
        'phone': phone,
        if (name.isNotEmpty) 'name': name,
        if (challenge != null) 'challengeId': challenge,
      },
    ),
  );
  if (str(data['challengeId']).isEmpty)
    throw const ApiError('Could not start WhatsApp verification.');
  return data;
}

class VerificationPage extends StatefulWidget {
  const VerificationPage({
    super.key,
    required this.store,
    required this.phone,
    required this.name,
    required this.challenge,
  });
  final StoreState store;
  final String phone;
  final String name;
  final Data challenge;

  @override
  State<VerificationPage> createState() => _VerificationPageState();
}

class _VerificationPageState extends State<VerificationPage> {
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  late Data _challenge;
  late DateTime _resendAt;
  late DateTime _expiresAt;
  Timer? _timer;
  bool _checking = false;
  bool _busy = false;
  int _tick = 0;
  String _status = 'pending';
  String? _error;

  @override
  void initState() {
    super.initState();
    _use(widget.challenge);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _tick++);
      if (_tick % 7 == 0) unawaited(_checkDelivery());
    });
  }

  void _use(Data value) {
    _challenge = value;
    final now = DateTime.now();
    _resendAt = now.add(
      Duration(
        milliseconds: (amount(value['resendAvailableInMs']) ?? 45000).toInt(),
      ),
    );
    _expiresAt = now.add(
      Duration(milliseconds: (amount(value['expiresInMs']) ?? 300000).toInt()),
    );
    _status = 'pending';
    _code.clear();
  }

  int get _seconds =>
      ((_resendAt.difference(DateTime.now()).inMilliseconds + 999) ~/ 1000)
          .clamp(0, 3600);
  bool get _expired => !DateTime.now().isBefore(_expiresAt);

  Future<void> _checkDelivery() async {
    if (_checking || _busy || _expired || _status != 'pending') return;
    _checking = true;
    final id = str(_challenge['challengeId']);
    try {
      final response = mapOf(
        await widget.store.api.request(
          '/customer-app/otp/status',
          method: 'POST',
          body: {'phone': widget.phone, 'challengeId': id},
        ),
      );
      if (mounted && id == str(_challenge['challengeId'])) {
        setState(() => _status = str(response['status']));
      }
    } on ApiError catch (_) {
      // A missing delivery receipt does not invalidate the code.
    } finally {
      _checking = false;
    }
  }

  Future<void> _run(Future<void> Function() run) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await run();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    if (_expired || !_form.currentState!.validate()) return;
    await _run(() async {
      final account = mapOf(
        await widget.store.api.request(
          '/customer-app/otp/verify',
          method: 'POST',
          body: {
            'phone': widget.phone,
            'challengeId': _challenge['challengeId'],
            'otp': _code.text.trim(),
          },
        ),
      );
      await widget.store.signIn(account);
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  Future<void> _resend() => _run(() async {
    final next = await _requestCode(
      widget.store,
      widget.phone,
      widget.name,
      challenge: _expired ? null : str(_challenge['challengeId']),
    );
    if (mounted) setState(() => _use(next));
  });

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _expired
        ? 'This code expired. Request a fresh code.'
        : _status == 'failed'
        ? 'WhatsApp reported a delivery failure. Check the number or resend the code.'
        : _status == 'delivered'
        ? 'Code delivered. Check your WhatsApp messages.'
        : 'Check your WhatsApp messages for the six-digit code.';
    return PopScope(
      canPop: !_busy,
      child: AuthLayout(
        title: 'Verify your number',
        description: 'WhatsApp · +91 ${widget.phone}',
        step: widget.name.isEmpty ? null : 2,
        icon: Icons.verified_user_outlined,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  status,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _expired || _status == 'failed'
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              _CodeField(
                controller: _code,
                enabled: !_busy && !_expired,
                onSubmit: _verify,
              ),
              if (_error != null) FormNotice(_error!),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy || _expired ? null : _verify,
                child: _busy
                    ? const ButtonProgress()
                    : const Text('Verify & continue'),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: const Text('Change number'),
                  ),
                  TextButton(
                    onPressed: _busy || _seconds > 0 ? null : _resend,
                    child: Text(
                      _seconds > 0 ? 'Resend in ${_seconds}s' : 'Resend code',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.child,
    this.step,
  });
  final String title;
  final String description;
  final int? step;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Prakash Electronics')),
      body: StoreBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                children: [
                  if (step != null) SetupProgress(step: step!),
                  Glass(
                    radius: 26,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 24, 18, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(child: IconTile(icon, size: 56)),
                          const SizedBox(height: 18),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.65,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            description,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 24),
                          child,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// A single native input keeps pasting, backspace and OTP autofill intact.
class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.controller,
    required this.enabled,
    required this.onSubmit,
  });
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        Semantics(
          label: 'WhatsApp verification code',
          child: TextFormField(
            controller: controller,
            enabled: enabled,
            autofocus: true,
            textAlign: TextAlign.center,
            showCursor: false,
            cursorColor: Colors.transparent,
            style: const TextStyle(
              color: Colors.transparent,
              fontSize: 16,
              height: 1,
            ),
            decoration: const InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 19),
            ),
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            validator: (value) =>
                (value ?? '').length == 6 ? null : 'Enter all six digits.',
            onFieldSubmitted: (_) => onSubmit(),
          ),
        ),
        IgnorePointer(
          child: ExcludeSemantics(
            child: ValueListenableBuilder(
              valueListenable: controller,
              builder: (_, value, _) => Row(
                spacing: 6,
                children: [
                  for (var i = 0; i < 6; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 140),
                        height: 54,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: enabled && i == value.text.length
                                ? scheme.primary
                                : scheme.outlineVariant,
                            width: enabled && i == value.text.length ? 2 : 1,
                          ),
                        ),
                        child: FittedBox(
                          child: Text(
                            i < value.text.length ? value.text[i] : '',
                            style: const TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
