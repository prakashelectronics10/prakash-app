import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'address.dart';
import 'data.dart';
import 'policies.dart';
import 'ui.dart';

void openSupport(BuildContext context, StoreState store) =>
    Navigator.of(context).push(nativeRoute<void>(CustomerForm(store: store)));

void openBooking(BuildContext context, StoreState store, Data service) =>
    Navigator.of(context)
        .push(nativeRoute<void>(CustomerForm(store: store, service: service)));

void openPolicy(
  BuildContext context,
  bool privacy,
) => Navigator.of(context).push(
  nativeRoute<void>(
    Scaffold(
      appBar: AppBar(
        title: Text(privacy ? 'Privacy Policy' : 'Terms & Conditions'),
      ),
      body: ShopContent(
        children: [
          for (final (title, text) in privacy ? privacySections : termsSections)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(text, style: const TextStyle(height: 1.48)),
                ],
              ),
            ),
        ],
      ),
    ),
  ),
);

class CustomerForm extends StatefulWidget {
  const CustomerForm({super.key, required this.store, this.service});
  final StoreState store;
  final Data? service;
  @override
  State<CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<CustomerForm> {
  final _form = GlobalKey<FormState>();
  late final _fields = {
    for (final id in ['name', 'phone', 'email', 'message'])
      id: TextEditingController(
        text: switch (id) {
          'name' => str(widget.store.profile?['name']),
          'phone' => str(widget.store.profile?['phone']),
          _ => '',
        },
      ),
  };
  List<XFile> _images = [];
  bool _busy = false;
  bool _sent = false;
  String? _error;
  bool get _booking => widget.service != null;
  String _value(String field) => _fields[field]!.text.trim();

  Future<void> _pick() async {
    try {
      final images = await ImagePicker().pickMultiImage(
        limit: 8,
        maxWidth: 1500,
        imageQuality: 82,
      );
      if (mounted && images.isNotEmpty) setState(() => _images = images);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final address = widget.store.address;
    if (_booking && address.isEmpty) {
      if (!widget.store.restoring) await editAddress(context, widget.store);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_booking) {
        final request =
            http.MultipartRequest(
                'POST',
                siteUri.resolve('/api/public/bookings'),
              )
              ..followRedirects = false
              ..fields.addAll({
                'fullName': str(address['name']),
                'phoneNumber': str(address['phone']),
                'whatsappNumber': str(address['whatsappNumber']),
                'address': str(address['address']),
                'pincode': str(address['pincode']),
                'landmark': str(address['landmark']),
                'serviceSlug': str(widget.service?['slug']),
                'repairType': str(widget.service?['title']),
                'message': _value('message'),
              });
        for (final image in _images) {
          if (await image.length() > 5 * 1024 * 1024)
            throw const ApiError('Each photo must be smaller than 5 MB.');
          request.files.add(
            await http.MultipartFile.fromPath(
              'images',
              image.path,
              filename: image.name,
            ),
          );
        }
        final response = await http.Response.fromStream(
          await widget.store.api.client
              .send(request)
              .timeout(const Duration(seconds: 75)),
        ).timeout(const Duration(seconds: 75));
        widget.store.api.decode(response);
      } else {
        await widget.store.api.request(
          '/public/contact',
          method: 'POST',
          body: {
            'name': _value('name'),
            'phone': indianMobile(_value('phone')),
            'email': _value('email'),
            'message': _value('message'),
          },
        );
      }
      if (mounted) setState(() => _sent = true);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    String id,
    String label, {
    bool required = true,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: TextFormField(
      controller: _fields[id],
      maxLines: lines,
      enabled: !_busy,
      keyboardType: id == 'phone'
          ? TextInputType.phone
          : id == 'email'
          ? TextInputType.emailAddress
          : lines > 1
          ? TextInputType.multiline
          : TextInputType.text,
      decoration: InputDecoration(labelText: label),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (id == 'phone')
          return validMobile(text)
              ? null
              : 'Enter a valid Indian mobile number.';
        if (required && text.isEmpty) return 'This field is required.';
        return null;
      },
    ),
  );

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_booking ? 'Book a service' : 'Contact & support'),
    ),
    body: Form(
      key: _form,
      child: ShopContent(
        children: [
          if (_sent) ...[
            SectionTitle(
              title: _booking ? 'Booking request received' : 'Message received',
              icon: Icons.check_circle_outline,
            ),
            Text(
              _booking ? 'We will contact you on WhatsApp about the service.' : 'The shop will respond using the contact details you provided.',
            ),
          ] else ...[
            SectionTitle(
              title: _booking
                  ? str(widget.service?['title'])
                  : 'How can we help?',
              icon: _booking
                  ? Icons.handyman_outlined
                  : Icons.support_agent_outlined,
            ),
            if (_booking) ...[
              AddressCard(store: widget.store, enabled: !_busy),
              const SizedBox(height: 16),
            ] else ...[
              _field('name', 'Full name'),
              _field('phone', 'Phone number'),
              _field('email', 'Email (optional)', required: false),
            ],
            _field(
              'message',
              _booking ? 'Describe the issue (optional)' : 'Message',
              required: !_booking,
              lines: 3,
            ),
            if (_booking)
              OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(
                  _images.isEmpty
                      ? 'Attach repair photos'
                      : '${_images.length} photos selected',
                ),
              ),
            if (_error != null) FormNotice(_error!),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: widget.store,
              builder: (context, _) => FilledButton(
                onPressed: _busy || (_booking && widget.store.restoring)
                    ? null
                    : _submit,
                child: _busy
                    ? const ButtonProgress()
                    : Text(
                        !_booking
                            ? 'Send message'
                            : widget.store.address.isEmpty
                            ? 'Add service address'
                            : 'Request booking',
                      ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
