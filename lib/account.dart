import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'data.dart';
import 'catalog.dart';
import 'site_page.dart';
import 'ui.dart';

class AccountPage extends StatefulWidget {
  const AccountPage(this.store, {super.key});
  final StoreState store;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool _busy = false;
  bool _openingOrders = false;
  StoreState get store => widget.store;

  Future<void> _action(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on ApiError catch (error) {
      if (error.status == 401 && store.token != null)
        await store.clearSession();
      if (mounted) notify(context, error.message);
    } catch (_) {
      if (mounted)
        notify(context, 'Could not complete the request. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editName(String existing) async {
    final controller = TextEditingController(text: existing);
    final form = GlobalKey<FormState>();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit name'),
        content: Form(
          key: form,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Full name'),
            maxLength: 100,
            textCapitalization: TextCapitalization.words,
            validator: (value) =>
                (value ?? '').trim().length < 2 ? 'Enter your full name' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate())
                Navigator.pop(dialogContext, controller.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value == existing || !mounted) return;
    await _action(() async {
      final profile = mapOf(
        await store.api.request(
          '/customer-app/profile',
          method: 'PATCH',
          body: {'name': value},
          token: store.token,
        ),
      );
      await store.saveProfile(profile);
      if (mounted) notify(context, 'Name updated.');
    });
  }

  Future<void> _photo() async {
    await _action(() async {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 768,
        maxHeight: 768,
        imageQuality: 86,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024)
        throw const ApiError('Choose an image smaller than 5 MB.');
      await store.saveProfile(await store.api.photo(bytes, store.token!));
      if (mounted) notify(context, 'Profile photo updated.');
    });
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You can sign in again with your WhatsApp number.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _action(store.logout);
  }

  ImageProvider? _avatar(String value) {
    if (!value.startsWith('data:image/jpeg;base64,')) return null;
    try {
      return MemoryImage(base64Decode(value.substring(value.indexOf(',') + 1)));
    } catch (_) {
      return null;
    }
  }

  Widget _setting(
    IconData icon,
    String label,
    VoidCallback? onTap, {
    String? subtitle,
  }) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: subtitle == null ? null : Text(subtitle),
    trailing: const Icon(Icons.chevron_right, size: 20),
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final profile = store.profile;
      final scheme = Theme.of(context).colorScheme;
      final avatar = _avatar(str(profile?['avatar']));
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 118),
        children: [
          if (store.restoring)
            const LinearProgressIndicator()
          else if (profile == null)
            Glass(
              radius: 23,
              child: Padding(
                padding: const EdgeInsets.all(21),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(Icons.person_outline, color: scheme.primary),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Your Prakash account',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    const Text('Sign in with a code sent to your WhatsApp.'),
                    const SizedBox(height: 15),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => _auth(context, true),
                          child: const Text('Create account'),
                        ),
                        OutlinedButton(
                          onPressed: () => _auth(context, false),
                          child: const Text('Sign in'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            Glass(
              radius: 23,
              child: Padding(
                padding: const EdgeInsets.all(17),
                child: Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          radius: 32,
                          backgroundColor: scheme.primaryContainer,
                          foregroundImage: avatar,
                          child: avatar == null
                              ? Icon(
                                  Icons.person,
                                  color: scheme.primary,
                                  size: 30,
                                )
                              : null,
                        ),
                        Positioned(
                          bottom: -4,
                          right: -5,
                          child: IconButton.filledTonal(
                            tooltip: 'Change profile photo',
                            onPressed: _busy ? null : _photo,
                            icon: const Icon(
                              Icons.camera_alt_outlined,
                              size: 15,
                            ),
                            constraints: const BoxConstraints.tightFor(
                              width: 34,
                              height: 34,
                            ),
                            padding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 17),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            str(profile['name']),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '+91 ${profile['phone']}',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit name',
                      onPressed: _busy
                          ? null
                          : () => _editName(str(profile['name'])),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 14),
          Card(
            child: Column(
              children: [
                _setting(
                  Icons.receipt_long_outlined,
                  'My orders',
                  store.restoring ? null : _myOrders,
                ),
                _setting(
                  Icons.shopping_bag_outlined,
                  'Shopping cart',
                  () => showCart(context, store),
                ),
                _setting(
                  Icons.support_agent_outlined,
                  'Contact & support',
                  () => openSite(
                    context,
                    'Contact & support',
                    siteUri.resolve('/contact'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: const Text('Dark appearance'),
                  value: store.dark,
                  onChanged: store.setDark,
                ),
                _setting(
                  Icons.privacy_tip_outlined,
                  'Privacy policy',
                  () => openSite(
                    context,
                    'Privacy policy',
                    siteUri.resolve('/privacy-policy'),
                  ),
                ),
                _setting(
                  Icons.description_outlined,
                  'Terms of service',
                  () => openSite(
                    context,
                    'Terms of service',
                    siteUri.resolve('/terms-and-conditions'),
                  ),
                ),
              ],
            ),
          ),
          if (profile != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _logout,
                icon: const Icon(Icons.logout),
                label: const Text('Log out'),
              ),
            ),
        ],
      );
    },
  );

  Future<void> _myOrders() async {
    if (_openingOrders) return;
    _openingOrders = true;
    try {
      if (store.token == null) await _auth(context, false);
      if (mounted && store.token != null) await openOrders(context, store);
    } finally {
      _openingOrders = false;
    }
  }

  Future<void> _auth(BuildContext context, bool signup) => Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (_) => AuthPage(store: store, signup: signup),
        ),
      );
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.store, required this.signup});
  final StoreState store;
  final bool signup;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _form = GlobalKey<FormState>();
  late bool _signup = widget.signup;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _challenge;
  String? _error;
  bool _busy = false;
  Timer? _timer;
  int _remaining = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  void _startTime(int seconds) {
    _timer?.cancel();
    final availableAt = DateTime.now().add(Duration(seconds: seconds));
    _remaining = seconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(
        () => _remaining =
            ((availableAt.difference(DateTime.now()).inMilliseconds + 999) ~/
                    1000)
                .clamp(0, seconds),
      );
      if (_remaining == 0) timer.cancel();
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is ApiError
              ? error.message
              : 'Something went wrong. Please try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send({bool resend = false}) async {
    if (!resend && !_form.currentState!.validate()) return;
    await _perform(() async {
      final data = mapOf(
        await widget.store.api.request(
          '/customer-app/otp/send',
          method: 'POST',
          body: {
            'phone': _phone.text.trim(),
            if (_signup) 'name': _name.text.trim(),
            if (resend) 'challengeId': _challenge,
          },
        ),
      );
      if (str(data['challengeId']).isEmpty)
        throw const ApiError('Could not start WhatsApp verification.');
      if (!mounted) return;
      _code.clear();
      setState(() {
        _challenge = str(data['challengeId']);
        _startTime(
          ((amount(data['resendAvailableInMs']) ?? 45000) / 1000).ceil(),
        );
      });
    });
  }

  Future<void> _verify() async {
    if (!_form.currentState!.validate()) return;
    await _perform(() async {
      final result = mapOf(
        await widget.store.api.request(
          '/customer-app/otp/verify',
          method: 'POST',
          body: {
            'challengeId': _challenge,
            'phone': _phone.text.trim(),
            'otp': _code.text.trim(),
          },
        ),
      );
      await widget.store.signIn(result);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      notify(
        context,
        _signup ? 'Welcome to Prakash Electronics.' : 'Signed in successfully.',
      );
      navigator.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final verification = _challenge != null;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Prakash Electronics')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
              shrinkWrap: true,
              children: [
                Glass(
                  radius: 28,
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: CircleAvatar(
                              radius: 26,
                              backgroundColor: scheme.primaryContainer,
                              child: Icon(
                                verification
                                    ? Icons.verified_user_outlined
                                    : Icons.person_outline_rounded,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            verification
                                ? 'Verify your number'
                                : _signup
                                ? 'Create your account'
                                : 'Welcome back',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            verification
                                ? 'Enter the six-digit code sent to +91 ${_phone.text}.'
                                : 'Use your WhatsApp number to access your account.',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 18),
                          if (!verification && _signup) ...[
                            TextFormField(
                              controller: _name,
                              enabled: !_busy,
                              maxLength: 100,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Full name',
                                prefixIcon: Icon(Icons.badge_outlined),
                              ),
                              validator: (value) =>
                                  (value ?? '').trim().length < 2
                                  ? 'Enter your full name'
                                  : null,
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (!verification)
                            TextFormField(
                              controller: _phone,
                              enabled: !_busy,
                              maxLength: 10,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.done,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'WhatsApp number',
                                prefixText: '+91  ',
                              ),
                              validator: (value) =>
                                  RegExp(r'^[6-9]\d{9}$').hasMatch(value ?? '')
                                  ? null
                                  : 'Enter a valid 10-digit number',
                              onFieldSubmitted: (_) => _send(),
                            )
                          else
                            TextFormField(
                              controller: _code,
                              enabled: !_busy,
                              maxLength: 6,
                              autofocus: true,
                              keyboardType: TextInputType.number,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'WhatsApp verification code',
                              ),
                              validator: (value) => (value ?? '').length != 6
                                  ? 'Enter all six digits'
                                  : null,
                              onFieldSubmitted: (_) => _verify(),
                            ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 5,
                                bottom: 10,
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(color: scheme.error),
                              ),
                            ),
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : verification
                                ? _verify
                                : _send,
                            child: _busy
                                ? const SizedBox.square(
                                    dimension: 19,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    verification
                                        ? 'Verify & continue'
                                        : 'Send WhatsApp code',
                                  ),
                          ),
                          if (!verification)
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
                          if (verification)
                            Row(
                              children: [
                                Expanded(
                                  child: TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => setState(() {
                                            _challenge = null;
                                            _error = null;
                                            _timer?.cancel();
                                          }),
                                    child: const Text('Change number'),
                                  ),
                                ),
                                Expanded(
                                  child: TextButton(
                                    onPressed: _busy || _remaining > 0
                                        ? null
                                        : () => _send(resend: true),
                                    child: Text(
                                      _remaining > 0
                                          ? 'Resend in ${_remaining}s'
                                          : 'Resend code',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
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
