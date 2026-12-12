import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'data.dart';
import 'ui.dart';

Future<void> openSite(
  BuildContext context,
  String title,
  Uri uri, {
  List<Data>? cart,
  Future<void> Function(List<Data>)? onCartChanged,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SitePage(
        title: title,
        uri: uri,
        cart: cart,
        onCartChanged: onCartChanged,
      ),
    ),
  );
}

class SitePage extends StatefulWidget {
  const SitePage({
    super.key,
    required this.title,
    required this.uri,
    this.cart,
    this.onCartChanged,
  });
  final String title;
  final Uri uri;
  final List<Data>? cart;
  final Future<void> Function(List<Data>)? onCartChanged;

  @override
  State<SitePage> createState() => _SitePageState();
}

class _SitePageState extends State<SitePage> {
  late final WebViewController _controller;
  bool _seeding = false;
  bool _closing = false;
  bool _error = false;
  int _progress = 0;

  bool _isShop(Uri uri) =>
      uri.scheme == 'https' &&
      (uri.host == siteUri.host || uri.host == 'www.${siteUri.host}');

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true)
              setState(() => _error = true);
          },
          onNavigationRequest: (request) async {
            if (!request.isMainFrame) return NavigationDecision.navigate;
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (_isShop(uri) ||
                (uri.scheme == 'https' &&
                    (uri.host == 'razorpay.com' ||
                        uri.host.endsWith('.razorpay.com')))) {
              return NavigationDecision.navigate;
            }
            if ([
              'https',
              'tel',
              'mailto',
              'upi',
              'whatsapp',
            ].contains(uri.scheme)) {
              try {
                if (!await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    ) &&
                    mounted) {
                  notify(context, 'No app is available to open this link.');
                }
              } catch (_) {
                if (mounted) notify(context, 'Could not open this link.');
              }
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (value) async {
            final uri = Uri.tryParse(value);
            if (uri == null || !_isShop(uri)) {
              return;
            }
            try {
              await _controller.runJavaScript("""
                if (!document.getElementById('native-storefront-chrome')) {
                  const style = document.createElement('style');
                  style.id = 'native-storefront-chrome';
                  style.textContent = '.site-navbar-header { display: none !important; }';
                  document.head.appendChild(style);
                }
              """);
              if (!_seeding || widget.cart == null) {
                return;
              }
              _seeding = false;
              final payload = jsonEncode(jsonEncode(widget.cart));
              final dest = jsonEncode(widget.uri.toString());
              await _controller.runJavaScript(
                "sessionStorage.setItem('prakash:guest-cart:v1', $payload); window.location.replace($dest);",
              );
            } catch (_) {
              if (mounted) setState(() => _error = true);
            }
          },
        ),
      );
    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector(_selectImages);
    }
    _load();
  }

  void _load() {
    _seeding = widget.cart != null;
    _controller.loadRequest(_seeding ? siteUri.resolve('/cart') : widget.uri);
  }

  Future<List<String>> _selectImages(FileSelectorParams params) async {
    final url = Uri.tryParse(await _controller.currentUrl() ?? '');
    if (url == null || !_isShop(url)) {
      return [];
    }
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (params.mode == FileSelectorMode.openMultiple) {
        files = await picker.pickMultiImage(
          limit: 8,
          imageQuality: 90,
          maxWidth: 1800,
        );
      } else {
        final photo = await picker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 90,
          maxWidth: 1800,
        );
        files = photo == null ? [] : [photo];
      }
      return files.map((file) => Uri.file(file.path).toString()).toList();
    } catch (_) {
      if (mounted) notify(context, 'Could not open the image picker.');
      return [];
    }
  }

  Future<void> _back() async {
    if (_closing) return;
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return;
    }
    _closing = true;
    final update = widget.onCartChanged;
    try {
      final current = Uri.tryParse(await _controller.currentUrl() ?? '');
      if (!_seeding && update != null && current != null && _isShop(current)) {
        final raw = await _controller.runJavaScriptReturningResult(
          "sessionStorage.getItem('prakash:guest-cart:v1')",
        );
        if (raw is String && raw != 'null') {
          dynamic decoded = jsonDecode(raw);
          if (decoded is String) decoded = jsonDecode(decoded);
          if (decoded is List) await update(mapsOf(decoded));
        }
      }
    } catch (_) {
      // The native cart remains available if WebView storage is unavailable.
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: _back),
        title: Text(widget.title),
        bottom: _progress < 100 && !_error
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(
                  value: _progress == 0 ? null : _progress / 100,
                  minHeight: 2,
                ),
              )
            : null,
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_error)
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: ErrorPanel(
                  const ApiError('Could not open this page.'),
                  onRetry: () {
                    setState(() {
                      _error = false;
                      _progress = 0;
                    });
                    _load();
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
