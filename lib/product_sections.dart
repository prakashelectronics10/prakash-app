import 'dart:async';

import 'package:flutter/material.dart';

import 'data.dart';
import 'ui.dart';

class ProductDetailSection extends StatelessWidget {
  const ProductDetailSection({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 10),
      Divider(
        height: 8,
        thickness: 8,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      Padding(padding: const EdgeInsets.fromLTRB(17, 19, 17, 16), child: child),
    ],
  );
}

class ProductInformation extends StatefulWidget {
  const ProductInformation({super.key, required this.product});
  final Product product;

  @override
  State<ProductInformation> createState() => _ProductInformationState();
}

class _ProductInformationState extends State<ProductInformation> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final theme = Theme.of(context);
    final description = product.description
        .replaceAll(
          RegExp(r'<(?:br\s*/?|/p|/li|/div)>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .trim();
    final specifications = mapsOf(product.data['specifications']);
    final warranty = str(product.data['warranty']);
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.58);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (description.isNotEmpty) ...[
          Text(
            'About this product',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final painter = TextPainter(
                text: TextSpan(text: description, style: bodyStyle),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 4,
              )..layout(maxWidth: constraints.maxWidth);
              final collapsible = painter.didExceedMaxLines;
              painter.dispose();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    description,
                    style: bodyStyle,
                    maxLines: _expanded ? null : 4,
                    overflow: _expanded ? null : TextOverflow.ellipsis,
                  ),
                  if (collapsible)
                    TextButton(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      child: Text(_expanded ? 'View less' : 'View more'),
                    ),
                ],
              );
            },
          ),
        ],
        if (specifications.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Specifications',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          for (final spec in specifications)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(str(spec['label'])),
              subtitle: Text(str(spec['value'])),
            ),
        ],
        if (warranty.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Warranty'),
            subtitle: Text(warranty),
          ),
      ],
    );
  }
}

class ProductOffers extends StatefulWidget {
  const ProductOffers({
    super.key,
    required this.store,
    required this.product,
    required this.variantId,
    required this.onChanged,
  });
  final StoreState store;
  final Product product;
  final String variantId;
  final ValueChanged<String> onChanged;

  @override
  State<ProductOffers> createState() => _ProductOffersState();
}

class _ProductOffersState extends State<ProductOffers> {
  final _input = TextEditingController();
  List<Data> _offers = [];
  Data? _selected;
  bool _loading = true;
  bool _validating = false;
  String? _loadError;
  String? _applyError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final productId = Uri.encodeComponent(widget.product.id);
      final data = mapOf(
        await widget.store.api.request(
          '/coupons/product/$productId',
          query: {
            if (widget.variantId.isNotEmpty)
              'variantCombinationId': widget.variantId,
          },
        ),
      );
      if (mounted) setState(() => _offers = mapsOf(data['coupons']));
    } catch (error) {
      if (mounted) setState(() => _loadError = errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _select(Data? offer) {
    setState(() {
      _selected = offer;
      _applyError = null;
    });
    widget.onChanged(str(offer?['code']));
  }

  Future<void> _apply() async {
    final code = _input.text.trim();
    if (code.isEmpty || _validating) return;
    setState(() {
      _validating = true;
      _applyError = null;
    });
    try {
      final offer = mapOf(
        await widget.store.api.request(
          '/coupons/validate',
          method: 'POST',
          body: {
            'productId': widget.product.id,
            'code': code,
            if (widget.variantId.isNotEmpty)
              'variantCombinationId': widget.variantId,
          },
        ),
      );
      if (!mounted) return;
      if (str(offer['code']).isEmpty)
        throw const ApiError('This coupon could not be applied.');
      _select(offer);
    } catch (error) {
      if (mounted) setState(() => _applyError = errorText(error));
    } finally {
      if (mounted) setState(() => _validating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = str(_selected?['code']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.local_offer_outlined, color: scheme.primary),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Offers & coupons',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_loading) const ContentSkeleton(rows: 2),
        if (_loadError != null)
          Row(
            children: [
              const Expanded(child: Text('Offers could not be loaded.')),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        for (final offer in _offers)
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 9),
            child: ListTile(
              title: Text(
                str(offer['title']).isEmpty
                    ? str(offer['code'])
                    : str(offer['title']),
              ),
              subtitle: Text(
                '${str(offer['code'])} · Save ${rupees(amount(offer['discountAmount']) ?? 0)}',
              ),
              trailing: TextButton(
                onPressed: _validating || selected == str(offer['code'])
                    ? null
                    : () => _select(offer),
                child: Text(
                  selected == str(offer['code']) ? 'Applied' : 'Apply',
                ),
              ),
            ),
          ),
        if (selected.isNotEmpty)
          Row(
            children: [
              Icon(Icons.check_circle_outline, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$selected applied · Save ${rupees(amount(_selected?['discountAmount']) ?? 0)}',
                ),
              ),
              TextButton(
                onPressed: _validating ? null : () => _select(null),
                child: const Text('Remove'),
              ),
            ],
          ),
        const SizedBox(height: 5),
        Text(
          'Have a private coupon?',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                decoration: const InputDecoration(
                  labelText: 'Coupon code',
                  prefixIcon: Icon(Icons.sell_outlined),
                ),
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_apply()),
              ),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder(
              valueListenable: _input,
              builder: (_, value, _) => FilledButton.tonal(
                onPressed: _validating || value.text.trim().isEmpty
                    ? null
                    : _apply,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                child: _validating
                    ? const ButtonProgress()
                    : const Text('Apply'),
              ),
            ),
          ],
        ),
        if (_applyError case final message?) FormNotice(message),
      ],
    );
  }
}

