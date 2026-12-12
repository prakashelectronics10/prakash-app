import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'data.dart';
import 'ui.dart';

const _cartKey = 'prakash:guest-cart:v1';
const _ordersKey = 'prakash.orderHistory';
const _bootstrapPath = '/robots.txt';
const _microphone = MethodChannel('com.prakashelectronics.shop/microphone');

Future<void> _open(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

Future<void> openPulse(
  BuildContext context, {
  String fragment = '',
  required StoreState store,
}) => _open(context, PulseScreen(fragment: fragment, store: store));

Future<void> openCheckout(BuildContext context, StoreState store) =>
    _open(context, CheckoutScreen(store: store));

Future<void> openOrders(BuildContext context, StoreState store) =>
    _open(context, OrdersScreen(store: store));

Future<void> openBooking(BuildContext context, String service) => _open(
  context,
  SitePage(
    title: 'Book a service',
    uri: siteUri
        .resolve('/booking')
        .replace(queryParameters: {'service': service}),
  ),
);

Future<void> openSite(BuildContext context, String title, Uri uri) {
  return _open(context, SitePage(title: title, uri: uri));
}

class PulseScreen extends StatelessWidget {
  const PulseScreen({super.key, required this.fragment, required this.store});
  final String fragment;
  final StoreState store;

  @override
  Widget build(BuildContext context) => SitePage(
    title: 'Pulse AI',
    uri: siteUri.resolve('/pulse-ai').replace(fragment: fragment),
    pulse: true,
    cart: store,
  );
}

class CheckoutScreen extends StatelessWidget {
  const CheckoutScreen({super.key, required this.store});
  final StoreState store;

  @override
  Widget build(BuildContext context) => SitePage(
    title: 'Secure checkout',
    uri: siteUri.resolve('/checkout'),
    payments: true,
    cart: store,
  );
}

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key, required this.store});
  final StoreState store;

  @override
  Widget build(BuildContext context) => SitePage(
    title: 'My orders',
    uri: siteUri.resolve('/orders?view=history'),
    payments: true,
    orderHistory: () async {
      final token = store.token;
      if (token == null)
        throw const ApiError('Sign in to view your orders.', 401);
      try {
        return mapOf(
          await store.api.request(
            '/customer-app/order-history',
            method: 'POST',
            token: token,
          ),
        );
      } on ApiError catch (error) {
        if (error.status == 401 && store.token == token)
          await store.clearSession();
        rethrow;
      }
    },
  );
}

