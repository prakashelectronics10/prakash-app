import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'data.dart';
import 'ratings.dart';
import 'ui.dart';

class PulsePalette {
  const PulsePalette(this.dark);
  final bool dark;
  Color get text => dark ? const Color(0xffeef7ff) : const Color(0xff122033);
  Color get muted => dark ? const Color(0xffa0adbf) : const Color(0xff596777);
  Color get line => dark ? const Color(0xff344153) : const Color(0xffd3dfe9);
  Color get soft => dark ? const Color(0xff273247) : const Color(0xffe3ebf3);
  Color get surface => dark ? const Color(0xff111827) : Colors.white;
  Color get top => dark ? const Color(0xff102032) : const Color(0xffeaf5fa);
  Color get accent => dark ? const Color(0xff77d8d0) : const Color(0xff087481);
  Color get bubble => dark ? const Color(0xff213a4b) : const Color(0xffdceef1);
  Color get page => dark ? const Color(0xff101828) : const Color(0xfff5f9fe);
}

class PulseBackdrop extends StatelessWidget {
  const PulseBackdrop({super.key, required this.colors, required this.child});
  final PulsePalette colors;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          colors.dark ? const Color(0xff0b1020) : const Color(0xffeef6ff),
          colors.page,
        ],
      ),
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-.77, -.88),
          radius: .74,
          colors: [
            const Color(0xff14b8a6).withValues(alpha: colors.dark ? .17 : .135),
            Colors.transparent,
          ],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(.9, -.78),
            radius: .66,
            colors: [
              const Color(0xff2563eb)
                  .withValues(alpha: colors.dark ? .17 : .12),
              Colors.transparent,
            ],
          ),
        ),
        child: child,
      ),
    ),
  );
}

class PulseAvatar extends StatelessWidget {
  const PulseAvatar({super.key, required this.colors, this.play = false});
  final PulsePalette colors;
  final bool play;
  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: colors.surface.withValues(alpha: .84),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: colors.line.withValues(alpha: .7)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: .08),
          blurRadius: 14,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: PulseOrbArt(size: 38, play: play),
  );
}

