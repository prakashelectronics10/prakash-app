import 'dart:async';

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
  });
  final StoreState store;
  final bool home;
  final String? category;
  final ValueChanged<String?> onBrowse;
  @override
  State<CatalogFeed> createState() => _CatalogFeedState();
}

class _CatalogFeedState extends State<CatalogFeed> {
  final ScrollController scroll = ScrollController();
  final List<Product> _items = [];
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  bool _busy = false;
  bool _more = true;
  int _page = 1;
  int _revision = 0;
  Object? _error;
  String _query = '';
  Data _site = {};
  List<String> _categories = [];
  List<Product> _trending = [];
  List<Product> _top = [];
  Object? _siteError;

  @override
  void initState() {
    super.initState();
    scroll.addListener(_checkMore);
    unawaited(_load());
    unawaited(_loadShelves());
  }

  @override
  void didUpdateWidget(covariant CatalogFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      if (scroll.hasClients) scroll.jumpTo(0);
      unawaited(_reset());
    }
  }

  Future<void> _loadShelves() async {
    final api = widget.store.api;
    await Future.wait([
      api
          .categories()
          .then((items) {
            if (mounted) setState(() => _categories = items);
          })
          .catchError((Object _) {}),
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
        category: widget.home ? null : widget.category,
      );
      if (!mounted || revision != _revision) return;
      final keys = _items.map((item) => item.key).toSet();
      setState(() {
        _items.addAll(result.items.where((item) => keys.add(item.key)));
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
    scroll.dispose();
    super.dispose();
  }

  Widget sliver(Widget child) => SliverToBoxAdapter(child: child);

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
    if (_categories.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 100,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _categories.length,
        separatorBuilder: (_, index) => const SizedBox(width: 9),
        itemBuilder: (_, index) {
          final category = _categories[index];
          return SizedBox(
            width: 87,
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(17),
              child: InkWell(
                borderRadius: BorderRadius.circular(17),
                onTap: () => widget.onBrowse(category),
                child: Padding(
                  padding: const EdgeInsets.all(7),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primaryContainer,
                        child: Icon(
                          _categoryIcon(category),
                          size: 17,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        category,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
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
    height: 224,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, index) => const SizedBox(width: 11),
      itemBuilder: (_, index) => SizedBox(
        width: 160,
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
          if (widget.home) ...[
            sliver(
              BannerCarousel(
                slides: mapsOf(_site['heroSlider']),
                onTap: _banner,
              ),
            ),
            if (_siteError != null)
              sliver(ErrorPanel(_siteError!, onRetry: _loadShelves)),
            if (_categories.isNotEmpty)
              sliver(const SectionHeader('Shop by category')),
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
          ] else ...[
            sliver(
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search products',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _debounce?.cancel();
                              _search.clear();
                              _query = '';
                              unawaited(_reset());
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                  onSubmitted: (value) {
                    _debounce?.cancel();
                    _query = value;
                    unawaited(_reset());
                  },
                  onChanged: (value) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 350), () {
                      _query = value;
                      unawaited(_reset());
                    });
                  },
                ),
              ),
            ),
            sliver(
              SizedBox(
                height: 60,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: widget.category == null,
                      onSelected: (_) => widget.onBrowse(null),
                    ),
                    for (final category in _categories)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(category),
                          selected: widget.category == category,
                          onSelected: (_) => widget.onBrowse(category),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 226,
                mainAxisExtent: 229,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: _items.length,
              itemBuilder: (_, index) {
                final product = _items[index];
                return ProductTile(
                  product,
                  key: ValueKey(product.key),
                  onTap: () => showProduct(context, widget.store, product),
                );
              },
            ),
          ),
          if (_busy)
            sliver(
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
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

class BannerCarousel extends StatefulWidget {
  const BannerCarousel({super.key, required this.slides, required this.onTap});
  final List<Data> slides;
  final ValueChanged<Data> onTap;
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
    if (widget.slides.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        SizedBox(
          height: (MediaQuery.sizeOf(context).width * .49).clamp(168, 280),
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (event is ScrollStartNotification && event.dragDetails != null)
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
                    color: i == _index ? scheme.primary : scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
            ],
          ),
      ],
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
        return const Center(child: CircularProgressIndicator());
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
