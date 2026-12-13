import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prakash_app/ratings.dart';
import 'package:prakash_app/data.dart';
import 'package:prakash_app/main.dart';

const product = {
  '_id': 'test-product',
  'slug': 'test-product',
  'name': 'LED Work Light',
  'sourceType': 'shop-product',
  'category': 'Lighting',
  'price': 399,
  'stockQuantity': 4,
};

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});
  });
  test('Indian WhatsApp numbers are normalized before sending an OTP', () {
    expect(indianMobile('+91 90000 00001'), '9000000001');
    expect(indianMobile('09000000001'), '9000000001');
    expect(validMobile('1234567890'), isFalse);
  });

  testWidgets('My orders sends a guest to the WhatsApp account screen', (
    tester,
  ) async {
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'success': true,
          'data': {'products': [], 'items': []},
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    await tester.pumpWidget(
      PrakashApp(store: StoreState(StoreApi(client: client))),
    );
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Account'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.ensureVisible(find.text('My orders'));
    await tester.tap(find.text('My orders'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('WhatsApp number'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.ensureVisible(find.text('New here? Create an account'));
    await tester.tap(find.text('New here? Create an account'));
    await tester.pump();
    expect(find.text('Full name'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('My orders'), findsOneWidget);
    expect(find.text('WhatsApp number'), findsNothing);
  });

  testWidgets('native catalog opens details and returns to the original tab', (
    tester,
  ) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      final dynamic data = switch (path) {
        '/api/public/site' => {'products': []},
        '/api/shop-products/public/categories' => ['Lighting'],
        '/api/shop-products/public/products' => {
          'items': [product],
          'pages': 1,
        },
        '/api/shop-products/public/products/test-product' => product,
        _ => {'items': []},
      };
      return http.Response(
        jsonEncode({'success': true, 'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    await tester.pumpWidget(
      PrakashApp(store: StoreState(StoreApi(client: client))),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('All products'), findsOneWidget);
    await tester.tap(find.text('Products'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Search products'), findsOneWidget);
    for (
      var attempt = 0;
      attempt < 12 && find.text('LED Work Light').evaluate().isEmpty;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.ensureVisible(find.text('LED Work Light'));
    await tester.tap(find.text('LED Work Light'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Product details'), findsOneWidget);
    expect(find.text('Buy now'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Search products'), findsOneWidget);
  });

  testWidgets('home search opens filters and applies category and price', (
    tester,
  ) async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      final dynamic data = switch (request.url.path) {
        '/api/shop-products/public/categories' => ['Lighting', 'Fans'],
        '/api/shop-products/public/products' => {
          'items': [product],
          'pages': 1,
          'maxPrice': 1000,
        },
        _ => {'items': [], 'products': []},
      };
      return http.Response(jsonEncode({'success': true, 'data': data}), 200);
    });
    await tester.pumpWidget(
      PrakashApp(store: StoreState(StoreApi(client: client))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
    await tester.tap(find.byTooltip('Open filters'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Filters'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lighting'));
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.tap(find.text('Show products'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      requests.any(
        (uri) =>
            uri.queryParameters['category'] == 'Lighting' &&
            int.tryParse(uri.queryParameters['maxPrice'] ?? '') != null,
      ),
      isTrue,
    );
    expect(find.byType(InputChip), findsNWidgets(2));

    await tester.tap(find.byTooltip('Open filters'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Reset'));
    await tester.tap(find.text('Show products'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(InputChip), findsNothing);
  });

  testWidgets(
    'product details show expandable information, reviews and related items',
    (tester) async {
      final detail = {
        ...product,
        'description': List.filled(
          22,
          'Useful for working around your home.',
        ).join(' '),
      };
      final client = MockClient((request) async {
        final dynamic data = switch (request.url.path) {
          '/api/shop-products/public/products' => {
            'items': request.url.queryParameters['limit'] == '120'
                ? [
                    product,
                    {
                      ...product,
                      '_id': 'related',
                      'slug': 'related',
                      'name': 'Related LED lamp',
                    },
                    for (var index = 2; index <= 4; index++)
                      {
                        ...product,
                        '_id': 'next-$index',
                        'slug': 'next-$index',
                        'name': 'Related light $index',
                      },
                  ]
                : [product],
            'pages': 1,
          },
          '/api/shop-products/public/products/test-product' => detail,
          '/api/product-reviews/public/shop-product/test-product' => {
            'total': 1,
            'average': 5,
            'distribution': [
              {'rating': 5, 'count': 1},
            ],
            'items': [
              {
                'displayName': 'Verified user',
                'rating': 5,
                'review': 'Great light',
              },
            ],
          },
          _ => {'products': [], 'items': []},
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200);
      });
      await tester.pumpWidget(
        PrakashApp(store: StoreState(StoreApi(client: client))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('LED Work Light'));
      await tester.tap(find.text('LED Work Light'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final list = find.byType(ListView).first;
      await tester.scrollUntilVisible(
        find.text('View more'),
        340,
        scrollable: find
            .descendant(of: list, matching: find.byType(Scrollable))
            .first,
      );
      await tester.tap(find.text('View more'));
      await tester.pump();
      expect(find.text('View less'), findsOneWidget);
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('Ratings and reviews'),
        220,
        scrollable: scroll,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Ratings and reviews'), findsOneWidget);
      expect(find.byType(StarRate), findsOneWidget);
      expect(find.text('Great light'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Related products'),
        260,
        scrollable: scroll,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Related LED lamp'), findsOneWidget);
      final grid = tester.widget<GridView>(
        find.byKey(const ValueKey('related-products')),
      );
      expect(grid.scrollDirection, Axis.vertical);
      expect(grid.physics, isA<NeverScrollableScrollPhysics>());
      expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        2,
      );
      final first = tester.getTopLeft(find.text('Related LED lamp'));
      final second = tester.getTopLeft(find.text('Related light 2'));
      final third = tester.getTopLeft(find.text('Related light 3'));
      expect(second.dy, first.dy);
      expect(second.dx, greaterThan(first.dx));
      expect(third.dx, first.dx);
      expect(third.dy, greaterThan(first.dy));
    },
  );
}