class PulseIcon extends StatelessWidget {
  const PulseIcon({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    required this.colors,
  });
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final PulsePalette colors;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      label: label,
      button: true,
      child: Material(
        color: colors.soft.withValues(alpha: .66),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 42,
            child: Center(
              child: IconTheme(
                data: IconThemeData(color: colors.text, size: 20),
                child: child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class PulseWelcome extends StatelessWidget {
  const PulseWelcome({super.key, required this.colors});
  final PulsePalette colors;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 520;
      final orbHeight = compact ? 252.0 : 306.0;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 724),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: orbHeight,
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: orbHeight,
                      width: orbHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(compact ? 22 : 36),
                        border: Border.all(
                          color: colors.line.withValues(alpha: .85),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: colors.dark
                              ? const [
                                  Color(0xff102a35),
                                  Color(0xff171d37),
                                  Color(0xff242144),
                                ]
                              : const [
                                  Color(0xffdff7f4),
                                  Color(0xffeff4ff),
                                  Color(0xffeae6fc),
                                ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      child: PulseOrbArt(size: orbHeight),
                    ),
                    if (!compact)
                      Positioned(
                        top: 27,
                        right: 3,
                        child: _badge(
                          const PulseOrbArt(size: 18, play: false),
                          'Shop & Repair Guide',
                        ),
                      ),
                    if (!compact)
                      Positioned(
                        bottom: 23,
                        left: 3,
                        child: _badge(
                          Icon(
                            Icons.handyman_outlined,
                            size: 16,
                            color: colors.accent,
                          ),
                          'Smart Suggestions',
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 19),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  color: colors.accent.withValues(alpha: .085),
                  border: Border.all(
                    color: colors.accent.withValues(alpha: .20),
                  ),
                ),
                child: Text(
                  'PRAKASH ELECTRONICS ASSISTANT',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 10.5,
                    letterSpacing: .62,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 9),
              Text(
                'Pulse AI',
                style: TextStyle(
                  fontSize: compact ? 40 : 52,
                  height: 1.08,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 11),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 470),
                child: Text(
                  'Pulse AI is your friendly commerce and repair assistant for products, wiring accessories, RGB lights, electrical parts, and service bookings.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: compact ? 14.2 : 15,
                    height: 1.55,
                    fontWeight: FontWeight.w600,
                    color: colors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _badge(Widget icon, String label) => Container(
    padding: const EdgeInsets.fromLTRB(9, 7, 11, 7),
    decoration: BoxDecoration(
      color: colors.surface.withValues(alpha: .94),
      border: Border.all(color: colors.line),
      borderRadius: BorderRadius.circular(24),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: .06),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.4,
            color: colors.text,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class PulseThinking extends StatefulWidget {
  const PulseThinking({super.key, required this.colors, required this.label});
  final PulsePalette colors;
  final String label;
  @override
  State<PulseThinking> createState() => _PulseThinkingState();
}

class _PulseThinkingState extends State<PulseThinking>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PulseAvatar(colors: widget.colors, play: true),
      const SizedBox(height: 10),
      Semantics(
        liveRegion: true,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 140),
          child: AnimatedBuilder(
            key: ValueKey(widget.label),
            animation: _motion,
            builder: (context, child) => ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) {
                final offset = -.9 + _motion.value * 3;
                return LinearGradient(
                  begin: Alignment(offset - .45, 0),
                  end: Alignment(offset + .45, 0),
                  colors: [
                    widget.colors.text,
                    widget.colors.accent,
                    widget.colors.text,
                  ],
                ).createShader(bounds);
              },
              child: child,
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                color: widget.colors.text,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class PulsePhoto extends StatelessWidget {
  const PulsePhoto({
    super.key,
    required this.bytes,
    required this.width,
    required this.height,
    required this.onOpen,
    this.onRemove,
    this.name = 'Image',
    this.radius = 13,
  });
  final Uint8List bytes;
  final double width;
  final double height;
  final double radius;
  final String name;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onOpen,
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                semanticLabel: name,
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                    .round(),
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            right: 4,
            top: 4,
            child: Material(
              color: Colors.black.withValues(alpha: .67),
              shape: const CircleBorder(),
              child: InkWell(
                onTap: onRemove,
                customBorder: const CircleBorder(),
                child: const Tooltip(
                  message: 'Remove attachment',
                  child: SizedBox.square(
                    dimension: 30,
                    child: Icon(Icons.close, color: Colors.white, size: 17),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class PulseWave extends StatelessWidget {
  const PulseWave({super.key, required this.samples, required this.color});
  final List<double> samples;
  final Color color;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Microphone waveform',
    child: SizedBox(
      height: 34,
      width: double.infinity,
      child: CustomPaint(painter: _WavePainter(samples, color)),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.samples, this.color);
  final List<double> samples;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final count = math.min(36, math.max(4, size.width ~/ 5));
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final index = samples.length - count + i;
      final level = index < 0 ? 0.0 : samples[index];
      final height = 3 + level.clamp(0, 1) * (size.height - 7);
      final x = (i + .5) * size.width / count;
      final center = size.height / 2;
      canvas.drawLine(
        Offset(x, center - height / 2),
        Offset(x, center + height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      samples != old.samples || color != old.color;
}

class PulseProductShelf extends StatelessWidget {
  const PulseProductShelf({
    super.key,
    required this.products,
    required this.colors,
    required this.onOpen,
    required this.onAdd,
  });
  final List<Data> products;
  final PulsePalette colors;
  final ValueChanged<Data> onOpen;
  final ValueChanged<Data> onAdd;

  static final _priceGrouping = RegExp(r'\B(?=(?:\d{2})*\d{3}(?:\.|$))');
  String _price(double amount) =>
      rupees(amount).replaceAll(_priceGrouping, ',');

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Suggested for you',
                style: TextStyle(
                  color: colors.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              '${products.length} available',
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final cardWidth = math.min(
            304.0,
            products.length == 1
                ? constraints.maxWidth - 10
                : constraints.maxWidth * .88,
          );
          final hasOffer = products.any((item) {
            final coupon = mapOf(item['publicCoupon']);
            return str(coupon['code']).isNotEmpty;
          });
          final detailsHeight =
              MediaQuery.textScalerOf(context).scale(hasOffer ? 122 : 103) + 66;
          final height = cardWidth * .66 + detailsHeight;
          return SizedBox(
            height: height,
            child: _ProductSnapTrack(
              key: ValueKey(cardWidth),
              fraction: ((cardWidth + 10) / constraints.maxWidth).clamp(
                .32,
                1.0,
              ),
              count: products.length,
              colors: colors,
              builder: (_, index) => Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _card(products[index], cardWidth),
              ),
            ),
          );
        },
      ),
    ],
  );

  Widget _card(Data product, double width) {
    final price = amount(product['price']);
    final coupon = mapOf(product['publicCoupon']);
    final offer = amount(product['effectivePrice'] ?? coupon['finalPrice']);
    final discounted = price != null && offer != null && offer < price
        ? offer
        : null;
    final variants = product['hasVariants'] == true;
    final caption = [
      str(product['category']),
      str(product['component']),
    ].where((s) => s.isNotEmpty).toSet().join(' · ');
    final status = str(product['status']);
    return Glass(
      dark: colors.dark,
      radius: 21,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => onOpen(product),
            child: SizedBox(
              height: width * .66,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: Colors.white,
                    child: NetworkPicture(
                      str(product['imageUrl']),
                      small: true,
                      fit: BoxFit.contain,
                    ),
                  ),
                  Positioned(
                    bottom: 8,
                    left: 9,
                    child: RatingBadge(mapOf(product['ratingSummary'])),
                  ),
                  if (status.isNotEmpty)
                    Positioned(
                      top: 9,
                      left: 9,
                      right: 9,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Glass(
                          radius: 18,
                          dark: colors.dark,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            child: Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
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
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (caption.isNotEmpty)
                    Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 12,
                        height: 1.25,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    str(product['name']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 16,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          price == null
                              ? 'View pricing'
                              : _price(discounted ?? price),
                          style: TextStyle(
                            fontSize: 18,
                            height: 1.2,
                            color: colors.text,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (discounted != null && price != null) ...[
                          const SizedBox(width: 7),
                          Text(
                            _price(price),
                            style: TextStyle(
                              color: colors.muted,
                              fontSize: 12,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (discounted != null && str(coupon['code']).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '${str(coupon['code'])} · Save ${_price(price! - discounted)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.accent,
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () => onOpen(product),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            backgroundColor: const Color(0xff086b69),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              variants ? 'Choose options' : 'View product',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!variants) ...[
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Add to cart',
                          onPressed: () => onAdd(product),
                          style: IconButton.styleFrom(
                            backgroundColor: colors.accent.withValues(
                              alpha: .11,
                            ),
                            foregroundColor: colors.accent,
                            minimumSize: const Size.square(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(
                            Icons.add_shopping_cart_rounded,
                            size: 20,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductSnapTrack extends StatefulWidget {
  const _ProductSnapTrack({
    super.key,
    required this.count,
    required this.fraction,
    required this.builder,
    required this.colors,
  });
  final int count;
  final double fraction;
  final IndexedWidgetBuilder builder;
  final PulsePalette colors;

  @override
  State<_ProductSnapTrack> createState() => _ProductSnapTrackState();
}

class _ProductSnapTrackState extends State<_ProductSnapTrack> {
  late final _pages = PageController(viewportFraction: widget.fraction);
  int _index = 0;
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _move(int step) => _pages.animateToPage(
    _index + step,
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PageView.builder(
        controller: _pages,
        padEnds: false,
        itemCount: widget.count,
        itemBuilder: widget.builder,
        onPageChanged: (index) => setState(() => _index = index),
      ),
      if (_index > 0)
        Positioned(
          left: 4,
          top: 78,
          child: _arrow('Previous suggestion', Icons.chevron_left, -1),
        ),
      if (_index + 1 < widget.count && widget.count * widget.fraction > 1)
        Positioned(
          right: 4,
          top: 78,
          child: _arrow('Next suggestion', Icons.chevron_right, 1),
        ),
    ],
  );

  Widget _arrow(String label, IconData icon, int step) => Material(
    color: widget.colors.surface.withValues(alpha: .95),
    elevation: 2,
    shape: CircleBorder(side: BorderSide(color: widget.colors.line)),
    child: IconButton(
      tooltip: label,
      onPressed: () => _move(step),
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      style: IconButton.styleFrom(side: BorderSide.none),
      padding: EdgeInsets.zero,
      icon: Icon(icon, color: widget.colors.text, size: 20),
    ),
  );
}
