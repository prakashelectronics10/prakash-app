import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'ui.dart';

String indianMobile(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91'))
    return digits.substring(2);
  if (digits.length == 11 && digits.startsWith('0')) return digits.substring(1);
  return digits;
}

bool validMobile(String value) =>
    RegExp(r'^[6-9][0-9]{9}$').hasMatch(indianMobile(value));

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
      if (verified == true && mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthLayout(
    title: _signup ? 'Create your account' : 'Welcome back',
    description: 'Continue with your WhatsApp number.',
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
        icon: Icons.verified_user_outlined,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                status,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _code,
                enabled: !_busy && !_expired,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 25,
                  letterSpacing: 11,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  labelText: 'WhatsApp verification code',
                  counterText: '',
                ),
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                validator: (value) =>
                    (value ?? '').length == 6 ? null : 'Enter all six digits.',
                onFieldSubmitted: (_) => _verify(),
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
  });
  final String title;
  final String description;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Prakash Electronics')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 470),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 36),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: SizedBox.square(
                      dimension: 58,
                      child: Icon(
                        icon,
                        color: theme.colorScheme.onPrimaryContainer,
                        size: 28,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  title,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 25),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
