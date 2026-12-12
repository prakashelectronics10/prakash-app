import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'data.dart';
import 'site_page.dart';
import 'ui.dart';

class ProductTile extends StatelessWidget {
  const ProductTile(this.product, {super.key, required this.onTap});
  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetworkPicture(product.image, small: true),
                  if (product.stock <= 0)
                    const Positioned(
                      left: 9,
                      top: 9,
                      child: Tag('Unavailable'),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    product.price == null
                        ? 'View details'
                        : rupees(product.price!),
                    style: TextStyle(
                      color: palette.primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.available});
  final String label;
  final bool? available;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = available == true ? const Color(0xff128049) : scheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

void showProduct(BuildContext context, StoreState store, Product product) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ProductDetail(store: store, initial: product),
    ),
  );
}

class ProductDetail extends StatefulWidget {
  const ProductDetail({super.key, required this.store, required this.initial});
  final StoreState store;
  final Product initial;
  @override
  State<ProductDetail> createState() => _ProductDetailState();
}

class _ProductDetailState extends State<ProductDetail> {
  late Product product = widget.initial;
  Future<Product>? _detail;
  Data? variant;
  int quantity = 1;
  int photo = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _detail = widget.store.api.detail(widget.initial).then((result) {
      product = result;
      final choices = mapsOf(result.data['variantCombinations'])
          .where((v) => v['isAvailable'] != false);
      if (choices.isNotEmpty) {
        variant = choices.firstWhere(
          (v) => (amount(v['stock']) ?? result.stock) > 0,
          orElse: () => choices.first,
        );
      }
      widget.store.viewed(result);
      return result;
    });
  }

  int get stock => variant?['isAvailable'] == false
      ? 0
      : (amount(variant?['stock']) ?? product.stock).toInt().clamp(0, 99);
  String variantLabel(Data row) {
    final ids = textsOf(row['optionIds']).toSet();
    final names = [
      for (final group in mapsOf(product.data['variantGroups']))
        for (final option in mapsOf(group['options']))
          if (ids.contains(str(option['id'])))
            str(option['label'] ?? option['name'] ?? option['value']),
    ].where((name) => name.isNotEmpty);
    return names.isEmpty
        ? str(row['label'] ?? row['name'] ?? row['sku'] ?? row['id'])
        : names.join(' · ');
  }

  Future<void> _add({bool buy = false}) async {
    try {
      await widget.store.add(
        product,
        qty: quantity,
        variant: variant,
        summary: variant == null ? '' : variantLabel(variant!),
      );
      if (!mounted) return;
      if (buy) {
        await openSite(
          context,
          'Secure checkout',
          siteUri.resolve('/checkout'),
          cart: widget.store.cart,
          onCartChanged: widget.store.syncCheckoutCart,
        );
      } else {
        notify(context, 'Added to your cart.');
      }
    } catch (error) {
      if (mounted) notify(context, error.toString());
    }
  }

  void _gallery(List<String> images) {
    final controller = PageController(initialPage: photo);
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: Text(product.name),
              ),
              body: PageView.builder(
                controller: controller,
                itemCount: images.length,
                itemBuilder: (_, index) => InteractiveViewer(
                  child: NetworkPicture(images[index], fit: BoxFit.contain),
                ),
              ),
            ),
          ),
        )
        .whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Product>(
      future: _detail,
      builder: (context, snapshot) {
        final images = product.images;
        final photos = images.isEmpty ? [''] : images;
        final price = amount(variant?['price']) ?? product.price;
        final mrp = amount(variant?['mrp']) ?? product.mrp;
        final choices = mapsOf(product.data['variantCombinations']);
        final rating = mapOf(product.data['ratingSummary']);
        final canBuy =
            snapshot.hasData &&
            stock > 0 &&
            price != null &&
            (choices.isEmpty || variant != null);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Product details'),
            actions: [
              IconButton(
                tooltip: 'Cart',
                onPressed: () => showCart(context, widget.store),
                icon: const Icon(Icons.shopping_bag_outlined),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: canBuy ? () => _add() : null,
                      icon: const Icon(
                        Icons.add_shopping_cart_rounded,
                        size: 19,
                      ),
                      label: const Text('Add to cart'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: canBuy ? () => _add(buy: true) : null,
                      child: const Text('Buy now'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 22),
            children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PageView.builder(
                      itemCount: photos.length,
                      onPageChanged: (index) => setState(() => photo = index),
                      itemBuilder: (_, index) => GestureDetector(
                        onTap: images.isEmpty ? null : () => _gallery(photos),
                        child: NetworkPicture(
                          photos[index],
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 14,
                      child: Glass(
                        radius: 22,
                        child: IconButton(
                          tooltip: 'Share product',
                          onPressed: () => SharePlus.instance.share(
                            ShareParams(uri: product.link),
                          ),
                          icon: const Icon(Icons.share_outlined),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 16,
                      right: 14,
                      child: Tag(
                        stock > 0 ? 'In stock' : 'Out of stock',
                        available: stock > 0,
                      ),
                    ),
                    if (images.isNotEmpty)
                      Positioned(
                        bottom: 12,
                        right: 14,
                        child: Glass(
                          radius: 22,
                          child: IconButton(
                            tooltip: 'View full size',
                            onPressed: () => _gallery(photos),
                            icon: const Icon(Icons.fullscreen),
                          ),
                        ),
                      ),
                    if (photos.length > 1)
                      Positioned(
                        bottom: 16,
                        left: 16,
                        child: Tag('${photo + 1} / ${photos.length}'),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 15, 18, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            product.source == 'project-part'
                                ? 'WIRING ACCESSORY'
                                : 'SHOP PRODUCT',
                            style: TextStyle(
                              letterSpacing: 1.5,
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.auto_awesome, size: 17),
                          label: const Text('Ask AI'),
                          onPressed: () => openSite(
                            context,
                            'Pulse AI',
                            siteUri
                                .resolve('/pulse-ai')
                                .replace(
                                  fragment:
                                      'product?${Uri(queryParameters: {'id': product.id, 'collection': product.source == 'project-part' ? 'project-parts' : 'shop-products', 'name': product.name}).query}',
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      product.name,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800, height: 1.15),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (product.category.isNotEmpty) Tag(product.category),
                        if (stock > 0 && stock <= 5)
                          Tag('Only $stock available', available: true),
                        if ((amount(rating['total']) ?? 0) > 0)
                          Tag(
                            '★ ${rating['average']} · ${rating['total']} ratings',
                          ),
                      ],
                    ),
                    const SizedBox(height: 13),
                    Row(
                      children: [
                        Text(
                          price == null ? 'Price on request' : rupees(price),
                          style: TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                        if (mrp != null && price != null && mrp > price)
                          Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Text(
                              rupees(mrp),
                              style: TextStyle(
                                decoration: TextDecoration.lineThrough,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator(),
                    if (snapshot.hasError)
                      ErrorPanel(
                        snapshot.error!,
                        onRetry: () => setState(_load),
                      ),
                    if (snapshot.hasData) ...[
                      if (choices.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: DropdownButtonFormField<String>(
                            initialValue: str(variant?['id']).isNotEmpty
                                ? str(variant?['id'])
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Select option',
                            ),
                            isExpanded: true,
                            items: choices
                                .map(
                                  (item) => DropdownMenuItem(
                                    value: str(item['id']),
                                    enabled:
                                        item['isAvailable'] != false &&
                                        (amount(item['stock']) ??
                                                product.stock) >
                                            0,
                                    child: Text(
                                      variantLabel(item),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) => setState(() {
                              variant = choices.firstWhere(
                                (item) => str(item['id']) == value,
                              );
                              quantity = 1;
                            }),
                          ),
                        ),
                      if (stock > 0)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            const Text(
                              'Quantity',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Decrease quantity',
                              onPressed: quantity > 1
                                  ? () => setState(() => quantity--)
                                  : null,
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            Text('$quantity'),
                            IconButton(
                              tooltip: 'Increase quantity',
                              onPressed: quantity < stock
                                  ? () => setState(() => quantity++)
                                  : null,
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ],
                        ),
                    ],
                    if (product.description.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'About this product',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        product.description.replaceAll(RegExp(r'<[^>]+>'), ''),
                        style: const TextStyle(height: 1.55),
                      ),
                    ],
                    if (mapsOf(product.data['specifications']).isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Specifications',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final spec in mapsOf(product.data['specifications']))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(str(spec['label'])),
                          subtitle: Text(str(spec['value'])),
                        ),
                    ],
                    if (str(product.data['warranty']).isNotEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.verified_user_outlined),
                        title: const Text('Warranty'),
                        subtitle: Text(str(product.data['warranty'])),
                      ),
                    TextButton.icon(
                      onPressed: () => openSite(
                        context,
                        'Product offers and reviews',
                        product.link,
                      ),
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('Offers and reviews'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

void showCart(BuildContext context, StoreState store) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CartScreen(store: store)));
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key, required this.store});
  final StoreState store;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final total = store.cart.fold<double>(
        0,
        (sum, row) =>
            sum + (amount(row['price']) ?? 0) * (amount(row['quantity']) ?? 0),
      );
      return Scaffold(
        appBar: AppBar(title: const Text('Your cart')),
        body: store.cart.isEmpty
            ? const Center(child: Text('Your cart is empty.'))
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: store.cart.length,
                separatorBuilder: (_, index) => const Divider(),
                itemBuilder: (_, index) {
                  final row = store.cart[index];
                  final quantity = (row['quantity'] as num).toInt();
                  return ListTile(
                    leading: SizedBox(
                      width: 54,
                      height: 54,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: NetworkPicture(
                          str(row['productImageUrl']),
                          small: true,
                        ),
                      ),
                    ),
                    title: Text(str(row['productName'])),
                    subtitle: Text(
                      '${str(row['variantSummary'])} ${rupees(amount(row['price']) ?? 0)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Reduce quantity',
                          onPressed: () => unawaited(
                            store.changeQuantity(
                              str(row['cartId']),
                              quantity - 1,
                            ),
                          ),
                          icon: Icon(
                            quantity > 1 ? Icons.remove : Icons.delete_outline,
                          ),
                        ),
                        Text('$quantity'),
                        IconButton(
                          tooltip: 'Increase quantity',
                          onPressed:
                              quantity < (amount(row['stockQuantity']) ?? 0)
                              ? () => unawaited(
                                  store.changeQuantity(
                                    str(row['cartId']),
                                    quantity + 1,
                                  ),
                                )
                              : null,
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                  );
                },
              ),
        bottomNavigationBar: store.cart.isEmpty
            ? null
            : SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: () => openSite(
                      context,
                      'Secure checkout',
                      siteUri.resolve('/checkout'),
                      cart: store.cart,
                      onCartChanged: store.syncCheckoutCart,
                    ),
                    child: Text('Checkout · ${rupees(total)}'),
                  ),
                ),
              ),
      );
    },
  );
}
