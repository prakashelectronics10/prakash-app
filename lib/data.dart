import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef Data = Map<String, dynamic>;

const siteOrigin = String.fromEnvironment(
  'PRAKASH_SITE_ORIGIN',
  defaultValue: 'https://prakashelectronics.in',
);
final siteUri = Uri.parse(siteOrigin);

Data mapOf(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Data> mapsOf(dynamic value) =>
    value is List ? value.whereType<Map>().map(mapOf).toList() : [];
List<String> textsOf(dynamic value) => value is List
    ? value
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList()
    : [];
String str(dynamic value) => value?.toString().trim() ?? '';
double? amount(dynamic value) => double.tryParse(str(value));
String rupees(double value) =>
    '₹${value.toStringAsFixed(value.truncateToDouble() == value ? 0 : 2)}';

Uri? webUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null || value.trim().isEmpty) return null;
  final absolute = siteUri.resolveUri(uri);
  return absolute.scheme == 'https' && absolute.host.isNotEmpty
      ? absolute
      : null;
}

String pictureUrl(String value, {bool small = false}) {
  final uri = webUri(value);
  if (uri == null) return '';
  if (uri.host != 'res.cloudinary.com' ||
      !uri.path.contains('/image/upload/')) {
    return uri.toString();
  }
  // Keep replacements inside the existing Cloudinary transformation.
  var path = uri.path.replaceFirst(RegExp(r'(?<=[/,])f_auto(?=[,/])'), 'f_jpg');
  if (small) path = path.replaceFirst(RegExp(r'(?<=[/,])w_\d+'), 'w_640');
  return uri.replace(path: path).toString();
}

String indianMobile(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91'))
    return digits.substring(2);
  if (digits.length == 11 && digits.startsWith('0')) return digits.substring(1);
  return digits;
}

bool validMobile(String value) =>
    RegExp(r'^[6-9][0-9]{9}$').hasMatch(indianMobile(value));

