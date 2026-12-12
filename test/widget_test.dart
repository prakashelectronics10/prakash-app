import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
}
