import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'auth.dart';
import 'data.dart';
import 'catalog.dart';
import 'checkout.dart';
import 'shop_screens.dart';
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
                  () => openSupport(context, store),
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
                  () => openPolicy(context, true),
                ),
                _setting(
                  Icons.description_outlined,
                  'Terms of service',
                  () => openPolicy(context, false),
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