class ProductReviews extends StatefulWidget {
  const ProductReviews({super.key, required this.store, required this.product});
  final StoreState store;
  final Product product;

  @override
  State<ProductReviews> createState() => _ProductReviewsState();
}

class _ProductReviewsState extends State<ProductReviews> {
  Data _summary = {};
  List<Data> _reviews = [];
  String? _error;
  bool _loading = true;
  bool _submitted = false;
  int _page = 0;

  String get _endpoint =>
      '/product-reviews/public/${widget.product.source}/${Uri.encodeComponent(widget.product.id)}';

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
    final page = more ? _page + 1 : 1;
    try {
      final data = mapOf(
        await widget.store.api.request(_endpoint, query: {'page': '$page'}),
      );
      if (!mounted) return;
      setState(() {
        _summary = data;
        _reviews = [if (more) ..._reviews, ...mapsOf(data['items'])];
        _page = page;
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _rate(int rating) async {
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _ReviewForm(
        api: widget.store.api,
        endpoint: _endpoint,
        product: widget.product.name,
        rating: rating,
      ),
    );
    if (mounted && submitted == true) {
      setState(() => _submitted = true);
      unawaited(_load());
    }
  }

  Widget _stars(int rating, {ValueChanged<int>? onTap}) => Wrap(
    spacing: onTap == null ? 1 : 3,
    children: [
      for (var i = 1; i <= 5; i++)
        if (onTap != null)
          IconButton(
            tooltip: 'Rate $i ${i == 1 ? 'star' : 'stars'}',
            onPressed: () => onTap(i),
            icon: Icon(
              i <= rating ? Icons.star_rounded : Icons.star_border_rounded,
              color: const Color(0xffbd790f),
            ),
          )
        else
          Icon(
            i <= rating ? Icons.star_rounded : Icons.star_border_rounded,
            color: const Color(0xffbd790f),
            size: 17,
          ),
    ],
  );

  Widget _ratingSummary(BuildContext context, int total, double average) {
    final scheme = Theme.of(context).colorScheme;
    final distribution = {
      for (final row in mapsOf(_summary['distribution']))
        amount(row['rating'])?.toInt(): (amount(row['count']) ?? 0).toInt(),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  Text(
                    average.toStringAsFixed(1),
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  _stars(average.round()),
                  const SizedBox(height: 4),
                  Text(
                    '$total ${total == 1 ? 'rating' : 'ratings'}',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: Column(
                children: [
                  for (var star = 5; star >= 1; star--)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Text('$star'),
                          const SizedBox(width: 6),
                          Expanded(
                            child: LinearProgressIndicator(
                              value: ((distribution[star] ?? 0) / total).clamp(
                                0.0,
                                1.0,
                              ),
                              minHeight: 5,
                              borderRadius: BorderRadius.circular(5),
                              semanticsLabel: '$star-star ratings',
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text('${distribution[star] ?? 0}'),
                        ],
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = (amount(_summary['total']) ?? 0).toInt();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Ratings and reviews',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        if (total > 0)
          _ratingSummary(context, total, amount(_summary['average']) ?? 0),
        if (_loading && _page == 0)
          const ContentSkeleton(rows: 3)
        else ...[
          const SizedBox(height: 8),
          Text(
            total == 0
                ? 'Be the first to rate this product'
                : 'Rate this product',
            style: theme.textTheme.titleSmall,
          ),
          _stars(0, onTap: _rate),
        ],
        if (_submitted)
          Text(
            'Thanks! Your rating has been recorded. Written reviews appear after approval.',
            style: TextStyle(color: scheme.primary),
          ),
        if (_reviews.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Customer reviews',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (final review in _reviews)
            Card.outlined(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            str(review['displayName']).isEmpty
                                ? 'Customer'
                                : str(review['displayName']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Verified buyer',
                          child: Icon(
                            Icons.verified,
                            color: scheme.primary,
                            size: 15,
                          ),
                        ),
                      ],
                    ),
                    if (DateTime.tryParse(str(review['createdAt']))
                        case final date?)
                      Text(
                        MaterialLocalizations.of(context)
                            .formatMediumDate(date.toLocal()),
                        style: theme.textTheme.labelSmall,
                      ),
                    const SizedBox(height: 5),
                    _stars((amount(review['rating']) ?? 0).toInt()),
                    if (str(review['review']).isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(str(review['review'])),
                    ],
                  ],
                ),
              ),
            ),
        ],
        if (_error case final error?)
          Row(
            children: [
              Expanded(child: Text(error)),
              TextButton(
                onPressed: () => _load(more: _page > 0),
                child: const Text('Retry'),
              ),
            ],
          )
        else if (_summary['hasMore'] == true)
          OutlinedButton(
            onPressed: _loading ? null : () => _load(more: true),
            child: _loading
                ? const ButtonProgress()
                : const Text('Load more reviews'),
          ),
      ],
    );
  }
}

class _ReviewForm extends StatefulWidget {
  const _ReviewForm({
    required this.api,
    required this.endpoint,
    required this.product,
    required this.rating,
  });
  final StoreApi api;
  final String endpoint;
  final String product;
  final int rating;

  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  final _order = TextEditingController();
  final _review = TextEditingController();
  late int _rating = widget.rating;
  bool _verified = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _order.dispose();
    _review.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final orderId = _order.text.trim();
    if (!RegExp(r'^[a-z\d-]{4,64}$', caseSensitive: false).hasMatch(orderId)) {
      setState(() => _error = 'Enter the Order ID from your confirmation.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.request(
        _verified ? widget.endpoint : '${widget.endpoint}/verify',
        method: 'POST',
        body: {
          'orderId': orderId,
          if (_verified) 'rating': _rating,
          if (_verified) 'review': _review.text.trim(),
        },
      );
      if (!mounted) return;
      if (_verified) {
        Navigator.of(context).pop(true);
      } else {
        FocusScope.of(context).unfocus();
        setState(() => _verified = true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _verified ? 'Write a review' : 'Verify your purchase',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 5),
          Text(widget.product),
          const SizedBox(height: 14),
          if (!_verified)
            TextField(
              controller: _order,
              enabled: !_busy,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'Order ID'),
              onSubmitted: (_) => _submit(),
            )
          else ...[
            Wrap(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i ${i == 1 ? 'star' : 'stars'}',
                    onPressed: _busy ? null : () => setState(() => _rating = i),
                    icon: Icon(
                      i <= _rating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: const Color(0xffbd790f),
                    ),
                  ),
              ],
            ),
            TextField(
              controller: _review,
              enabled: !_busy,
              maxLength: 1200,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Your review (optional)',
              ),
            ),
          ],
          if (_error case final message?) FormNotice(message),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const ButtonProgress()
                : Text(_verified ? 'Submit review' : 'Verify order'),
          ),
        ],
      ),
    ),
  );
}