class ApiError implements Exception {
  const ApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class StoreApi {
  StoreApi({http.Client? client}) : client = client ?? http.Client();
  final http.Client client;

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Data? body,
    String? token,
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final uri = siteUri.resolve('/api$path').replace(queryParameters: query);
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final response = await http.Response.fromStream(
        await client.send(request).timeout(timeout),
      ).timeout(timeout);
      return decode(response);
    } on TimeoutException {
      throw const ApiError('The request timed out. Please try again.');
    } on http.ClientException {
      throw const ApiError(
        'Could not connect. Check your internet connection.',
      );
    }
  }

  Future<Data> pulseChat(Data body, ValueChanged<String> onProgress) async {
    const timeout = Duration(seconds: 85);
    final request =
        http.Request('POST', siteUri.resolve('/api/science-ai/chat'))
          ..followRedirects = false
          ..headers.addAll({
            'Accept': 'application/x-ndjson',
            'Content-Type': 'application/json',
          })
          ..body = jsonEncode(body);
    try {
      final response = await client.send(request).timeout(timeout);
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode >= 300 ||
          !type.startsWith('application/x-ndjson')) {
        return mapOf(
          decode(await http.Response.fromStream(response).timeout(timeout)),
        );
      }
      await for (final line
          in response.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .timeout(timeout)) {
        if (line.trim().isEmpty) continue;
        final event = mapOf(jsonDecode(line));
        if (event['type'] == 'progress') {
          onProgress(str(event['stage']));
        } else if (event['type'] == 'result') {
          final payload = mapOf(event['payload']);
          if (payload['success'] != true) {
            throw ApiError(
              str(payload['message']).isEmpty
                  ? 'Pulse AI could not complete the request.'
                  : str(payload['message']),
            );
          }
          return mapOf(payload['data']);
        } else if (event['type'] == 'error') {
          throw ApiError(
            str(event['message']).isEmpty
                ? 'Pulse AI could not complete the request.'
                : str(event['message']),
          );
        }
      }
      throw const ApiError(
        'The connection ended before the reply arrived. Try again.',
      );
    } on TimeoutException {
      throw const ApiError('Pulse AI took too long to respond. Try again.');
    } on FormatException {
      throw const ApiError('Could not read the reply. Try again.');
    } on http.ClientException {
      throw const ApiError(
        'Could not connect. Check your internet connection.',
      );
    }
  }

  dynamic decode(http.Response response) {
    if (response.statusCode == 204) return null;
    Data payload;
    try {
      payload = mapOf(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      throw ApiError(
        'This service is temporarily unavailable.',
        response.statusCode,
      );
    }
    if (response.statusCode >= 400 ||
        payload['success'] == false ||
        payload.isEmpty) {
      final message = str(payload['message']);
      throw ApiError(
        message.isNotEmpty ? message : 'Could not complete the request.',
        response.statusCode,
      );
    }
    return payload['data'] ?? payload;
  }

  Future<Uint8List> invoice(String path) async {
    try {
      final req = http.Request('GET', siteUri.resolve('/api$path'))
        ..followRedirects = false;
      final response = await client
          .send(req)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 ||
          !(response.headers['content-type'] ?? '').startsWith(
            'application/pdf',
          )) {
        await response.stream.drain<void>();
        throw const ApiError(
          'Invoice unavailable. Reload your order for a fresh link.',
        );
      }
      final bytes = BytesBuilder();
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 20),
      )) {
        if (bytes.length + chunk.length > 15 * 1024 * 1024)
          throw const ApiError('The invoice is too large to open.');
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } finally {
      client.close();
    }
  }

  Future<Data> site() async => mapOf(await request('/public/site'));

  Future<ProductPage> products({
    int page = 1,
    String query = '',
    String? category,
    int? maxPrice,
  }) async {
    final result = mapOf(
      await request(
        '/shop-products/public/products',
        query: {
          'page': '$page',
          'limit': '20',
          if (query.trim().isNotEmpty) 'search': query.trim(),
          if (category != null) 'category': category,
          if (maxPrice != null) 'maxPrice': '$maxPrice',
        },
      ),
    );
    final items = mapsOf(result['items']).map(Product.new).toList();
    return ProductPage(
      items,
      page < (amount(result['pages']) ?? 0),
      maxPrice: (amount(result['maxPrice']) ?? 0).ceil(),
    );
  }

  Future<List<Product>> shelf(String path) async =>
      mapsOf(mapOf(await request('/shop-products/public/$path'))['items'])
          .map(Product.new)
          .toList();

  Future<List<String>> categories() async =>
      textsOf(await request('/shop-products/public/categories'));

  Future<Product> detail(Product product) async {
    final path = product.source == 'project-part'
        ? '/project-parts/public/parts/${Uri.encodeComponent(product.slug)}'
        : '/shop-products/public/products/${Uri.encodeComponent(product.id)}';
    final details = mapOf(await request(path));
    return Product({
      ...product.data,
      ...details,
      'sourceType': details['sourceType'] ?? product.source,
    });
  }

  Future<Data> photo(Uint8List bytes, String token) async {
    final request =
        http.MultipartRequest(
            'PUT',
            siteUri.resolve('/api/customer-app/profile/image'),
          )
          ..headers['Authorization'] = 'Bearer $token'
          ..files.add(
            http.MultipartFile.fromBytes(
              'image',
              bytes,
              filename: 'profile.jpg',
            ),
          );
    final response = await http.Response.fromStream(
      await client.send(request).timeout(const Duration(seconds: 30)),
    ).timeout(const Duration(seconds: 30));
    return mapOf(decode(response));
  }
}

class ProductPage {
  const ProductPage(this.items, this.hasMore, {this.maxPrice = 0});
  final List<Product> items;
  final bool hasMore;
  final int maxPrice;
}

class Product {
  Product(this.data);
  final Data data;
  String get id => str(data['sourceId'] ?? data['_id'] ?? data['id']);
  String get slug => str(data['slug']).isEmpty ? id : str(data['slug']);
  String get source => str(data['sourceType']).isEmpty
      ? 'shop-product'
      : str(data['sourceType']);
  String get key => '$source:$id';
  String get name => str(data['name']);
  String get category => str(data['category']);
  String get image => str(data['imageUrl']);
  String get description =>
      str(data['description'] ?? data['shortDescription']);
  String get availability => str(data['availability']);
  double? get price => amount(data['price']);
  double? get mrp => amount(data['mrp']);
  int get stock {
    if (RegExp(
      'out of stock|not available|unavailable',
      caseSensitive: false,
    ).hasMatch(availability))
      return 0;
    return (amount(
              data['stockQuantity'] ?? data['quantity'] ?? data['stock'],
            ) ??
            1)
        .toInt()
        .clamp(0, 99);
  }

  List<String> get images => {
    if (image.isNotEmpty) image,
    for (final entry in (data['images'] is List ? data['images'] as List : []))
      if (entry is Map) str(entry['url'] ?? entry['imageUrl']) else str(entry),
  }.where((url) => url.isNotEmpty).toList();
  Uri get link => siteUri.resolve('/product/${Uri.encodeComponent(slug)}');
}