bool isStorefrontUri(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    uri.port == siteUri.port &&
    (uri.host == siteUri.host || uri.host == 'www.${siteUri.host}');

bool _razorpayUri(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    (uri.host == 'razorpay.com' ||
        uri.host.endsWith('.razorpay.com') ||
        uri.host == 'rzp.io');

class SitePage extends StatefulWidget {
  const SitePage({
    super.key,
    required this.title,
    required this.uri,
    this.pulse = false,
    this.payments = false,
    this.cart,
    this.orderHistory,
  });

  final String title;
  final Uri uri;
  final bool pulse;
  final bool payments;
  final StoreState? cart;
  final Future<Data> Function()? orderHistory;

  @override
  State<SitePage> createState() => _SitePageState();
}

class _SitePageState extends State<SitePage> {
  late final WebViewController _controller;
  Data? _orderCredentials;
  bool _bootstrapping = false;
  bool _ready = false;
  bool _closing = false;
  bool _promptingForMic = false;
  bool _downloading = false;
  String _activePath = '';
  bool get _pulseView => widget.pulse && _activePath == '/pulse-ai';
  bool get _paymentsActive =>
      widget.payments ||
      (widget.pulse && ['/checkout', '/orders'].contains(_activePath));
  String? _error;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController(
      onPermissionRequest: widget.pulse ? _requestPermission : null,
    );
    unawaited(_configure());
  }

  Future<void> _configure() async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted && _progress != value)
              setState(() => _progress = value);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true)
              _fail('Could not open this page.');
          },
          onNavigationRequest: _navigate,
          onPageFinished: _pageFinished,
        ),
      );
      if (widget.payments || widget.pulse) {
        await _controller.addJavaScriptChannel(
          'PrakashInvoice',
          onMessageReceived: (message) =>
              unawaited(_downloadInvoice(message.message)),
        );
      }
      final platform = _controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setOnShowFileSelector(_selectImages);
        if ((widget.payments || widget.pulse) &&
            await platform.isWebViewFeatureSupported(
              WebViewFeatureType.paymentRequest,
            )) {
          await platform.setPaymentRequestEnabled(true);
        }
      }
      await _load();
    } catch (_) {
      _fail('Could not open this page.');
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _error = null;
      _ready = false;
      _progress = 0;
    });
    try {
      _orderCredentials = await widget.orderHistory?.call();
      if (!mounted) return;
      if (widget.orderHistory != null &&
          str(_orderCredentials?['appHistoryToken']).isEmpty) {
        throw const ApiError('Could not start a verified order session.');
      }
      _bootstrapping = widget.cart != null || _orderCredentials != null;
      await _controller.loadRequest(
        _bootstrapping ? siteUri.resolve(_bootstrapPath) : widget.uri,
      );
    } on ApiError catch (error) {
      _fail(error.message);
    } catch (_) {
      _fail('Could not open this page.');
    }
  }

  void _fail(String message) {
    if (mounted && !_closing) setState(() => _error = message);
  }

  Future<NavigationDecision> _navigate(NavigationRequest request) async {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (!request.isMainFrame &&
        ['https', 'about', 'blob', 'data'].contains(uri.scheme)) {
      return NavigationDecision.navigate;
    }
    if (request.isMainFrame &&
        widget.pulse &&
        isStorefrontUri(uri) &&
        uri.path == '/') {
      unawaited(_back(close: true));
      return NavigationDecision.prevent;
    }
    if (isStorefrontUri(uri) || (_paymentsActive && _razorpayUri(uri))) {
      return NavigationDecision.navigate;
    }
    var handoff = uri;
    if (_paymentsActive &&
        uri.scheme == 'intent' &&
        uri.fragment.split(';').contains('scheme=upi')) {
      handoff = uri.replace(scheme: 'upi', fragment: '');
    }
    final source = Uri.tryParse(await _controller.currentUrl() ?? '');
    if (!mounted) return NavigationDecision.prevent;
    final trustedSource =
        source != null &&
        (isStorefrontUri(source) || (_paymentsActive && _razorpayUri(source)));
    if (trustedSource &&
        (['tel', 'mailto', 'whatsapp'].contains(handoff.scheme) ||
            (_paymentsActive && handoff.scheme == 'upi') ||
            (handoff.scheme == 'https' &&
                ['wa.me', 'api.whatsapp.com'].contains(handoff.host)))) {
      try {
        if (!await launchUrl(handoff, mode: LaunchMode.externalApplication) &&
            mounted) {
          notify(context, 'No app is available to open this link.');
        }
      } catch (_) {
        if (mounted) notify(context, 'Could not open this link.');
      }
    } else if (request.isMainFrame && uri.scheme == 'https') {
      notify(context, 'This link is outside the Prakash Electronics app.');
    }
    return NavigationDecision.prevent;
  }

  Future<void> _pageFinished(String value) async {
    if (!mounted || _closing || _error != null) return;
    final uri = Uri.tryParse(value);
    if (uri == null) return;
    try {
      if (_bootstrapping) {
        if (!isStorefrontUri(uri) || uri.path != _bootstrapPath) return;
        _bootstrapping = false;
        final cart = widget.cart?.cart;
        final credentials = _orderCredentials;
        await _controller.runJavaScript('''
          ${cart == null ? '' : _storageWrite(_cartKey, cart)}
          ${credentials == null ? '' : _storageWrite(_ordersKey, credentials)}
          window.location.replace(${jsonEncode(widget.uri.toString())});
        ''');
        return;
      }
      if (isStorefrontUri(uri) && uri.path != _bootstrapPath) {
        await _controller.runJavaScript('''
          if (!document.getElementById('prakash-native-shell')) {
            const style = document.createElement('style');
            style.id = 'prakash-native-shell';
            style.textContent = `
              .site-navbar-header, .home-floating-actions, .floating-cart-link, .back-to-top { display: none !important; }
              .checkout-page-shell, .order-success-page, .order-tracking-page { padding-top: 16px !important; }
              ${widget.payments ? 'footer { display: none !important; }' : ''}
            `;
            document.head.appendChild(style);
          }
        ''');
      }
      if ((widget.payments || widget.pulse) && isStorefrontUri(uri)) {
        await _controller.runJavaScript(r'''
          if (!window.prakashDownloadHandler) {
            window.prakashDownloadHandler = true;
            document.addEventListener('click', (event) => {
              const link = event.target.closest?.('a[download]');
              if (!link || link.origin !== location.origin || !link.pathname.startsWith('/api/orders/invoices/')) return;
              event.preventDefault();
              window.PrakashInvoice?.postMessage(link.href);
            }, true);
          }
        ''');
      }
      if (mounted && uri.path != _bootstrapPath)
        setState(() {
          _activePath = uri.path;
          _ready = true;
        });
    } catch (_) {
      _fail('Could not prepare this page. Please try again.');
    }
  }

  String _storageWrite(String key, Object value) =>
      'sessionStorage.setItem(${jsonEncode(key)}, ${jsonEncode(jsonEncode(value))});';

  Future<void> _downloadInvoice(String value) async {
    final url = Uri.tryParse(value);
    if (_downloading ||
        url == null ||
        !isStorefrontUri(url) ||
        !RegExp(r'^/api/orders/invoices/[A-Z0-9-]+/[0-9]{13}\.[0-9a-f]{64}$')
            .hasMatch(url.path))
      return;
    final source = Uri.tryParse(await _controller.currentUrl() ?? '');
    if (!mounted ||
        _downloading ||
        source == null ||
        !isStorefrontUri(source) ||
        !['/orders', '/checkout'].contains(source.path))
      return;
    _downloading = true;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(url);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200 ||
          response.headers.contentType?.mimeType != 'application/pdf') {
        throw const ApiError(
          'Invoice link expired. Open My orders for a fresh link.',
        );
      }
      final bytes = BytesBuilder();
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > 15 * 1024 * 1024) {
          throw const ApiError('This invoice is too large to open.');
        }
        bytes.add(chunk);
      }
      if (!mounted) return;
      final filename = 'Invoice-${url.pathSegments[3]}.pdf';
      await SharePlus.instance.share(
        ShareParams(
          title: 'Invoice',
          files: [
            XFile.fromData(bytes.takeBytes(), mimeType: 'application/pdf'),
          ],
          fileNameOverrides: [filename],
        ),
      );
    } catch (error) {
      if (mounted)
        notify(
          context,
          error is ApiError ? error.message : 'Could not open the invoice.',
        );
    } finally {
      client.close(force: true);
      _downloading = false;
    }
  }

  Future<void> _requestPermission(WebViewPermissionRequest request) async {
    if (_promptingForMic ||
        request.types.length != 1 ||
        !request.types.contains(WebViewPermissionResourceType.microphone)) {
      await request.deny();
      return;
    }
    _promptingForMic = true;
    try {
      final uri = Uri.tryParse(await _controller.currentUrl() ?? '');
      if (mounted &&
          uri != null &&
          isStorefrontUri(uri) &&
          uri.path == '/pulse-ai' &&
          await _microphone.invokeMethod<bool>('request') == true &&
          mounted) {
        await request.grant();
        return;
      }
    } catch (_) {
      // The web composer can still accept text and attachments.
    } finally {
      _promptingForMic = false;
    }
    await request.deny();
  }

  Future<List<String>> _selectImages(FileSelectorParams params) async {
    final url = Uri.tryParse(await _controller.currentUrl() ?? '');
    if (url == null || !isStorefrontUri(url)) return [];
    final picker = ImagePicker();
    try {
      final files = params.mode == FileSelectorMode.openMultiple
          ? await picker.pickMultiImage(
              limit: 8,
              imageQuality: 90,
              maxWidth: 1800,
            )
          : [
              await picker.pickImage(
                source: ImageSource.gallery,
                imageQuality: 90,
                maxWidth: 1800,
              ),
            ];
      return files
          .whereType<XFile>()
          .map((file) => Uri.file(file.path).toString())
          .toList();
    } catch (_) {
      if (mounted) notify(context, 'Could not open the image picker.');
      return [];
    }
  }

  Future<void> _back({bool close = false}) async {
    if (_closing) return;
    _closing = true;
    try {
      if (!close && _ready && await _controller.canGoBack()) {
        await _controller.goBack();
        return;
      }
      final current = Uri.tryParse(await _controller.currentUrl() ?? '');
      if (_ready && current != null && isStorefrontUri(current)) {
        final cart = widget.cart;
        if (cart != null) {
          final result = await _controller.runJavaScriptReturningResult(
            'sessionStorage.getItem(${jsonEncode(_cartKey)})',
          );
          if (result is String && result != 'null') {
            dynamic decoded = jsonDecode(result);
            if (decoded is String) decoded = jsonDecode(decoded);
            if (decoded is List) await cart.syncCheckoutCart(mapsOf(decoded));
          }
        }
        if (_orderCredentials != null) {
          await _controller.runJavaScript(
            'sessionStorage.removeItem(${jsonEncode(_ordersKey)})',
          );
        }
      }
    } catch (_) {
      // Back still works if the page or its storage is unavailable.
    } finally {
      _closing = false;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_back());
    },
    child: Scaffold(
      appBar: _pulseView && _ready && _error == null
          ? null
          : AppBar(
              leading: BackButton(onPressed: () => _back(close: true)),
              title: Text(switch (_activePath) {
                '/cart' => 'Shopping cart',
                '/checkout' => 'Secure checkout',
                '/orders' when widget.orderHistory == null => 'Track order',
                _ => widget.title,
              }),
              bottom: _ready && _progress < 100 && _error == null
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(2),
                      child: LinearProgressIndicator(
                        value: _progress / 100,
                        minHeight: 2,
                      ),
                    )
                  : null,
            ),
      body: SafeArea(
        top: _pulseView && _ready && _error == null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            WebViewWidget(controller: _controller),
            if (!_ready || _error != null)
              ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: _error == null
                    ? const Center(child: CircularProgressIndicator())
                    : ErrorPanel(ApiError(_error!), onRetry: _load),
              ),
          ],
        ),
      ),
    ),
  );
}
