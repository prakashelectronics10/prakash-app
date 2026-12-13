import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'catalog.dart';
import 'data.dart';
import 'pulse.dart';
import 'shop_screens.dart';
import 'ui.dart';

class CatalogFeed extends StatefulWidget {
  const CatalogFeed({
    super.key,
    required this.store,
    required this.home,
    required this.category,
    required this.onBrowse,
    this.onSearch,
    this.searchRequest = 0,
  });
  final StoreState store;
  final bool home;
  final String? category;
  final ValueChanged<String?> onBrowse;
  final VoidCallback? onSearch;
  final int searchRequest;
  @override
  State<CatalogFeed> createState() => _CatalogFeedState();
}

class _CatalogFeedState extends State<CatalogFeed> {
  final ScrollController scroll = ScrollController();
  final List<Product> _items = [];
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _debounce;
  bool _busy = false;
  bool _more = true;
  int _page = 1;
  int _revision = 0;
  Object? _error;
  String _query = '';
  String? _category;
  int? _maxPrice;
  int _highestPrice = 0;
  bool _loadingSite = true;
  bool _loadingCategories = true;
  Data _site = {};
  List<String> _categories = [];
  List<Product> _trending = [];
  List<Product> _top = [];
  Object? _siteError;

  @override
  void initState() {
    super.initState();
    _category = widget.category;
    scroll.addListener(_checkMore);
    unawaited(_load());
    unawaited(_loadShelves());
    if (widget.searchRequest > 0) _focusSearch();
  }