class StoreState extends ChangeNotifier {
  StoreState(this.api) {
    unawaited(restore());
  }
  final StoreApi api;
  final _secure = const FlutterSecureStorage();
  final _prefs = SharedPreferencesAsync();
  final Set<String> recordedViews = {};
  Data? profile;
  String? token;
  Data _guestAddress = {};
  bool rememberGuest = false;

  Data get address {
    if (token == null) return {..._guestAddress};
    final saved = mapOf(profile?['savedAddress']);
    if (saved.isEmpty) return {};
    return {...saved, 'whatsappNumber': str(profile?['phone'])};
  }

  Future<void> saveAddress(Data value, {bool remember = false}) async {
    final active = token;
    if (active == null) {
      if (remember) {
        await _secure.write(key: 'guest_address', value: jsonEncode(value));
      } else if (rememberGuest) {
        await _secure.delete(key: 'guest_address');
      }
      rememberGuest = remember;
      _guestAddress = {...value};
      notifyListeners();
      return;
    }
    try {
      final fresh = mapOf(
        await api.request(
          '/customer-app/profile/address',
          method: 'PUT',
          token: active,
          body: value,
        ),
      );
      if (token != active || mapOf(fresh['savedAddress']).isEmpty) {
        throw const ApiError('Could not save the address. Try again.');
      }
      await saveProfile(fresh);
    } on ApiError catch (error) {
      if (error.status == 401 && token == active) await clearSession();
      rethrow;
    }
  }

  bool restoring = true;
  List<Data> cart = [];
  bool dark = false;
  int get cartCount => cart.fold(
    0,
    (sum, row) => sum + ((row['quantity'] as num?)?.toInt() ?? 0),
  );

  Future<void> restore() async {
    try {
      dark = await _prefs.getBool('dark') ?? false;
      final encodedCart = await _prefs.getString('cart');
      if (encodedCart != null) cart = mapsOf(jsonDecode(encodedCart));
    } catch (_) {}
    try {
      token = await _secure.read(key: 'customer_session');
      if (token == null) {
        final guest = await _secure.read(key: 'guest_address');
        if (guest != null) {
          _guestAddress = mapOf(jsonDecode(guest));
          rememberGuest = _guestAddress.isNotEmpty;
        }
      } else {
        final saved = await _secure.read(key: 'customer_profile');
        if (saved != null) profile = mapOf(jsonDecode(saved));
        try {
          final fresh = mapOf(
            await api.request('/customer-app/profile', token: token),
          );
          await saveProfile(fresh);
        } on ApiError catch (error) {
          if (error.status == 401) await clearSession();
        }
      }
    } catch (_) {}
    restoring = false;
    notifyListeners();
  }

  Future<void> saveProfile(Data value) async {
    await _secure.write(key: 'customer_profile', value: jsonEncode(value));
    profile = value;
    notifyListeners();
  }

  Future<void> signIn(Data result) async {
    final value = str(result['token']);
    if (value.isEmpty)
      throw const ApiError('The server did not create a session.');
    if (rememberGuest) await _secure.delete(key: 'guest_address');
    _guestAddress = {};
    rememberGuest = false;
    await _secure.write(key: 'customer_session', value: value);
    token = value;
    await saveProfile(mapOf(result['profile']));
  }

