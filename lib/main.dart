import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'account.dart';
import 'catalog.dart';
import 'data.dart';
import 'home.dart';
import 'pulse.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(PrakashApp(store: StoreState(StoreApi())));
}

class PrakashApp extends StatelessWidget {
  const PrakashApp({super.key, required this.store});
  final StoreState store;

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: blue,
      primary: brightness == Brightness.dark ? const Color(0xffa8c8ff) : blue,
      brightness: brightness,
    );
    final dark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark
          ? const Color(0xff0e182b)
          : const Color(0xfff2f6ff),
      appBarTheme: AppBarTheme(
        backgroundColor: dark
            ? const Color(0xff0e182b)
            : const Color(0xfff2f6ff),
        surfaceTintColor: Colors.transparent,
        foregroundColor: dark ? Colors.white : navy,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: dark ? Colors.white : navy,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface.withValues(alpha: .78),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 15,
        ),
        prefixIconColor: scheme.onSurfaceVariant,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          minimumSize: const Size(0, 48),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          side: BorderSide(color: scheme.primary.withValues(alpha: .32)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => MaterialApp(
      title: 'Prakash Electronics',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: store.dark ? ThemeMode.dark : ThemeMode.light,
      home: ShopShell(store: store),
    ),
  );
}

class ShopShell extends StatefulWidget {
  const ShopShell({super.key, required this.store});
  final StoreState store;
  @override
  State<ShopShell> createState() => _ShopShellState();
}

class _ShopShellState extends State<ShopShell> {
  static const _tabs = [
    ('Home', Icons.home_outlined, Icons.home_rounded),
    ('Products', Icons.grid_view_outlined, Icons.grid_view_rounded),
    ('Services', Icons.handyman_outlined, Icons.handyman_rounded),
    ('Account', Icons.person_outline, Icons.person_rounded),
  ];
  int _tab = 0;
  int _searchRequest = 0;
  bool _hideFooter = false;
  String? _category;
  final Set<int> _opened = {0};

  void _select(int index, {String? category, bool resetCategory = false}) {
    setState(() {
      _tab = index;
      _opened.add(index);
      _hideFooter = false;
      if (resetCategory) _category = category;
    });
  }

  void _browse(String? category) =>
      _select(1, category: category, resetCategory: true);
  void _pulse() => openPulse(context, store: widget.store);

  Widget _page(int index) {
    if (!_opened.contains(index)) return const SizedBox.shrink();
    final Widget page = switch (index) {
      0 => CatalogFeed(
        store: widget.store,
        home: true,
        category: null,
        onBrowse: _browse,
        onSearch: () {
          _select(1);
          setState(() => _searchRequest++);
        },
      ),
      1 => CatalogFeed(
        store: widget.store,
        home: false,
        category: _category,
        onBrowse: _browse,
        searchRequest: _searchRequest,
      ),
      2 => ServicesPage(widget.store),
      _ => AccountPage(widget.store),
    };
    return NotificationListener<UserScrollNotification>(
      onNotification: (event) {
        if (index != _tab ||
            event.depth != 0 ||
            event.metrics.axis != Axis.vertical ||
            event.direction == ScrollDirection.idle)
          return false;
        final hide =
            event.direction == ScrollDirection.reverse &&
            event.metrics.pixels >= 0;
        if (hide != _hideFooter) setState(() => _hideFooter = hide);
        return false;
      },
      child: TickerMode(enabled: index == _tab, child: page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(0);
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: _tab == 0
              ? Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/logo.png',
                        width: 34,
                        height: 34,
                      ),
                    ),
                    const SizedBox(width: 9),
                    const Flexible(
                      child: Text(
                        'Prakash Electronics',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : Text(_tabs[_tab].$1),
          actions: [
            if (_tab == 3)
              IconButton(
                tooltip: 'Pulse AI',
                onPressed: _pulse,
                icon: const PulseOrbArt(size: 34),
              ),
            IconButton(
              tooltip: 'Cart',
              onPressed: () => showCart(context, widget.store),
              icon: Badge(
                isLabelVisible: widget.store.cartCount > 0,
                label: Text('${widget.store.cartCount}'),
                child: const Icon(Icons.shopping_bag_outlined),
              ),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: StoreBackdrop(
          child: Stack(
            children: [
              Positioned.fill(
                child: IndexedStack(
                  index: _tab,
                  children: List.generate(4, _page),
                ),
              ),
              if (_tab != 3)
                AnimatedPositioned(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  right: 17,
                  bottom: bottom + (_hideFooter ? 16 : 88),
                  child: PulseOrb(onTap: _pulse),
                ),
              Positioned(
                left: 14,
                right: 14,
                bottom: bottom + 12,
                child: AnimatedSlide(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  offset: _hideFooter
                      ? Offset(0, (bottom + 88) / 64)
                      : Offset.zero,
                  child: IgnorePointer(
                    ignoring: _hideFooter,
                    child: ExcludeSemantics(
                      excluding: _hideFooter,
                      child: Glass(
                        radius: 35,
                        floating: true,
                        child: SizedBox(
                          height: 64,
                          child: Row(
                            children: [
                              for (var i = 0; i < _tabs.length; i++)
                                Expanded(
                                  child: Semantics(
                                    selected: _tab == i,
                                    button: true,
                                    label: _tabs[i].$1,
                                    child: InkWell(
                                      onTap: () => _select(i),
                                      customBorder: const StadiumBorder(),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          AnimatedContainer(
                                            duration: duration,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 4,
                                            ),
                                            decoration: ShapeDecoration(
                                              shape: const StadiumBorder(),
                                              color: _tab == i
                                                  ? scheme.primaryContainer
                                                  : Colors.transparent,
                                            ),
                                            child: Icon(
                                              _tab == i
                                                  ? _tabs[i].$3
                                                  : _tabs[i].$2,
                                              size: 21,
                                              color: _tab == i
                                                  ? scheme.primary
                                                  : scheme.onSurfaceVariant,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _tabs[i].$1,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: _tab == i
                                                  ? scheme.primary
                                                  : scheme.onSurfaceVariant,
                                              fontWeight: _tab == i
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                            ),
                                          ),
                                        ],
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}
