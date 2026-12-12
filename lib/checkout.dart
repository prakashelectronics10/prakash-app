import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'auth.dart';
import 'data.dart';
import 'ui.dart';

const _razorpay = MethodChannel('com.prakashelectronics.shop/payment');

Future<void> openCheckout(
  BuildContext context,
  StoreState store, {
  String orderId = '',
}) => Navigator.of(context)
    .push(nativeRoute<void>(CheckoutScreen(store: store, orderId: orderId)));

Future<void> openOrders(BuildContext context, StoreState store) =>
    Navigator.of(context).push(nativeRoute<void>(OrdersScreen(store: store)));

Future<Data> _ordersAuth(StoreState store) async {
  final token = store.token;
  if (token == null) throw const ApiError('Sign in to view your orders.', 401);
  try {
    return mapOf(
      await store.api.request(
        '/customer-app/order-history',
        method: 'POST',
        token: token,
      ),
    );
  } on ApiError catch (error) {
    if (error.status == 401 && store.token == token) await store.clearSession();
    rethrow;
  }
}

const _fields = <(String, String, IconData)>[
  ('name', 'Full name', Icons.person_outline),
  ('phone', 'Phone number', Icons.phone_outlined),
  ('whatsappNumber', 'WhatsApp number', Icons.chat_bubble_outline),
  ('address', 'Delivery address', Icons.location_on_outlined),
  ('pincode', 'Pincode', Icons.pin_outlined),
  ('landmark', 'Landmark (optional)', Icons.place_outlined),
  ('message', 'Delivery note (optional)', Icons.notes_rounded),
];

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.store, this.orderId = ''});
  final StoreState store;
  final String orderId;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _form = GlobalKey<FormState>();
  final _coupon = TextEditingController();
  late final _fieldsInput = {
    for (final (key, _, _) in _fields)
      key: TextEditingController(
        text: switch (key) {
          'name' => str(widget.store.profile?['name']),
          'phone' || 'whatsappNumber' => str(widget.store.profile?['phone']),
          _ => '',
        },
      ),
  };
  late final List<Data> _items = widget.store.cart
      .map((row) => {...row})
      .toList();
  Data? _quote;
  Data? _session;
  Data? _result;
  String _applied = '';
  String? _error;
  bool _working = false;
  bool _providerPending = false;
  bool _providerClosed = false;
  bool _isPaid = false;

  bool get _retrying => widget.orderId.isNotEmpty;
  bool get _expired {
    final expiry = DateTime.tryParse(str(_session?['checkoutExpiresAt']));
    return expiry != null && !expiry.isAfter(DateTime.now());
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() => _work(() async {
    final saved = await widget.store.readPayment();
    if (!mounted) return;
    if (saved.isNotEmpty) {
      _session = saved;
      await _status();
    } else if (_retrying) {
      final credentials = await _ordersAuth(widget.store);
      final payment = await _post(
        '/orders/history/${Uri.encodeComponent(widget.orderId)}/pay',
        credentials,
      );
      if (str(payment['razorpayOrderId']).isEmpty) {
        await _handleStatus(payment);
        if (_result == null) {
          _providerPending = payment['processing'] == true;
          if (!_providerPending)
            throw const ApiError(
              'This order needs assistance before it can be paid in the app.',
            );
        }
      } else {
        await _remember(payment);
      }
    } else if (_items.isNotEmpty) {
      await _price('');
    }
  });

  Future<Data> _post(String path, Data body) async => mapOf(
    await widget.store.api.request(
      path,
      method: 'POST',
      body: body,
      timeout: const Duration(seconds: 60),
    ),
  );

  Future<void> _work(Future<void> Function() work) async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _price(String code) async {
    _quote = null;
    _quote = await _post('/orders/quote', {
      'items': _items,
      'couponCode': code,
    });
    _applied = code;
  }

  Data get _paymentIds => {
    'orderId': _session?['orderId'],
    'razorpayOrderId': _session?['razorpayOrderId'],
  };

  Future<void> _remember(
    Data session, {
    List<Data> submitted = const [],
  }) async {
    if (str(session['orderId']).isEmpty ||
        str(session['keyId']).isEmpty ||
        !RegExp(r'^order_[a-zA-Z0-9]+$')
            .hasMatch(str(session['razorpayOrderId'])) ||
        (amount(session['amount']) ?? 0) < 100) {
      throw const ApiError('Payment could not start. Please try again.');
    }
    final saved = <String, dynamic>{
      for (final field in [
        'orderId',
        'razorpayOrderId',
        'keyId',
        'amount',
        'currency',
        'checkoutExpiresAt',
      ])
        field: session[field],
      'submitted': submitted,
    };
    await widget.store.savePayment(saved);
    _session = saved;
  }

  Future<void> _status() async {
    if (_session == null) return;
    await _handleStatus(await _post('/orders/payment/status', _paymentIds));
  }

  Future<void> _handleStatus(Data status) async {
    _providerPending = status['processing'] == true;
    final order = mapOf(status['order']);
    if (order.isNotEmpty &&
        ['paid', 'refunded'].contains(str(order['paymentStatus']))) {
      await _finish(order);
      return;
    }
    _providerClosed =
        status['expired'] == true ||
        status['recoveryPending'] == true ||
        _expired;
  }

  Future<void> _finish(Data order) async {
    _isPaid = order['paymentStatus'] == 'paid';
    if (_isPaid)
      await widget.store.removePurchased(mapsOf(_session?['submitted']));
    await widget.store.clearPayment();
    _result = order;
    _session = null;
  }

  Future<void> _pay() async {
    if (_working) return;
    if (_session == null && !_retrying && !_form.currentState!.validate())
      return;
    final hadSession = _session != null;
    await _work(() async {
      if (_session == null) {
        final customer = {
          for (final entry in _fieldsInput.entries)
            entry.key: ['phone', 'whatsappNumber'].contains(entry.key)
                ? indianMobile(entry.value.text)
                : entry.value.text.trim(),
        };
        final payment = await _post('/orders/payment', {
          'items': _items,
          'customer': customer,
          'couponCode': _applied,
        });
        await _remember(payment, submitted: _items);
        if (amount(payment['amount']) !=
            ((amount(_quote?['total']) ?? 0) * 100).round()) {
          _error =
              'The total changed. Review the updated amount before paying.';
          return;
        }
      } else if (hadSession) {
        await _status();
      }
      if (!mounted || _result != null || _providerPending || _providerClosed)
        return;
      final session = _session;
      if (session == null) return;
      final response =
          await _razorpay.invokeMapMethod<String, dynamic>('checkout', {
            ...session,
            'contact': indianMobile(_fieldsInput['phone']!.text),
            'name': _fieldsInput['name']!.text.trim(),
          }) ??
          {};
      if (str(response['paymentId']).isNotEmpty &&
          str(response['signature']).isNotEmpty) {
        try {
          final order = await _post('/orders/payment/verify', {
            ..._paymentIds,
            'razorpayPaymentId': response['paymentId'],
            'razorpaySignature': response['signature'],
          });
          await _finish(order);
        } on ApiError {
          await _status();
          if (_result == null) _providerPending = true;
        }
      } else {
        await _status();
        if (_result == null && !_providerPending)
          _error =
              'Payment was not confirmed. You can check its status or retry.';
      }
    });
  }

  @override
  void dispose() {
    for (final value in _fieldsInput.values) {
      value.dispose();
    }
    _coupon.dispose();
    super.dispose();
  }

  Widget _input(String key, String label, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: _fieldsInput[key],
      enabled: !_working,
      maxLines: key == 'address' ? 2 : 1,
      keyboardType: ['phone', 'whatsappNumber'].contains(key)
          ? TextInputType.phone
          : key == 'pincode'
          ? TextInputType.number
          : TextInputType.text,
      inputFormatters: key == 'pincode'
          ? [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ]
          : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
      ),
      validator: (value) {
        final input = value?.trim() ?? '';
        if (['phone', 'whatsappNumber'].contains(key))
          return validMobile(input)
              ? null
              : 'Enter a valid Indian mobile number.';
        if (key == 'pincode')
          return input.length == 6 ? null : 'Enter a six-digit pincode.';
        if (['name', 'address'].contains(key) && input.isEmpty)
          return 'This field is required.';
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final result = _result;
    final quote = _quote;
    final total = session == null
        ? amount(quote?['total'])
        : (amount(session['amount']) ?? 0) / 100;
    final showForm =
        session == null && result == null && !_retrying && _items.isNotEmpty;
    return PopScope(
      canPop: !_working,
      child: Scaffold(
        appBar: AppBar(
          title: Text(result == null ? 'Secure checkout' : 'Order details'),
        ),
        body: ShopContent(
          children: [
            if (result != null) ...[
              SectionTitle(
                title: _isPaid ? 'Order confirmed' : 'Payment refunded',
                icon: _isPaid ? Icons.check_circle_outline : Icons.replay,
              ),
              OrderSummary(order: result),
            ] else if (session != null) ...[
              SectionTitle(
                title: _providerPending
                    ? 'Checking payment'
                    : 'Payment for ${session['orderId']}',
                icon: Icons.lock_outline,
              ),
              if (_providerPending)
                const Text(
                  'Razorpay is confirming the payment. Check its status before retrying.',
                ),
              if (_providerClosed)
                const Text(
                  'This payment session has ended. If you were charged, check its status before starting a fresh checkout.',
                ),
              OutlinedButton(
                onPressed: _working ? null : () => _work(_status),
                child: const Text('Check payment status'),
              ),
              if (_providerClosed && !_providerPending && !_retrying)
                TextButton(
                  onPressed: _working
                      ? null
                      : () => _work(() async {
                          await _status();
                          if (_result != null || _providerPending) return;
                          await widget.store.clearPayment();
                          _session = null;
                          _providerClosed = false;
                          await _price(_applied);
                        }),
                  child: const Text('Start a fresh checkout'),
                ),
            ] else if (showForm) ...[
              const SectionTitle(
                title: 'Delivery details',
                icon: Icons.local_shipping_outlined,
              ),
              Form(
                key: _form,
                child: Column(
                  children: [
                    for (final (key, label, icon) in _fields)
                      _input(key, label, icon),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const SectionTitle(
                title: 'Order summary',
                icon: Icons.receipt_long_outlined,
              ),
              for (final row in mapsOf(quote?['items']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(str(row['productName'])),
                  subtitle: Text(
                    'Qty ${row['quantity']} ${str(row['variantSummary'])}',
                  ),
                  trailing: Text(
                    rupees(
                      amount(row['discountedLineTotal'] ?? row['lineTotal']) ??
                          0,
                    ),
                  ),
                ),
              for (final charge in mapsOf(quote?['additionalCharges']))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(str(charge['name'])),
                  trailing: Text(rupees(amount(charge['amount']) ?? 0)),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _coupon,
                      enabled: !_working,
                      decoration: const InputDecoration(
                        labelText: 'Coupon code',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _working
                        ? null
                        : () => _work(() => _price(_coupon.text.trim())),
                    child: const Text('Apply'),
                  ),
                ],
              ),
              if (quote == null && !_working)
                TextButton(
                  onPressed: () => _work(() => _price(_applied)),
                  child: const Text('Reload total'),
                ),
            ] else if (!_working && !_retrying)
              const SectionTitle(
                title: 'Your cart is empty',
                icon: Icons.shopping_bag_outlined,
              ),
            if (_error != null) FormNotice(_error!),
            if (_working)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (total != null &&
                !_providerClosed &&
                result == null &&
                !_providerPending) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _working ? null : _pay,
                icon: const Icon(Icons.lock_outline, size: 18),
                label: Text('Pay ${rupees(total)} with Razorpay'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Payment is confirmed after the server verifies it.',
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key, required this.store});
  final StoreState store;
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<Data> _orders = [];
  String _cursor = '';
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final auth = await _ordersAuth(widget.store);
      final page = mapOf(
        await widget.store.api.request(
          '/orders/history',
          method: 'POST',
          body: {...auth, if (more) 'cursor': _cursor},
        ),
      );
      if (mounted)
        setState(() {
          _orders = [if (more) ..._orders, ...mapsOf(page['orders'])];
          _cursor = str(page['nextCursor']);
        });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My orders')),
    body: RefreshIndicator(
      onRefresh: () => _load(),
      child: ShopContent(
        children: [
          if (_loading && _orders.isEmpty)
            const Center(child: CircularProgressIndicator()),
          if (!_loading && _orders.isEmpty && _error == null)
            const SectionTitle(
              title: 'No orders yet',
              icon: Icons.receipt_long_outlined,
            ),
          if (_error != null) FormNotice(errorText(_error!)),
          if (_error != null && !_loading)
            OutlinedButton(
              onPressed: () => _load(),
              child: const Text('Retry'),
            ),
          for (final order in _orders)
            Card(
              child: ListTile(
                title: Text(str(order['orderId'])),
                subtitle: Text(orderLabel(order['orderStatus'])),
                trailing: Text(rupees(amount(order['total']) ?? 0)),
                onTap: () async {
                  await Navigator.of(context).push(
                    nativeRoute<void>(
                      Scaffold(
                        appBar: AppBar(title: Text(str(order['orderId']))),
                        body: ShopContent(
                          children: [
                            OrderSummary(order: order),
                            if (order['canPay'] == true)
                              FilledButton(
                                onPressed: () => openCheckout(
                                  context,
                                  widget.store,
                                  orderId: str(order['orderId']),
                                ),
                                child: const Text('Continue payment'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                  if (mounted) await _load();
                },
              ),
            ),
          if (_cursor.isNotEmpty)
            OutlinedButton(
              onPressed: _loading ? null : () => _load(more: true),
              child: const Text('Load more'),
            ),
        ],
      ),
    ),
  );
}

String orderLabel(dynamic status) {
  final text = str(status).replaceAll('_', ' ');
  return text.isEmpty
      ? 'Order received'
      : '${text[0].toUpperCase()}${text.substring(1)}';
}

class OrderSummary extends StatelessWidget {
  const OrderSummary({super.key, required this.order});
  final Data order;
  @override
  Widget build(BuildContext context) {
    final total = amount(order['total']);
    final invoice = str(order['invoiceDownloadUrl']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.receipt_long_outlined),
          title: Text(str(order['orderId'])),
          subtitle: Text(
            orderLabel(order['orderStatus'] ?? order['paymentStatus']),
          ),
          trailing: total == null ? null : Text(rupees(total)),
        ),
        for (final item in mapsOf(order['items']))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(str(item['productName'])),
            trailing: Text('×${item['quantity']}'),
          ),
        if (str(mapOf(order['customer'])['address']).isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_on_outlined),
            title: const Text('Delivery address'),
            subtitle: Text(str(mapOf(order['customer'])['address'])),
          ),
        if (invoice.isNotEmpty)
          OutlinedButton.icon(
            icon: const Icon(Icons.download_outlined),
            label: const Text('Invoice'),
            onPressed: () async {
              try {
                final data = await downloadInvoice(invoice);
                if (!context.mounted) return;
                await SharePlus.instance.share(
                  ShareParams(
                    files: [XFile.fromData(data, mimeType: 'application/pdf')],
                    fileNameOverrides: ['Invoice-${order['orderId']}.pdf'],
                  ),
                );
              } catch (error) {
                if (context.mounted) notify(context, errorText(error));
              }
            },
          ),
      ],
    );
  }
}

Future<Uint8List> downloadInvoice(String path) async {
  if (!RegExp(r'^/orders/invoices/[A-Z0-9-]+/[0-9]{13}\.[a-f0-9]{64}$')
      .hasMatch(path)) {
    throw const ApiError('Open My orders for a fresh invoice link.');
  }
  return StoreApi().invoice(path);
}