  Future<void> clearSession() async {
    await _secure.delete(key: 'customer_session');
    await _secure.delete(key: 'customer_profile');
    token = null;
    profile = null;
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await api.request(
        '/customer-app/session',
        method: 'DELETE',
        token: token,
      );
    } on ApiError catch (error) {
      if (error.status != 401) rethrow;
    }
    await clearSession();
  }

  String get _historyKey => 'pulse_history:${str(profile?['phone'])}';

  Future<List<Data>> readPulseHistory() async {
    try {
      final raw = await _prefs.getString(_historyKey);
      return raw == null ? [] : mapsOf(jsonDecode(raw));
    } catch (_) {
      return [];
    }
  }

  Future<Data> readPulseWorkspace() async {
    try {
      final raw = await _prefs.getString('$_historyKey:workspace');
      return raw == null ? {} : mapOf(jsonDecode(raw));
    } catch (_) {
      return {};
    }
  }

  Future<void> savePulseWorkspace(Data data) =>
      _prefs.setString('$_historyKey:workspace', jsonEncode(data));

  Future<Data> readPayment() async {
    final raw = await _secure.read(key: 'pending_payment');
    return raw == null ? {} : mapOf(jsonDecode(raw));
  }

  Future<void> savePayment(Data value) =>
      _secure.write(key: 'pending_payment', value: jsonEncode(value));

  Future<void> clearPayment() => _secure.delete(key: 'pending_payment');

  Future<void> removePurchased(List<Data> submitted) async {
    final quantities = {
      for (final row in submitted)
        str(row['cartId']): (amount(row['quantity']) ?? 0).toInt(),
    };
    final remaining = <Data>[];
    for (final row in cart) {
      final count =
          (amount(row['quantity']) ?? 0).toInt() -
          (quantities[str(row['cartId'])] ?? 0);
      if (count > 0) remaining.add({...row, 'quantity': count});
    }
    cart = remaining;
    await _commitCart();
  }

  Future<void> setDark(bool value) async {
    dark = value;
    notifyListeners();
    await _prefs.setBool('dark', value);
  }

  void viewed(Product product) {
    if (!recordedViews.add(product.key) || product.id.isEmpty) return;
    unawaited(
      api
          .request(
            '/shop-products/public/products/${Uri.encodeComponent(product.id)}/view',
            method: 'POST',
            body: {'sourceType': product.source},
          )
          .then<void>(
            (_) {},
            onError: (Object _) {
              recordedViews.remove(product.key);
            },
          ),
    );
  }

  String cartKey(Product product, Data? variant) {
    final id = str(variant?['id']);
    return [product.key, if (id.isNotEmpty) id].join(':');
  }

  bool inCart(Product product, {Data? variant}) =>
      cart.any((item) => item['cartId'] == cartKey(product, variant));

  Future<void> add(
    Product product, {
    required int qty,
    bool keepQuantity = false,
    Data? variant,
    String summary = '',
    String? couponCode,
  }) async {
    final variantId = str(variant?['id']);
    final id = cartKey(product, variant);
    final cap = (amount(variant?['stock']) ?? product.stock).toInt().clamp(
      0,
      99,
    );
    if (cap == 0 || variant?['isAvailable'] == false)
      throw const ApiError('This selection is out of stock.');
    final index = cart.indexWhere((row) => row['cartId'] == id);
    final current = index < 0 ? 0 : (cart[index]['quantity'] as num).toInt();
    final next = keepQuantity && current > 0 ? current : current + qty;
    if (next > cap) throw ApiError('Only $cap available for this selection.');
    final row = <String, dynamic>{
      'cartId': id,
      'sourceType': product.source,
      'sourceId': product.id,
      'productId': product.id,
      'productSlug': product.slug,
      'productName': product.name,
      'productCategory': product.category,
      'productImageUrl': str(variant?['imageUrl']).isNotEmpty
          ? variant!['imageUrl']
          : product.image,
      'availability': product.availability,
      'stockQuantity': cap,
      'price': amount(variant?['price']) ?? product.price,
      'quantity': next,
      'variantCombinationId': variantId,
      'variantSummary': summary,
      'variantOptionIds': textsOf(variant?['optionIds']),
      if (couponCode != null ||
          (index >= 0 && cart[index].containsKey('couponCode')))
        'couponCode': couponCode ?? str(cart[index]['couponCode']),
    };
    cart = [...cart];
    if (index < 0) {
      cart.add(row);
    } else {
      cart[index] = row;
    }
    await _commitCart();
  }

  Future<void> changeQuantity(String id, int quantity) async {
    cart = cart
        .where((row) => row['cartId'] != id || quantity > 0)
        .map(
          (row) => row['cartId'] == id
              ? {
                  ...row,
                  'quantity': quantity.clamp(
                    1,
                    (row['stockQuantity'] as num).toInt(),
                  ),
                }
              : row,
        )
        .toList();
    await _commitCart();
  }

  Future<void> syncCheckoutCart(List<Data> rows) async {
    final items = <String, Data>{};
    for (final row in rows) {
      final id = str(row['cartId']);
      final type = str(row['sourceType']);
      final quantity = amount(row['quantity'])?.toInt() ?? 0;
      final stock = (amount(row['stockQuantity']) ?? 99).toInt().clamp(0, 99);
      if (id.isEmpty ||
          str(row['productName']).isEmpty ||
          !['shop-product', 'project-part'].contains(type) ||
          str(row['sourceId']).isEmpty ||
          quantity < 1 ||
          stock < 1) {
        continue;
      }
      items[id] = {
        ...row,
        'quantity': quantity.clamp(1, stock),
        'stockQuantity': stock,
      };
    }
    cart = items.values.toList();
    await _commitCart();
  }

  Future<void> _commitCart() async {
    notifyListeners();
    await _prefs.setString('cart', jsonEncode(cart));
  }
}
