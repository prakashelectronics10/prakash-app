import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:prakash_app/data.dart';
import 'package:prakash_app/pulse.dart';
import 'package:prakash_app/pulse_widgets.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const output = String.fromEnvironment('PULSE_PREVIEW_DIR');
const fixtureRoot = String.fromEnvironment('PULSE_PREVIEW_FIXTURES');
const fontRoot = String.fromEnvironment('PULSE_PREVIEW_FONTS');

class _Api extends http.BaseClient {
  final output = StreamController<List<int>>();
  final requests = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url);
    if (request.url.path == '/api/science-ai/chat') {
      return http.StreamedResponse(
        output.stream,
        200,
        headers: {'content-type': 'application/x-ndjson'},
      );
    }
    if (request.url.path.contains('/shop-products/public/products/')) {
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode({
              'success': true,
              'data': {
                '_id': 'polar-fan',
                'slug': 'polar-fan',
                'name': 'Polar Megamite Ceiling Fan',
                'price': 1499,
                'stockQuantity': 5,
              },
            }),
          ),
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path.endsWith('/transcribe')) {
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            '{"success":true,"data":{"transcript":"Ceiling fan under 1500 rupees"}}',
          ),
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode('{"success":true,"data":{}}')),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  void emit(Data event) => output.add(utf8.encode('${jsonEncode(event)}\n'));
}

class _PhotoPicker extends ImagePickerPlatform {
  final Uint8List bytes;
  _PhotoPicker(this.bytes);

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async => [
    XFile.fromData(bytes, name: 'fan-reference.jpg', mimeType: 'image/jpeg'),
    XFile.fromData(bytes, name: 'fan-alt.jpg', mimeType: 'image/jpeg'),
  ];
}

class _TestLauncher extends UrlLauncherPlatform {
  final launches = <(String, PreferredLaunchMode)>[];

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launches.add((url, options.mode));
    return true;
  }
}

class _PreviewHttp implements HttpClient {
  final Uint8List bytes;
  _PreviewHttp(this.bytes);
  @override
  set autoUncompress(bool _) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _PreviewRequest(bytes);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PreviewRequest implements HttpClientRequest {
  final Uint8List bytes;
  _PreviewRequest(this.bytes);
  @override
  Future<HttpClientResponse> close() async => _PreviewResponse(bytes);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PreviewResponse extends Stream<List<int>> implements HttpClientResponse {
  final Uint8List bytes;
  _PreviewResponse(this.bytes);
  @override
  int get statusCode => 200;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Pulse shows real progress, attachments, formatted replies and saved chats',
    (tester) async {
      final fixtures = fixtureRoot.isEmpty ? null : Directory(fixtureRoot);
      final file = fixtures == null
          ? null
          : File('${fixtures.path}/photo-ceiling-0.jpg');
      final image = file?.existsSync() == true
          ? file!.readAsBytesSync()
          : Uint8List.fromList([
              0xff,
              0xd8,
              0xff,
              0xe0,
              0,
              0,
              0,
              0,
              0,
              0,
              0,
              0,
            ]);
      final hasPhotos = file?.existsSync() == true;
      final priorPicker = ImagePickerPlatform.instance;
      final priorLauncher = UrlLauncherPlatform.instance;
      final launcher = _TestLauncher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() {
        ImagePickerPlatform.instance = priorPicker;
        UrlLauncherPlatform.instance = priorLauncher;
        debugNetworkImageHttpClientProvider = null;
      });
      if (hasPhotos) {
        debugNetworkImageHttpClientProvider = () => _PreviewHttp(image);
        ImagePickerPlatform.instance = _PhotoPicker(image);
      }
      if (fontRoot.isNotEmpty) {
        await tester.runAsync(() async {
          final loader = FontLoader('PulsePreview');
          for (final font in [
            'Roboto-Regular.ttf',
            'Roboto-Bold.ttf',
            'Roboto-Italic.ttf',
          ]) {
            loader.addFont(
              Future.value(
                ByteData.sublistView(File('$fontRoot/$font').readAsBytesSync()),
              ),
            );
          }
          await loader.load();
          final icons = FontLoader('MaterialIcons');
          icons.addFont(
            Future.value(
              ByteData.sublistView(
                File(
                  '${Platform.environment['UNIT_TEST_ASSETS']}/fonts/MaterialIcons-Regular.otf',
                ).readAsBytesSync(),
              ),
            ),
          );
          await icons.load();
        });
      }
      tester.view.physicalSize = const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      FlutterSecureStorage.setMockInitialValues({});
      final api = _Api();
      final boundary = GlobalKey();
      final store = StoreState(StoreApi(client: api));

      Future<void> waitFrame([int ms = 400]) async {
        await tester.pump();
        await tester.pump(Duration(milliseconds: ms));
        await tester.runAsync(
          () => Future<void>.delayed(
            Duration(milliseconds: output.isEmpty ? 30 : 90),
          ),
        );
        await tester.pump();
      }

      Future<void> shot(String name) async {
        if (output.isEmpty) return;
        await waitFrame(80);
        await tester.runAsync(() async {
          final capture =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final rendered = await capture.toImage(pixelRatio: 2);
          try {
            final data = await rendered.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final directory = Directory(output)..createSync(recursive: true);
            File('${directory.path}/$name.png')
                .writeAsBytesSync(data!.buffer.asUint8List());
          } finally {
            rendered.dispose();
          }
        });
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            fontFamily: fontRoot.isEmpty ? null : 'PulsePreview',
          ),
          builder: (_, child) => RepaintBoundary(key: boundary, child: child),
          home: PulseScreen(store: store),
        ),
      );
      await waitFrame();
      expect(find.text('PRAKASH ELECTRONICS ASSISTANT'), findsOneWidget);
      await shot('Pulse-AI-Welcome');

