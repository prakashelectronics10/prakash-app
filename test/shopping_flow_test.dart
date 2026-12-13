import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prakash_app/account.dart';
import 'package:prakash_app/address.dart';
import 'package:prakash_app/auth.dart';
import 'package:prakash_app/catalog.dart';
import 'package:prakash_app/checkout.dart';
import 'package:prakash_app/data.dart';
import 'package:prakash_app/product_sections.dart';
import 'package:prakash_app/ratings.dart';
import 'package:prakash_app/shop_screens.dart';
import 'package:prakash_app/ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _address = {
  'name': 'User Test',
  'phone': '9000000002',
  'address': 'House 1, Main Road',
  'pincode': '012345',
  'landmark': '',
};
const _profile = {'phone': '9000000001', 'name': 'User Test'};
const _product = {
  'name': 'Desk lamp',
  '_id': 'test-lamp',
  'stockQuantity': 5,
  'price': 299,
};
const _service = {'title': 'Fan repair', 'slug': 'fan-repair'};
const _order = {
  'orderId': 'PETEST123',
  'orderStatus': 'shipped',
  'paymentStatus': 'paid',
  'total': 299,
  'items': [
    {'productName': 'Desk lamp', 'productImageUrl': '/lamp.jpg', 'quantity': 1},
  ],
  'customer': _address,
};

class _Api extends StoreApi {
  _Api()
    : super(
        client: MockClient((request) async {
          expect(request.url.path, '/api/public/bookings');
          expect(request.body, contains('House 1, Main Road'));
          expect(request.body, contains('9000000001'));
          expect(request.body, contains('9000000002'));
          return http.Response('{"success":true}', 200);
        }),
      );
  Data? address;
  Data? payment;
  Data? review;
  int writes = 0;
  bool reject = false;
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Data? body,
    String? token,
    Map<String, String>? query,
    Duration? timeout,
  }) async {
    switch (path) {
      case '/customer-app/otp/send':
        return {'challengeId': 'challenge'};
      case '/customer-app/otp/verify':
        expect(body?['otp'], '123456');
        return {'token': 'valid', 'profile': _profile};
      case '/customer-app/profile/address':
        expect(method, 'PUT');
        expect(token, 'valid');
        expect(body!.containsKey('whatsappNumber'), false);
        if (reject) throw const ApiError('Address was not saved.', 400);
        address = body;
        writes++;
        return {..._profile, 'savedAddress': address};
      case '/customer-app/profile':
        return {..._profile, 'savedAddress': address};
      case '/customer-app/order-history':
        return {'appHistoryToken': 'history'};
      case '/orders/history':
        expect(body?['appHistoryToken'], 'history');
        return {
          'orders': [_order],
        };
      case '/orders/quote':
        return {'total': 299};
      case '/orders/payment':
        payment = mapOf(body?['customer']);
        throw const ApiError('Test stops before razorpay');
      case '/product-reviews/public/shop-product/test-lamp':
        if (method == 'POST') review = body;
        return {
          'average': 4.7,
          'total': 10,
          'distribution': [
            {'rating': 5, 'count': 7},
            {'rating': 4, 'count': 3},
          ],
        };
      case '/shop-products/public/products/test-lamp':
        return _product;
      default:
        return {};
    }
  }
}

