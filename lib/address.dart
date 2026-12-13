import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'ui.dart';

String addressLine(Data address) => [
  str(address['address']),
  str(address['landmark']),
  str(address['pincode']),
].where((part) => part.isNotEmpty).join(', ');

Future<void> editAddress(
  BuildContext context,
  StoreState store, {
  bool signup = false,
}) =>
    Navigator.of(context)
        .push(nativeRoute<void>(AddressPage(store: store, signup: signup)));

class AddressCard extends StatelessWidget {
  const AddressCard({super.key, required this.store, this.enabled = true});
  final StoreState store;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final data = store.address;
      final scheme = Theme.of(context).colorScheme;
      if (store.restoring) return const ContentSkeleton(rows: 2);
      return Glass(
        child: InkWell(
          onTap: enabled ? () => editAddress(context, store) : null,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconTile(Icons.location_on_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.isEmpty ? 'Add address' : str(data['name']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data.isEmpty
                            ? 'Enter your contact and address details.'
                            : addressLine(data),
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      if (data.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          '+91 ${data['phone']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  data.isEmpty ? Icons.add_rounded : Icons.edit_outlined,
                  color: scheme.primary,
                  size: 20,
                  semanticLabel: data.isEmpty ? 'Add' : 'Edit address',
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class AddressPage extends StatefulWidget {
  const AddressPage({super.key, required this.store, this.signup = false});
  final StoreState store;
  final bool signup;
  @override
  State<AddressPage> createState() => _AddressPageState();
}

class _AddressPageState extends State<AddressPage> {
  final _form = GlobalKey<FormState>();
  final _values = <String, dynamic>{};
  late final _saved = widget.store.address;
  late bool _remember = widget.store.rememberGuest;
  bool _busy = false;
  String? _error;
  bool get _guest => widget.store.token == null;

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    _form.currentState!.save();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.saveAddress(_values, remember: _remember);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiError && error.status == 401) {
        notify(context, 'Sign in again to save your address.');
        Navigator.pop(context);
      } else {
        setState(() => _error = errorText(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    String key,
    String title,
    IconData icon,
    int limit, {
    String? hint,
  }) {
    final mobile = key == 'phone' || key == 'whatsappNumber';
    final pin = key == 'pincode';
    final multiline = key == 'address';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: ValueKey(key),
        initialValue: str(_saved[key] ?? widget.store.profile?[key]),
        enabled: !_busy,
        minLines: multiline ? 2 : 1,
        maxLines: multiline ? 4 : 1,
        keyboardType: mobile
            ? TextInputType.phone
            : pin
            ? TextInputType.number
            : multiline
            ? TextInputType.multiline
            : TextInputType.text,
        textCapitalization: key == 'name'
            ? TextCapitalization.words
            : TextCapitalization.sentences,
        textInputAction: key == 'landmark'
            ? TextInputAction.done
            : TextInputAction.next,
        autofillHints: hint == null ? null : [hint],
        inputFormatters: [
          if (pin) FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(limit),
        ],
        decoration: InputDecoration(
          labelText: title,
          prefixIcon: Icon(icon, size: 20),
          errorMaxLines: 2,
        ),
        validator: (value) {
          final text = value?.trim() ?? '';
          if (key != 'landmark' && text.isEmpty)
            return 'Please enter your ${title.toLowerCase()}.';
          if (pin && text.length != 6) return 'Enter the six-digit pincode.';
          if (mobile && !validMobile(text))
            return 'Enter a valid Indian mobile number.';
          if (text.length > limit) return 'Use up to $limit characters.';
          return null;
        },
        onSaved: (value) =>
            _values[key] = mobile ? indianMobile(value!) : value!.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.signup ? 'Finish setup' : 'My address'),
          actions: [
            if (widget.signup)
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Skip'),
              ),
          ],
        ),
        body: ShopContent(
          children: [
            if (widget.signup) const SetupProgress(step: 3),
            SectionTitle(
              title: _saved.isEmpty ? 'Add address' : 'Edit address',
              icon: Icons.location_on_outlined,
            ),
            Text(
              _guest ? 'Use this address for delivery and repair visits.' : 'Saved to your account for deliveries and repairs. You can change it in Account.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Glass(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _form,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _field(
                          'name',
                          'Full name',
                          Icons.person_outline,
                          100,
                          hint: AutofillHints.name,
                        ),
                        _field(
                          'phone',
                          'Phone number',
                          Icons.call_outlined,
                          18,
                          hint: AutofillHints.telephoneNumberNational,
                        ),
                        if (_guest)
                          _field(
                            'whatsappNumber',
                            'WhatsApp number',
                            Icons.chat_bubble_outline,
                            18,
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Text(
                              'WhatsApp updates · +91 ${widget.store.profile?['phone']}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        _field(
                          'address',
                          'House, street, area and city',
                          Icons.home_outlined,
                          500,
                          hint: AutofillHints.fullStreetAddress,
                        ),
                        _field(
                          'pincode',
                          'Pincode',
                          Icons.pin_outlined,
                          6,
                          hint: AutofillHints.postalCode,
                        ),
                        _field(
                          'landmark',
                          'Landmark (optional)',
                          Icons.place_outlined,
                          160,
                        ),
                        if (_guest)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _remember,
                            onChanged: _busy
                                ? null
                                : (value) =>
                                      setState(() => _remember = value == true),
                            title: const Text('Remember on this device'),
                            subtitle: const Text(
                              'Guest details are cleared when you sign in.',
                            ),
                          ),
                        if (_error != null) FormNotice(_error!),
                        FilledButton(
                          onPressed: _busy ? null : _save,
                          child: _busy
                              ? const ButtonProgress()
                              : Text(_guest ? 'Use address' : 'Save address'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SetupProgress extends StatelessWidget {
  const SetupProgress({super.key, required this.step});
  final int step;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Semantics(
        label: 'Step $step of 3',
        child: Row(
          spacing: 6,
          children: [
            for (var index = 1; index <= 3; index++)
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: index <= step
                        ? scheme.primary
                        : scheme.primary.withValues(alpha: .14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
