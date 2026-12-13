import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import 'data.dart';
import 'checkout.dart';
import 'pulse.dart';
import 'product_sections.dart';
import 'ratings.dart';
import 'ui.dart';

class ProductTile extends StatelessWidget {
  const ProductTile(this.product, {super.key, required this.onTap});
  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    return Glass(
      radius: 19,
      blur: false,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: Colors.white,
                    child: NetworkPicture(
                      product.image,
                      small: true,
                      fit: BoxFit.contain,
                    ),
                  ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    right: 8,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: RatingBadge(
                          mapOf(product.data['ratingSummary']),
                        ),
                      ),
                    ),
                  ),
                  if (product.stock <= 0)
                    const Positioned(
                      left: 8,
                      top: 8,
                      child: Tag('Out of stock'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Expanded(
                      child: Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          height: 1.2,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            product.price == null
                                ? 'View details'
                                : rupees(product.price!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primary,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.north_east_rounded,
                          size: 14,
                          color: palette.primary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProductTileSkeleton extends StatelessWidget {
  const ProductTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(19),
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AspectRatio(aspectRatio: 4 / 3, child: Skeleton(radius: 0)),
          const Expanded(child: ContentSkeleton(rows: 2)),
        ],
      ),
    ),
  );
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.available});
  final String label;
  final bool? available;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = available == true
        ? (scheme.brightness == Brightness.dark
              ? const Color(0xff7be6b9)
              : const Color(0xff087047))
        : scheme.primary;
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
    if (_adding) return;
    final existing = widget.store.inCart(product, variant: variant);
    setState(() => _adding = true);
    try {
      await widget.store.add(
        product,
        qty: 1,
        keepQuantity: true,
        variant: variant,
        summary: variant == null ? '' : variantLabel(variant!),
        couponCode: _couponCode,
      );
      if (!mounted) return;
      if (buy) {
        await openCheckout(context, widget.store);
      } else if (existing) {
        showCart(context, widget.store);
      } else {
        notify(context, 'Added to your cart.');
      }
    } catch (error) {
      if (mounted) notify(context, errorText(error));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  void _gallery(List<String> images) => Navigator.of(context).push(
    nativeRoute<void>(
      _ProductGallery(images: images, initial: photo, title: product.name),
    ),
  );

  bool _footerHidden = false;
  bool _adding = false;
  String? _couponCode;

  bool _onScroll(UserScrollNotification event) {
    if (event.depth != 0 ||
        event.metrics.axis != Axis.vertical ||
        event.direction == ScrollDirection.idle) {
      return false;
    }
    final hide =
        event.direction == ScrollDirection.reverse && event.metrics.pixels >= 0;
    if (hide != _footerHidden) setState(() => _footerHidden = hide);
    return false;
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
          body: StoreBackdrop(
            child: Stack(
              children: [
                Positioned.fill(
                  child: NotificationListener<UserScrollNotification>(
                    onNotification: _onScroll,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 780),
                        child: ListView(
                          padding: EdgeInsets.only(
                            bottom:
                                120 + MediaQuery.viewPaddingOf(context).bottom,
                          ),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: Glass(
                                blur: false,
                                child: AspectRatio(
                                  aspectRatio: 4 / 3,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      PageView.builder(
                                        itemCount: photos.length,
                                        onPageChanged: (index) =>
                                            setState(() => photo = index),
                                        itemBuilder: (_, index) =>
                                            GestureDetector(
                                              onTap: images.isEmpty
                                                  ? null
                                                  : () => _gallery(photos),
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
                                            onPressed: () =>
                                                SharePlus.instance.share(
                                                  ShareParams(
                                                    uri: product.link,
                                                  ),
                                                ),
                                            icon: const Icon(
                                              Icons.share_outlined,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 16,
                                        right: 14,
                                        child: Tag(
                                          stock > 0
                                              ? 'In stock'
                                              : 'Out of stock',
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
                                              icon: const Icon(
                                                Icons.fullscreen,
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (photos.length > 1)
                                        Positioned(
                                          bottom: 16,
                                          left: 16,
                                          child: Tag(
                                            '${photo + 1} / ${photos.length}',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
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
                                      _AskAiChip(
                                        onTap: () => openPulse(
                                          context,
                                          store: widget.store,
                                          product: {
                                            'id': product.id,
                                            'collection':
                                                product.source == 'project-part'
                                                ? 'project-parts'
                                                : 'shop-products',
                                            'name': product.name,
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    product.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          height: 1.15,
                                        ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      if (product.category.isNotEmpty)
                                        Tag(product.category),
                                      if (stock > 0 && stock <= 5)
                                        Tag(
                                          'Only $stock available',
                                          available: true,
                                        ),
                                      if ((amount(rating['total']) ?? 0) > 0)
                                        RatingBadge(rating),
                                    ],
                                  ),
                                  const SizedBox(height: 13),
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        price == null
                                            ? 'Price on request'
                                            : rupees(price),
                                        style: TextStyle(
                                          fontSize: 27,
                                          fontWeight: FontWeight.w800,
                                          color: scheme.primary,
                                        ),
                                      ),
                                      if (mrp != null &&
                                          price != null &&
                                          mrp > price)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            left: 10,
                                          ),
                                          child: Text(
                                            rupees(mrp),
                                            style: TextStyle(
                                              decoration:
                                                  TextDecoration.lineThrough,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (snapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const ContentSkeleton(rows: 3),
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
                                          initialValue:
                                              str(variant?['id']).isNotEmpty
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
                                                      item['isAvailable'] !=
                                                          false &&
                                                      (amount(item['stock']) ??
                                                              product.stock) >
                                                          0,
                                                  child: Text(
                                                    variantLabel(item),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                          onChanged: (value) => setState(() {
                                            variant = choices.firstWhere(
                                              (item) =>
                                                  str(item['id']) == value,
                                            );
                                            _couponCode = null;
                                          }),
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                            if (snapshot.hasData) ...[
                              if (product.source == 'shop-product')
                                ProductDetailSection(
                                  child: ProductOffers(
                                    key: ValueKey((
                                      product.id,
                                      str(variant?['id']),
                                    )),
                                    store: widget.store,
                                    product: product,
                                    variantId: str(variant?['id']),
                                    onChanged: (code) => _couponCode = code,
                                  ),
                                ),
                              if (product.description.isNotEmpty ||
                                  mapsOf(product.data['specifications'])
                                      .isNotEmpty ||
                                  str(product.data['warranty']).isNotEmpty)
                                ProductDetailSection(
                                  child: ProductInformation(product: product),
                                ),
                              ProductDetailSection(
                                child: ProductReviews(
                                  store: widget.store,
                                  product: product,
                                ),
                              ),
                              _RelatedProducts(
                                key: ValueKey(product.key),
                                store: widget.store,
                                product: product,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: ListenableBuilder(
                      listenable: widget.store,
                      builder: (_, _) =>
                          _productActions(enabled: canBuy && !_adding),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _productActions({required bool enabled}) {
    final hidden = _footerHidden || MediaQuery.viewInsetsOf(context).bottom > 0;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: AnimatedSlide(
        duration: duration,
        curve: Curves.easeOutCubic,
        offset: hidden ? const Offset(0, 2.2) : Offset.zero,
        child: IgnorePointer(
          ignoring: hidden,
          child: ExcludeSemantics(
            excluding: hidden,
            child: Glass(
              radius: 25,
              floating: true,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: enabled ? () => _add() : null,
                        icon: const Icon(
                          Icons.add_shopping_cart_rounded,
                          size: 17,
                        ),
                        label: Text(
                          widget.store.inCart(product, variant: variant)
                              ? 'Go to cart'
                              : 'Add to cart',
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(17),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: enabled ? () => _add(buy: true) : null,
                        icon: const Icon(Icons.bolt_rounded, size: 18),
                        label: const Text('Buy now'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(17),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RelatedProducts extends StatefulWidget {
  const _RelatedProducts({
    super.key,
    required this.store,
    required this.product,
  });
  final StoreState store;
  final Product product;

  @override
  State<_RelatedProducts> createState() => _RelatedProductsState();
}

class _RelatedProductsState extends State<_RelatedProducts> {
  late Future<List<Product>> _items = _load();

  Set<String> _labels(Product product, List<String> keys) => {
    for (final key in keys)
      for (final value
          in product.data[key] is List
              ? textsOf(product.data[key])
              : [str(product.data[key])])
        if (value.isNotEmpty)
          value.toLowerCase().replaceFirst(RegExp(r'^#'), ''),
  };

  Future<List<Product>> _load() async {
    final original = widget.product;
    final source = original.source;
    final path = source == 'project-part'
        ? '/project-parts/public/parts'
        : '/shop-products/public/products';
    final data = mapOf(
      await widget.store.api.request(path, query: {'limit': '120'}),
    );
    const categoryKeys = ['category', 'originalCategory', 'subCategory'];
    const tagKeys = ['tags', 'productTags'];
    final categories = _labels(original, categoryKeys);
    final tags = _labels(original, tagKeys);
    final ranked = <(Product, int)>[];
    final seen = <String>{original.key};
    for (final row in mapsOf(data['items'])) {
      final candidate = Product({
        ...row,
        'sourceType': row['sourceType'] ?? source,
      });
      if (candidate.id.isEmpty ||
          candidate.slug == original.slug ||
          !seen.add(candidate.key)) {
        continue;
      }
      final categoryScore =
          _labels(candidate, categoryKeys).any(categories.contains) ? 3 : 0;
      final tagScore =
          _labels(candidate, tagKeys).intersection(tags).length * 2;
      if (categoryScore + tagScore > 0)
        ranked.add((candidate, categoryScore + tagScore));
    }
    ranked.sort((a, b) {
      final score = b.$2.compareTo(a.$2);
      return score == 0 ? a.$1.name.compareTo(b.$1.name) : score;
    });
    return [for (final item in ranked.take(8)) item.$1];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Product>>(
    future: _items,
    builder: (context, snapshot) {
      final items = snapshot.data;
      if (items?.isEmpty == true) return const SizedBox.shrink();
      return ProductDetailSection(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Related products',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            if (snapshot.hasError)
              TextButton(
                onPressed: () => setState(() => _items = _load()),
                child: const Text('Retry related products'),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = (constraints.maxWidth - 12) / 2;
                  return GridView.builder(
                    key: const ValueKey('related-products'),
                    shrinkWrap: true,
                    primary: false,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent:
                          width * .75 +
                          MediaQuery.textScalerOf(context).scale(98),
                    ),
                    itemCount: items?.length ?? 2,
                    itemBuilder: (_, index) => items == null
                        ? const ProductTileSkeleton()
                        : ProductTile(
                            items[index],
                            onTap: () => showProduct(
                              context,
                              widget.store,
                              items[index],
                            ),
                          ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

class _AskAiChip extends StatelessWidget {
  const _AskAiChip({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final night = scheme.brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      customBorder: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(40),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Shimmer(
                  highlight: Colors.white.withValues(alpha: night ? .32 : .9),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: night
                            ? const [Color(0xff29457c), Color(0xff44306e)]
                            : const [Color(0xffb9dcff), Color(0xffdbcfff)],
                      ),
                    ),
                  ),
                ),
              ),
              DecoratedBox(
                decoration: ShapeDecoration(
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: scheme.primary.withValues(alpha: .23),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 16,
                        color: night ? Colors.white : const Color(0xff3848ac),
                      ),
                      Text(
                        'Ask AI',
                        style: TextStyle(
                          color: night ? Colors.white : const Color(0xff223882),
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductGallery extends StatefulWidget {
  const _ProductGallery({
    required this.images,
    required this.initial,
    required this.title,
  });
  final List<String> images;
  final int initial;
  final String title;

  @override
  State<_ProductGallery> createState() => _ProductGalleryState();
}

class _ProductGalleryState extends State<_ProductGallery> {
  late int _index = widget.initial.clamp(0, widget.images.length - 1);
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff101622),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 18, 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Back to product',
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xff273347),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.square(46),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 990),
                child: PageView.builder(
                  controller: _pages,
                  itemCount: widget.images.length,
                  onPageChanged: (index) => setState(() => _index = index),
                  itemBuilder: (_, index) => InteractiveViewer(
                    maxScale: 4,
                    child: NetworkPicture(
                      widget.images[index],
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.images.length > 1)
            Container(
              margin: const EdgeInsets.only(bottom: 15),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: const ShapeDecoration(
                color: Color(0xff273347),
                shape: StadiumBorder(),
              ),
              child: Text(
                '${_index + 1} / ${widget.images.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

void showCart(BuildContext context, StoreState store) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CartScreen(store: store)));
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key, required this.store});
  final StoreState store;

  Future<void> _quantity(BuildContext context, Data row, int quantity) async {
    try {
      await store.changeQuantity(str(row['cartId']), quantity);
    } catch (error) {
      if (context.mounted) notify(context, errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final total = store.cart.fold<double>(
        0,
        (sum, row) =>
            sum + (amount(row['price']) ?? 0) * (amount(row['quantity']) ?? 0),
      );
      final empty = store.cart.isEmpty;
      return Scaffold(
        appBar: AppBar(title: const Text('Your cart')),
        body: empty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 79,
                        height: 79,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(25),
                        ),
                        child: Icon(
                          Icons.shopping_bag_outlined,
                          size: 35,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Your cart is empty',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 15),
                      FilledButton.tonal(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Continue shopping'),
                      ),
                    ],
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                    itemCount: store.cart.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 9),
                    itemBuilder: (context, index) =>
                        _cartItem(context, store.cart[index]),
                  ),
                ),
              ),
        bottomNavigationBar: empty
            ? null
            : SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 4, 13, 10),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 700),
                      child: Glass(
                        radius: 24,
                        floating: true,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Subtotal · ${store.cartCount} ${store.cartCount == 1 ? 'item' : 'items'}',
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      rupees(total),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                onPressed: () => openCheckout(context, store),
                                icon: const Icon(Icons.lock_outline, size: 18),
                                label: const Text('Go to checkout'),
                                style: FilledButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );

  Widget _cartItem(BuildContext context, Data row) {
    final scheme = Theme.of(context).colorScheme;
    final quantity = (amount(row['quantity']) ?? 0).toInt();
    final unitPrice = amount(row['price']) ?? 0;
    final variant = str(row['variantSummary']);
    final coupon = str(row['couponCode']);
    return Glass(
      radius: 19,
      blur: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(11, 11, 9, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 76,
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: NetworkPicture(
                        str(row['productImageUrl']),
                        small: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        str(row['productName']),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      if (variant.isNotEmpty)
                        Text(
                          variant,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        '${rupees(unitPrice)} each',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove item',
                  onPressed: () => _quantity(context, row, 0),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 19,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (coupon.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(
                  'Coupon: $coupon',
                  style: TextStyle(color: scheme.primary, fontSize: 12),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: scheme.surfaceContainerLow,
                    shape: const StadiumBorder(),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Reduce quantity',
                        onPressed: quantity <= 1
                            ? null
                            : () => _quantity(context, row, quantity - 1),
                        icon: const Icon(Icons.remove, size: 17),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Text(
                          '$quantity',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Increase quantity',
                        onPressed:
                            quantity < (amount(row['stockQuantity']) ?? 0)
                            ? () => _quantity(context, row, quantity + 1)
                            : null,
                        icon: const Icon(Icons.add, size: 17),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    rupees(quantity * unitPrice),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