      int sample = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.prakashelectronics.shop/microphone'),
        (call) async => switch (call.method) {
          'request' => true,
          'amplitude' => [
            300,
            3500,
            4200,
            800,
            5800,
            14000,
            3000,
            900,
          ][sample++ % 8],
          'stop' => Uint8List.fromList([1, 2, 3, 4]),
          _ => null,
        },
      );
      await tester.tap(find.byTooltip('Dictate message'));
      for (var i = 0; i < 27; i++) {
        await tester.pump(const Duration(milliseconds: 88));
      }
      expect(find.byType(PulseWave), findsOneWidget);
      await shot('Pulse-AI-Voice');
      await tester.tap(find.byTooltip('Stop and transcribe'));
      await waitFrame();
      expect(find.text('Ceiling fan under 1500 rupees'), findsOneWidget);

      if (hasPhotos) {
        await tester.tap(find.byTooltip('Add images'));
        await waitFrame();
        await tester.tap(find.text('Photo library'));
        await waitFrame();
        expect(find.byTooltip('Remove attachment'), findsNWidgets(2));
        await shot('Pulse-AI-Composer');
        await tester.tap(find.byTooltip('Remove attachment').last);
        await waitFrame();
        expect(find.byTooltip('Remove attachment'), findsOneWidget);
        await tester.tap(find.byTooltip('Remove attachment'));
        await waitFrame();
      }
      await tester.enterText(
        find.byType(TextField),
        'Show me ceiling fans under ₹1,500',
      );
      await tester.tap(find.byTooltip('Send message'));
      await waitFrame();
      api.emit({'type': 'progress', 'stage': 'products'});
      await waitFrame();
      expect(find.text('Finding products…'), findsOneWidget);
      await shot('Pulse-AI-Loading');

      const product = {
        'name': 'Polar Megamite Ceiling Fan',
        'slug': 'polar-fan',
        'productId': 'polar-fan',
        'price': 1499,
        'available': true,
        'status': 'Available Now',
        'component': 'High-speed ceiling fan',
        'category': 'Fans',
        'imageUrl': 'https://prakashelectronics.in/fixture-fan.jpg',
        'ratingSummary': {'average': 4.8},
      };
      api.emit({
        'type': 'result',
        'payload': {
          'success': true,
          'data': {
            'chatTitle': 'Ceiling Fan Inquiry',
            'response': '## Ceiling fans under ₹1,500\n\n1. **Polar Megamite Ceiling Fan** — High-speed motor, suitable for everyday use.\n• **Price:** ₹1,499  ·  20% OFF\n\nSwipe below to compare available products.',
            'suggestions': [
              product,
              {
                ...product,
                'name': 'Polar Breeze Ceiling Fan',
                'slug': 'breeze-fan',
              },
            ],
            'inlineProducts': [product],
            'linkCards': [
              {
                'kind': 'product',
                'title': 'Polar Megamite Ceiling Fan',
                'url': '/product/polar-fan',
                'imageUrl': product['imageUrl'],
              },
              {'kind': 'service', 'title': 'Book Repair', 'url': '/booking'},
              {
                'kind': 'external',
                'title': 'Fan guide',
                'url': 'https://example.org/fan-guide',
              },
            ],
          },
        },
      });
      unawaited(api.output.close());
      await waitFrame();
      await waitFrame();
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await waitFrame();
      await shot('Pulse-AI-Chat');
      expect(find.text('Suggested for you'), findsOneWidget);
      expect(find.text('2 available'), findsOneWidget);
      expect(find.text('Book Repair'), findsOneWidget);
      final fanGuide = find.text('Fan guide');
      await tester.ensureVisible(fanGuide);
      await tester.tap(fanGuide);
      await waitFrame();
      expect(launcher.launches, [
        (
          'https://example.org/fan-guide',
          PreferredLaunchMode.externalApplication,
        ),
      ]);
      await tester.ensureVisible(find.byTooltip('Next suggestion'));
      await tester.drag(find.byType(PageView), const Offset(-265, 0));
      await waitFrame();
      await waitFrame();
      expect(find.byTooltip('Previous suggestion'), findsOneWidget);
      final productChip = find
          .widgetWithText(InkWell, 'Polar Megamite Ceiling Fan')
          .last;
      await tester.ensureVisible(productChip);
      await tester.tap(productChip);
      await waitFrame();
      expect(find.text('Product details'), findsOneWidget);
      expect(
        api.requests.any(
          (uri) => uri.path.endsWith('/public/products/polar-fan'),
        ),
        isTrue,
      );
      await tester.pageBack();
      await waitFrame();
      await waitFrame();
      await tester.tap(find.byTooltip('Show chats'));
      await waitFrame();
      await waitFrame();
      expect(find.text('Current chat'), findsOneWidget);
      await shot('Pulse-AI-Chats');
      await tester.tap(find.text('New Chat').first);
      await waitFrame();
      expect(find.text('PRAKASH ELECTRONICS ASSISTANT'), findsOneWidget);
      await tester.tap(find.byTooltip('Dark theme'));
      await waitFrame();
      await shot('Pulse-AI-Dark');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await waitFrame();
      await tester.pumpWidget(MaterialApp(home: PulseScreen(store: store)));
      await waitFrame();
      await tester.tap(find.byTooltip('Show chats'));
      await waitFrame();
      await waitFrame();
      await tester.tap(find.text('Ceiling Fan Inquiry'));
      await waitFrame();
      await waitFrame();
      expect(find.byType(PulseProductShelf), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