  @override
  void didUpdateWidget(covariant CatalogFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      _category = widget.category;
      if (scroll.hasClients) scroll.jumpTo(0);
      unawaited(_reset());
    }
    if (widget.searchRequest != oldWidget.searchRequest) _focusSearch();
  }

  void _focusSearch() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (scroll.hasClients) scroll.jumpTo(0);
      _searchFocus.requestFocus();
    });
  }

  Future<void> _loadShelves() async {
    final api = widget.store.api;
    await Future.wait([
      api
          .categories()
          .then((items) {
            if (mounted) setState(() => _categories = items);
          })
          .catchError((Object _) {})
          .whenComplete(() {
            if (mounted) setState(() => _loadingCategories = false);
          }),
      if (widget.home) ...[
        api
            .site()
            .then((data) {
              if (mounted)
                setState(() {
                  _site = data;
                  _siteError = null;
                });
            })
            .catchError((Object error) {
              if (mounted) setState(() => _siteError = error);
            })
            .whenComplete(() {
              if (mounted) setState(() => _loadingSite = false);
            }),
        api
            .shelf('trending')
            .then((items) {
              if (mounted) setState(() => _trending = items);
            })
            .catchError((Object _) {}),
        api
            .shelf('top')
            .then((items) {
              if (mounted) setState(() => _top = items);
            })
            .catchError((Object _) {}),
      ],
    ]);
  }

  void _checkMore() {
    if (scroll.hasClients &&
        scroll.position.extentAfter < 650 &&
        _error == null)
      unawaited(_load());
  }

  Future<void> _reload() async {
    await Future.wait([_reset(), _loadShelves()]);
  }

  Future<void> _reset() async {
    _revision++;
    setState(() {
      _items.clear();
      _more = true;
      _page = 1;
      _busy = false;
      _error = null;
    });
    await _load();
  }

  Future<void> _load() async {
    if (_busy || !_more) return;
    final revision = _revision;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.store.api.products(
        page: _page,
        query: _query,
        category: widget.home ? null : _category,
        maxPrice: widget.home ? null : _maxPrice,
      );
      if (!mounted || revision != _revision) return;
      final keys = _items.map((item) => item.key).toSet();
      setState(() {
        _items.addAll(result.items.where((item) => keys.add(item.key)));
        _highestPrice = math.max(_highestPrice, result.maxPrice);
        _page++;
        _more = result.hasMore;
        _busy = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkMore();
      });
    } catch (error) {
      if (mounted && revision == _revision)
        setState(() {
          _error = error;
          _busy = false;
        });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Widget sliver(Widget child) => SliverToBoxAdapter(child: child);

  void _submitSearch(String value) {
    _debounce?.cancel();
    if (_query == value.trim()) return;
    _query = value.trim();
    unawaited(_reset());
  }

  Future<void> _showFilters() async {
    _searchFocus.unfocus();
    final result = await showModalBottomSheet<({String? category, int? price})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _ProductFilterSheet(
        categories: _categories,
        category: _category,
        maxPrice: _maxPrice,
        highestPrice: _highestPrice,
      ),
    );
    if (!mounted ||
        result == null ||
        (result.category == _category && result.price == _maxPrice)) {
      return;
    }
    _category = result.category;
    _maxPrice = result.price;
    unawaited(_reset());
  }

  Widget _searchBar() {
    final count = (_category == null ? 0 : 1) + (_maxPrice == null ? 0 : 1);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 9),
      child: Glass(
        radius: 19,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: widget.home ? null : _search,
                focusNode: widget.home ? null : _searchFocus,
                readOnly: widget.home,
                onTap: widget.home ? widget.onSearch : null,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search products',
                  prefixIcon: Icon(Icons.search_rounded, color: scheme.primary),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                  suffixIcon: widget.home
                      ? null
                      : ValueListenableBuilder(
                          valueListenable: _search,
                          builder: (_, value, _) => value.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _search.clear();
                                    _submitSearch('');
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                ),
                onSubmitted: _submitSearch,
                onChanged: (value) {
                  _debounce?.cancel();
                  _debounce = Timer(
                    const Duration(milliseconds: 320),
                    () => _submitSearch(value),
                  );
                },
              ),
            ),
            if (!widget.home) ...[
              Padding(
                padding: const EdgeInsets.all(4),
                child: IconButton.filledTonal(
                  tooltip: 'Open filters',
                  onPressed: _showFilters,
                  style: IconButton.styleFrom(
                    backgroundColor: count == 0
                        ? scheme.primary.withValues(alpha: .08)
                        : scheme.primary,
                    foregroundColor: count == 0
                        ? scheme.primary
                        : scheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  icon: Badge(
                    isLabelVisible: count > 0,
                    label: Text('$count'),
                    child: const Icon(Icons.tune_rounded, size: 20),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _banner(Data banner) {
    final uri = webUri(str(banner['link']));
    if (uri == null) return;
    if (uri.host == siteUri.host && uri.path.startsWith('/product/')) {
      final slug = uri.pathSegments.last;
      showProduct(
        context,
        widget.store,
        Product({
          'slug': slug,
          'name': str(banner['title']),
          'imageUrl': banner['imageUrl'],
          'sourceId': slug,
        }),
      );
    } else if (uri.path.startsWith('/learn-more') ||
        uri.fragment == 'services') {
      Navigator.of(context).push(
        nativeRoute<void>(
          Scaffold(
            appBar: AppBar(title: const Text('Services')),
            body: ServicesPage(widget.store),
          ),
        ),
      );
    } else {
      widget.onBrowse(null);
    }
  }

  Widget _categoriesBar() {
    if (_categories.isEmpty && !_loadingCategories) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(25) + 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _loadingCategories ? 5 : _categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, index) {
          if (_loadingCategories) {
            return const Skeleton(width: 92, radius: 20);
          }
          final category = _categories[index];
          return SizedBox(
            width: 96,
            child: Material(
              color: scheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => widget.onBrowse(category),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      Container(
                        width: 44,
                        height: 42,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          _categoryIcon(category),
                          size: 20,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: Center(
                          child: Text(
                            category,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              height: 1.18,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  IconData _categoryIcon(String label) {
    final key = label.toLowerCase();
    if (key.contains('light')) return Icons.lightbulb_outline;
    if (key.contains('head')) return Icons.headphones_outlined;
    if (key.contains('speaker')) return Icons.speaker_outlined;
    if (key.contains('hardware')) return Icons.build_outlined;
    if (key.contains('appliance')) return Icons.kitchen_outlined;
    if (key.contains('wiring') || key.contains('electrical'))
      return Icons.electrical_services;
    return Icons.devices_other_rounded;
  }

  Widget _shelf(List<Product> items) => SizedBox(
    height: 168 * .75 + MediaQuery.textScalerOf(context).scale(91),
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, index) => const SizedBox(width: 11),
      itemBuilder: (_, index) => SizedBox(
        width: 168,
        child: ProductTile(
          items[index],
          onTap: () => showProduct(context, widget.store, items[index]),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final services = mapsOf(_site['products'])
        .where(
          (item) => item['isActive'] != false && str(item['slug']).isNotEmpty,
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _reload,
      child: CustomScrollView(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          sliver(_searchBar()),
          if (widget.home) ...[
            sliver(
              BannerCarousel(
                slides: mapsOf(_site['heroSlider']),
                onTap: _banner,
                loading: _loadingSite,
              ),
            ),
            if (_siteError != null)
              sliver(ErrorPanel(_siteError!, onRetry: _loadShelves)),
            if (_categories.isNotEmpty || _loadingCategories)
              sliver(
                SectionHeader(
                  'Shop by category',
                  action: 'View all',
                  onAction: () => widget.onBrowse(null),
                ),
              ),
            sliver(_categoriesBar()),
            if (_trending.isNotEmpty) ...[
              sliver(const SectionHeader('Trending products')),
              sliver(_shelf(_trending)),
            ],
            if (_top.isNotEmpty) ...[
              sliver(const SectionHeader('Top products')),
              sliver(_shelf(_top)),
            ],
            if (services.isNotEmpty) ...[
              sliver(const SectionHeader('Repair services')),
              sliver(
                SizedBox(
                  height: 172,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: services.length,
                    separatorBuilder: (_, index) => const SizedBox(width: 12),
                    itemBuilder: (_, index) => SizedBox(
                      width: 190,
                      child: ServiceTile(
                        service: services[index],
                        store: widget.store,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            sliver(
              SectionHeader(
                'All products',
                action: 'Browse',
                onAction: () => widget.onBrowse(null),
              ),
            ),
          ] else if (_category != null || _maxPrice != null)
            sliver(
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (_category case final category?)
                      InputChip(
                        label: Text(category),
                        onDeleted: () {
                          _category = null;
                          unawaited(_reset());
                        },
                      ),
                    if (_maxPrice case final price?)
                      InputChip(
                        label: Text('Up to ${rupees(price.toDouble())}'),
                        onDeleted: () {
                          _maxPrice = null;
                          unawaited(_reset());
                        },
                      ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverLayoutBuilder(
              builder: (_, constraints) {
                final width = constraints.crossAxisExtent;
                final count = width < 272
                    ? 1
                    : (width / 212).ceil().clamp(2, 8);
                final tileWidth = (width - (count - 1) * 12) / count;
                final detailsHeight = MediaQuery.textScalerOf(context)
                    .scale(91);
                final placeholders = _busy
                    ? (_items.isEmpty ? count * 2 : count)
                    : 0;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count,
                    mainAxisExtent: tileWidth * .75 + detailsHeight,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: _items.length + placeholders,
                  itemBuilder: (_, index) {
                    if (index >= _items.length)
                      return const ProductTileSkeleton();
                    final product = _items[index];
                    return ProductTile(
                      product,
                      key: ValueKey(product.key),
                      onTap: () => showProduct(context, widget.store, product),
                    );
                  },
                );
              },
            ),
          ),
          if (_error != null) sliver(ErrorPanel(_error!, onRetry: _load)),
          if (!_busy && !_more && _items.isEmpty && _error == null)
            sliver(
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: Text('No matching products.')),
              ),
            ),
          sliver(const SizedBox(height: 114)),
        ],
      ),
    );
  }
}

class _ProductFilterSheet extends StatefulWidget {
  const _ProductFilterSheet({
    required this.categories,
    required this.category,
    required this.maxPrice,
    required this.highestPrice,
  });

  final List<String> categories;
  final String? category;
  final int? maxPrice;
  final int highestPrice;

  @override
  State<_ProductFilterSheet> createState() => _ProductFilterSheetState();
}

class _ProductFilterSheetState extends State<_ProductFilterSheet> {
  late String? _category = widget.category;
  late int? _maxPrice = widget.maxPrice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final maximum = math.max(widget.highestPrice, widget.maxPrice ?? 0);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filters',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close filters',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Categories', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final category in {
                          null,
                          ...widget.categories,
                          _category,
                        })
                          ChoiceChip(
                            label: Text(category ?? 'All categories'),
                            selected: _category == category,
                            onSelected: (_) =>
                                setState(() => _category = category),
                          ),
                      ],
                    ),
                    const Divider(height: 30),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Maximum price',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          _maxPrice == null
                              ? 'Any price'
                              : rupees(_maxPrice!.toDouble()),
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    if (maximum > 0)
                      Slider(
                        value: (_maxPrice ?? maximum).toDouble(),
                        max: maximum.toDouble(),
                        label: _maxPrice == null
                            ? 'Any price'
                            : rupees(_maxPrice!.toDouble()),
                        onChanged: (price) => setState(() {
                          _maxPrice = price.round() >= maximum
                              ? null
                              : price.round();
                        }),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text('Price range unavailable.'),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _category = null;
                      _maxPrice = null;
                    }),
                    child: const Text('Reset'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, (
                        category: _category,
                        price: _maxPrice,
                      )),
                      child: const Text('Show products'),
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

class BannerCarousel extends StatefulWidget {
  const BannerCarousel({
    super.key,
    required this.slides,
    required this.onTap,
    this.loading = false,
  });
  final List<Data> slides;
  final ValueChanged<Data> onTap;
  final bool loading;
  @override
  State<BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<BannerCarousel> {
  final PageController _pages = PageController(viewportFraction: .91);
  Timer? _timer;
  int _index = 0;
  bool _dragging = false;

  void _start() {
    _timer?.cancel();
    if (widget.slides.length < 2 || MediaQuery.disableAnimationsOf(context))
      return;
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted ||
          _dragging ||
          !_pages.hasClients ||
          ModalRoute.of(context)?.isCurrent != true ||
          !TickerMode.of(context))
        return;
      final next = (_index + 1) % widget.slides.length;
      if (next == 0) {
        _pages.jumpToPage(0);
      } else {
        _pages.animateToPage(
          next,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(covariant BannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slides.length != widget.slides.length) {
      if (_index >= widget.slides.length) _index = 0;
      _start();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.slides.isEmpty && !widget.loading)
      return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth =
                constraints.maxWidth * _pages.viewportFraction - 8;
            final height = cardWidth * 9 / 16 + 12;
            if (widget.loading) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Skeleton(
                  width: double.infinity,
                  height: height - 12,
                  radius: 23,
                ),
              );
            }
            return Column(
              children: [
                SizedBox(
                  height: height,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (event) {
                      if (event is ScrollStartNotification &&
                          event.dragDetails != null)
                        _dragging = true;
                      if (event is ScrollEndNotification && _dragging) {
                        _dragging = false;
                        _start();
                      }
                      return false;
                    },
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: widget.slides.length,
                      onPageChanged: (index) => setState(() => _index = index),
                      itemBuilder: (_, index) {
                        final banner = widget.slides[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Material(
                            borderRadius: BorderRadius.circular(23),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: str(banner['link']).isEmpty
                                  ? null
                                  : () => widget.onTap(banner),
                              child: Semantics(
                                image: true,
                                label: str(banner['alt']).isEmpty
                                    ? 'Shop banner ${index + 1}'
                                    : str(banner['alt']),
                                child: NetworkPicture(str(banner['imageUrl'])),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (widget.slides.length > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < widget.slides.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.all(3),
                          width: i == _index ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: i == _index
                                ? scheme.primary
                                : scheme.outlineVariant,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.service, required this.store});
  final Data service;
  final StoreState store;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ServiceDetail(service, store),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: NetworkPicture(str(service['imageUrl']), small: true),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      str(service['title']),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_outward_rounded,
                    color: scheme.primary,
                    size: 17,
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

class ServicesPage extends StatefulWidget {
  const ServicesPage(this.store, {super.key});
  final StoreState store;
  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  late Future<Data> _site = widget.store.api.site();

  @override
  Widget build(BuildContext context) => FutureBuilder<Data>(
    future: _site,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return ErrorPanel(
          snapshot.error!,
          onRetry: () => setState(() => _site = widget.store.api.site()),
        );
      if (!snapshot.hasData)
        return const Align(
          alignment: Alignment.topCenter,
          child: ContentSkeleton(rows: 6),
        );
      final services = mapsOf(snapshot.data!['products'])
          .where(
            (row) => row['isActive'] != false && str(row['slug']).isNotEmpty,
          )
          .toList();
      return RefreshIndicator(
        onRefresh: () async {
          setState(() => _site = widget.store.api.site());
          try {
            await _site;
          } catch (_) {}
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Repair & installation',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Choose a service to see what’s covered and book a visit.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (services.isEmpty)
              const SliverToBoxAdapter(
                child: Center(child: Text('No services are listed right now.')),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 114),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 236,
                  mainAxisExtent: 180,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: services.length,
                itemBuilder: (_, index) =>
                    ServiceTile(service: services[index], store: widget.store),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class ServiceDetail extends StatelessWidget {
  const ServiceDetail(this.service, this.store, {super.key});
  final Data service;
  final StoreState store;
  @override
  Widget build(BuildContext context) {
    final name = str(service['title']);
    final slug = str(service['slug']);
    final details = mapOf(service['detail']);
    final price = amount(service['price']);
    final gallery = mapsOf(service['gallery']);
    return Scaffold(
      appBar: AppBar(title: const Text('Service details')),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: FilledButton.icon(
            onPressed: () => openBooking(context, store, service),
            icon: const Icon(Icons.calendar_month_outlined),
            label: const Text('Book this service'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 25),
        children: [
          AspectRatio(
            aspectRatio: 16 / 10,
            child: NetworkPicture(str(service['imageUrl'])),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        str(details['eyebrow']).isEmpty
                            ? 'REPAIR SERVICE'
                            : str(details['eyebrow']),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.auto_awesome, size: 17),
                      label: const Text('Ask AI'),
                      onPressed: () => openPulse(
                        context,
                        store: store,
                        service: {'slug': slug, 'name': name},
                      ),
                    ),
                  ],
                ),
                Text(
                  name,
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (price != null && price > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Tag('From ${rupees(price)}'),
                  ),
                const SizedBox(height: 12),
                Text(
                  str(
                    details['overview'] ??
                        service['description'] ??
                        service['shortDescription'],
                  ),
                  style: const TextStyle(height: 1.55),
                ),
                _detailList(
                  context,
                  'What’s included',
                  textsOf(details['features'] ?? service['highlights']),
                  Icons.check_circle_outline,
                ),
                _detailList(
                  context,
                  'Ideal for',
                  textsOf(details['idealFor']),
                  Icons.handyman_outlined,
                ),
                _detailList(
                  context,
                  'How it works',
                  textsOf(details['steps']),
                  Icons.arrow_forward_rounded,
                ),
                if (gallery.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Service gallery',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 145,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: gallery.length,
                      separatorBuilder: (_, index) => const SizedBox(width: 8),
                      itemBuilder: (_, index) => SizedBox(
                        width: 176,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: NetworkPicture(
                            str(
                              gallery[index]['imageUrl'] ??
                                  gallery[index]['url'],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailList(
    BuildContext context,
    String title,
    List<String> items,
    IconData icon,
  ) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 9),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(item, style: const TextStyle(height: 1.4)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
