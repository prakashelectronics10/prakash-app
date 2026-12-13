import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'address.dart';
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

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.store, this.orderId = ''});
  final StoreState store;
  final String orderId;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _coupon = TextEditingController();
  final _note = TextEditingController();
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
    if (_session == null && !_retrying && widget.store.address.isEmpty) {
      if (!widget.store.restoring) await editAddress(context, widget.store);
      return;
    }
    final hadSession = _session != null;
    await _work(() async {
      if (_session == null) {
        final customer = {
          ...widget.store.address,
          'message': _note.text.trim(),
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
            'contact': str(
              widget.store.address['phone'] ?? widget.store.profile?['phone'],
            ),
            'name': str(
              widget.store.address['name'] ?? widget.store.profile?['name'],
            ),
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
    _note.dispose();
    _coupon.dispose();
    super.dispose();
  }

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
              AddressCard(store: widget.store, enabled: !_working),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                enabled: !_working,
                inputFormatters: [LengthLimitingTextInputFormatter(1000)],
                decoration: const InputDecoration(
                  labelText: 'Delivery note (optional)',
                  prefixIcon: Icon(Icons.notes_rounded, size: 20),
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
                  leading: _OrderPhoto(row),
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
            if (_working) const ContentSkeleton(rows: 3),
            if (total != null &&
                !_providerClosed &&
                result == null &&
                !_providerPending) ...[
              const SizedBox(height: 20),
              ListenableBuilder(
                listenable: widget.store,
                builder: (_, _) {
                  final missing = showForm && widget.store.address.isEmpty;
                  return FilledButton.icon(
                    onPressed: _working || widget.store.restoring ? null : _pay,
                    icon: Icon(
                      missing ? Icons.location_on_outlined : Icons.lock_outline,
                      size: 18,
                    ),
                    label: Text(
                      missing
                          ? 'Add delivery address'
                          : 'Pay ${rupees(total)} with Razorpay',
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'Review your address and items before paying. Paid orders are final.',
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
          if (_loading && _orders.isEmpty) const ContentSkeleton(rows: 5),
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
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _OrderCard(
                order: order,
                onTap: () async {
                  await Navigator.of(context).push(
                    nativeRoute<void>(
                      Scaffold(
                        appBar: AppBar(title: Text(str(order['orderId']))),
                        body: ShopContent(
                          children: [
                            OrderSummary(order: order),
                            if (order['canPay'] == true)
                              Builder(
                                builder: (detailsContext) => FilledButton(
                                  onPressed: () async {
                                    await openCheckout(
                                      detailsContext,
                                      widget.store,
                                      orderId: str(order['orderId']),
                                    );
                                    if (detailsContext.mounted)
                                      Navigator.pop(detailsContext);
                                  },
                                  child: const Text('Continue payment'),
                                ),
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
    final invoice = str(order['invoiceDownloadUrl']);
    final customer = mapOf(order['customer']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OrderCard(order: order),
        const SizedBox(height: 14),
        if (str(customer['address']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Glass(
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                leading: const IconTile(Icons.location_on_outlined),
                title: const Text('Delivery address'),
                subtitle: Text(
                  [
                    str(customer['name']),
                    addressLine(customer),
                  ].where((v) => v.isNotEmpty).join('\n'),
                ),
              ),
            ),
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

class _OrderPhoto extends StatelessWidget {
  const _OrderPhoto(this.item);
  final Data item;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox.square(
      dimension: 54,
      child: ColoredBox(
        color: Colors.white,
        child: NetworkPicture(
          str(item['productImageUrl'] ?? item['imageUrl']),
          small: true,
          fit: BoxFit.contain,
        ),
      ),
    ),
  );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, this.onTap});
  final Data order;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = mapsOf(order['items']);
    final visible = onTap == null ? items : items.take(2);
    final total = amount(order['total']);
    final date = DateTime.tryParse(str(order['placedAt']));
    final status = str(order['orderStatus'] ?? order['paymentStatus']);
    final color = switch (status) {
      'delivered' || 'paid' =>
        theme.brightness == Brightness.dark
            ? const Color(0xff77e6be)
            : const Color(0xff087853),
      'awaiting_payment' || 'failed' =>
        theme.brightness == Brightness.dark
            ? const Color(0xffffd895)
            : const Color(0xff9e5707),
      _ => scheme.primary,
    };
    return Glass(
      blur: onTap == null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      str(order['orderId']),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          orderLabel(status),
                          style: TextStyle(
                            fontSize: 12,
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (date != null)
                Text(
                  MaterialLocalizations.of(context)
                      .formatShortDate(date.toLocal()),
                  style: theme.textTheme.bodySmall,
                ),
              if (items.isNotEmpty) const Divider(height: 24),
              for (final item in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      _OrderPhoto(item),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              str(item['productName']),
                              maxLines: onTap == null ? null : 2,
                              overflow: onTap == null
                                  ? null
                                  : TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              [
                                'Qty ${item['quantity'] ?? 1}',
                                if (str(item['variantSummary']).isNotEmpty)
                                  str(item['variantSummary']),
                              ].join(' · '),
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (onTap == null)
                        if (amount(
                              item['discountedLineTotal'] ?? item['lineTotal'],
                            )
                            case final price?)
                          Flexible(
                            child: Text(
                              rupees(price),
                              textAlign: TextAlign.end,
                            ),
                          ),
                    ],
                  ),
                ),
              if (items.length > visible.length)
                Text(
                  '+ ${items.length - visible.length} more',
                  style: TextStyle(color: scheme.primary),
                ),
              if (onTap == null) ...[
                for (final charge in mapsOf(order['additionalCharges']))
                  _cost(str(charge['name']), amount(charge['amount']) ?? 0),
                if ((amount(order['discountTotal']) ?? 0) > 0)
                  Text(
                    'You saved ${rupees(amount(order['discountTotal'])!)}',
                    style: TextStyle(color: scheme.primary),
                  ),
              ],
              const Divider(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      orderLabel(order['paymentStatus']),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (total != null)
                    Expanded(
                      child: Text(
                        rupees(total),
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  if (onTap != null)
                    Icon(Icons.chevron_right_rounded, color: scheme.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cost(String label, double value) => Row(
    children: [
      Expanded(child: Text(label)),
      Text(rupees(value)),
    ],
  );
}
