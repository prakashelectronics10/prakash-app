import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'auth.dart';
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

void openReviews(BuildContext context, StoreState store, Product product) =>
    Navigator.of(context)
        .push(nativeRoute<void>(ReviewsScreen(store: store, product: product)));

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
    for (final id in [
      'name',
      'phone',
      'whatsapp',
      'address',
      'pincode',
      'landmark',
      'email',
      'message',
    ])
      id: TextEditingController(
        text: switch (id) {
          'name' => str(widget.store.profile?['name']),
          'phone' || 'whatsapp' => str(widget.store.profile?['phone']),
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
                'fullName': _value('name'),
                'phoneNumber': indianMobile(_value('phone')),
                'whatsappNumber': indianMobile(_value('whatsapp')),
                'address': _value('address'),
                'pincode': _value('pincode'),
                'landmark': _value('landmark'),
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
      keyboardType: ['phone', 'whatsapp'].contains(id)
          ? TextInputType.phone
          : id == 'pincode'
          ? TextInputType.number
          : id == 'email'
          ? TextInputType.emailAddress
          : TextInputType.text,
      inputFormatters: id == 'pincode'
          ? [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ]
          : null,
      decoration: InputDecoration(labelText: label),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (['phone', 'whatsapp'].contains(id))
          return validMobile(text)
              ? null
              : 'Enter a valid Indian mobile number.';
        if (id == 'pincode')
          return text.length == 6 ? null : 'Enter a six-digit pincode.';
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
            _field('name', 'Full name'),
            _field('phone', 'Phone number'),
            if (_booking) ...[
              _field('whatsapp', 'WhatsApp number'),
              _field('address', 'Service address', lines: 2),
              _field('pincode', 'Pincode'),
              _field('landmark', 'Landmark (optional)', required: false),
            ] else
              _field('email', 'Email (optional)', required: false),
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
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const ButtonProgress()
                  : Text(_booking ? 'Request booking' : 'Send message'),
            ),
          ],
        ],
      ),
    ),
  );
}

class ReviewsScreen extends StatefulWidget {
  const ReviewsScreen({super.key, required this.store, required this.product});
  final StoreState store;
  final Product product;
  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  Data _data = {};
  List<Data> _rows = [];
  int _page = 1;
  bool _busy = true;
  Object? _error;

  String get _path =>
      '/product-reviews/public/${widget.product.source}/${Uri.encodeComponent(widget.product.id)}';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final next = more ? _page + 1 : 1;
    try {
      final data = mapOf(
        await widget.store.api.request(_path, query: {'page': '$next'}),
      );
      if (mounted)
        setState(() {
          _page = next;
          _data = data;
          _rows = [if (more) ..._rows, ...mapsOf(data['items'])];
        });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Offers & reviews')),
    body: ShopContent(
      children: [
        SectionTitle(
          title: widget.product.name,
          icon: Icons.star_outline_rounded,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            widget.product.price == null
                ? "Price on request"
                : rupees(widget.product.price!),
          ),
          trailing: _data['average'] == null
              ? null
              : Text(
                  '${(amount(_data['average']) ?? 0).toStringAsFixed(1)} / 5',
                ),
        ),
        if (_busy && _rows.isEmpty)
          const Center(child: CircularProgressIndicator()),
        if (_error != null) ...[
          FormNotice(errorText(_error!)),
          OutlinedButton(onPressed: () => _load(), child: const Text('Retry')),
        ] else if (!_busy && _rows.isEmpty)
          const Text('No published reviews yet.'),
        for (final row in _rows)
          Card(
            child: ListTile(
              title: Text(str(row['displayName'])),
              subtitle: Text(str(row['review'])),
              trailing: Text('${row['rating']} / 5'),
            ),
          ),
        if (_data['hasMore'] == true)
          OutlinedButton(
            onPressed: _busy ? null : () => _load(more: true),
            child: const Text('Load more reviews'),
          ),
      ],
    ),
  );
}