void main() {
  late StoreState store;
  late _Api api;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});
    api = _Api();
  });

  Future<void> signIn(WidgetTester tester) async {
    await tester.pump();
    await store.signIn({'token': 'valid', 'profile': _profile});
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  void phoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(350, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('OTP signup offers an optional address after verification', (
    tester,
  ) async {
    store = StoreState(api);
    phoneSize(tester);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: AccountPage(store))),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Create account');
    expect(find.byType(AuthPage), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'User Test');
    await tester.enterText(find.byType(TextFormField).last, '9000000001');
    await tap(tester, 'Send WhatsApp code');
    expect(find.text('Verify your number'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '123456');
    await tap(tester, 'Verify & continue');
    expect(find.byType(AddressPage), findsOneWidget);
    await tap(tester, 'Skip');
    expect(store.address, isEmpty);
    expect(api.writes, 0);
    expect(find.text('My address'), findsOneWidget);
  });

  testWidgets(
    'first repair collects address, reuses it after restart and passes it to checkout',
    (tester) async {
      store = StoreState(api);
      phoneSize(tester);
      await signIn(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerForm(store: store, service: _service),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Add service address');
      await tester.enterText(
        find.byKey(const ValueKey('phone')),
        '+91 90000 00002',
      );
      await tester.enterText(
        find.byKey(const ValueKey('address')),
        _address['address']!,
      );
      await tester.enterText(find.byKey(const ValueKey('pincode')), '123');
      await tap(tester, 'Save address');
      expect(find.text('Enter the six-digit pincode.'), findsOneWidget);
      expect(api.writes, 0);
      await tester.enterText(find.byKey(const ValueKey('pincode')), '012345');
      await tap(tester, 'Save address');
      expect(api.address, _address);
      expect(find.text(addressLine(_address)), findsOneWidget);
      await tap(tester, 'Request booking');
      expect(find.text('Booking request received'), findsOneWidget);
      final restored = StoreState(api);
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerForm(
            key: const ValueKey('repeat'),
            store: restored,
            service: _service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Request booking'), findsOneWidget);
      expect(find.text('Pincode'), findsNothing);
      await restored.add(Product(_product), qty: 1);
      await tester.pumpWidget(
        MaterialApp(home: CheckoutScreen(store: restored)),
      );
      await tester.pumpAndSettle();
      expect(find.text(addressLine(_address)), findsOneWidget);
      await tap(tester, 'Pay ₹299 with Razorpay');
      expect(api.payment, {
        ..._address,
        'message': '',
        'whatsappNumber': _profile['phone'],
      });
      expect(api.writes, 1);
    },
  );

  testWidgets(
    'Account changes the next booking address only after a successful save',
    (tester) async {
      store = StoreState(api);
      await signIn(tester);
      await store.saveAddress(_address);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AccountPage(store))),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'My address');
      await tester.enterText(find.byKey(const ValueKey('address')), 'New road');
      api.reject = true;
      await tap(tester, 'Save address');
      expect(store.address['address'], _address['address']);
      expect(find.text('Address was not saved.'), findsOneWidget);
      api.reject = false;
      await tap(tester, 'Save address');
      expect(store.address['address'], 'New road');
      expect(store.address['whatsappNumber'], _profile['phone']);
      await store.clearSession();
      expect(store.address, isEmpty);
    },
  );

  testWidgets('guest reuse is opt-in and cleared at sign in', (tester) async {
    store = StoreState(api);
    await tester.pump();
    final guest = {..._address, 'whatsappNumber': '9000000003'};
    await store.saveAddress(guest);
    final next = StoreState(api);
    await tester.pumpAndSettle();
    expect(next.address, isEmpty);
    await store.saveAddress(guest, remember: true);
    final remembered = StoreState(api);
    await tester.pumpAndSettle();
    expect(remembered.address, guest);
    await remembered.signIn({'token': 'valid', 'profile': _profile});
    expect(remembered.address, isEmpty);
    await remembered.clearSession();
    final signedOut = StoreState(api);
    await tester.pumpAndSettle();
    expect(signedOut.address, isEmpty);
    expect(api.writes, 0);
  });

  testWidgets(
    'paid history shows image, shipping and address without destructive actions',
    (tester) async {
      store = StoreState(api);
      phoneSize(tester);
      await signIn(tester);
      await tester.pumpWidget(MaterialApp(home: OrdersScreen(store: store)));
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        expect(find.text('Desk lamp'), findsOneWidget);
        expect(find.text('Shipped'), findsOneWidget);
        expect(
          tester.widget<NetworkPicture>(find.byType(NetworkPicture)).url,
          '/lamp.jpg',
        );
        expect(
          find.textContaining(
            RegExp('cancel|delete|continue payment', caseSensitive: false),
          ),
          findsNothing,
        );
        if (i == 0) await tap(tester, 'Desk lamp');
      }
      expect(find.textContaining('House 1, Main Road'), findsOneWidget);
    },
  );

  testWidgets(
    'ratings preserve the fractional average, verify the order and accept a new score',
    (tester) async {
      store = StoreState(api);
      phoneSize(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: ListView(
              children: [
                ProductReviews(store: store, product: Product(_product)),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<RatingStars>(find.byType(RatingStars)).value, 4.7);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
      await tester.tap(find.byTooltip('Rate 5 stars'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Loved it'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'PETEST123');
      await tap(tester, 'Verify order');
      await tester.tap(find.byTooltip('Rate 4 stars').last);
      await tester.pumpAndSettle();
      expect(find.text('Really good'), findsOneWidget);
      await tap(tester, 'Submit review');
      expect(api.review?['rating'], 4);
      expect(api.review?['orderId'], 'PETEST123');
    },
  );

  testWidgets('quantity changes only in the cart and a repeated tap opens it', (
    tester,
  ) async {
    store = StoreState(api);
    phoneSize(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: ProductDetail(store: store, initial: Product(_product)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Increase quantity'), findsNothing);
    expect(find.text('Quantity'), findsNothing);
    expect(find.text('Ask AI'), findsOneWidget);
    await tester.tap(find.text('Add to cart'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.cartCount, 1);
    await tester.tap(find.text('Go to cart'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.cartCount, 1);
    await tester.tap(find.byTooltip('Increase quantity'));
    await tester.pump();
    expect(store.cartCount, 2);
  });
}
