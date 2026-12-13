import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'data.dart';

class RatingBadge extends StatelessWidget {
  const RatingBadge(this.summary, {super.key});
  final Data summary;
  @override
  Widget build(BuildContext context) {
    final rating = amount(summary['average']);
    final count = amount(summary['total'])?.toInt();
    if (rating == null ||
        !rating.isFinite ||
        rating < 1 ||
        rating > 5 ||
        count == 0) {
      return const SizedBox.shrink();
    }
    final value = rating.toStringAsFixed(1);
    return Semantics(
      label: '$value out of 5${count == null ? '' : ' from $count ratings'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xff258452),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star_rounded, color: Colors.white, size: 14),
            const SizedBox(width: 4),
            Text(
              count == null ? value : '$value · $count',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RatingStars extends StatelessWidget {
  const RatingStars(this.value, {super.key});
  final double value;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${value.toStringAsFixed(1)} out of 5 stars',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        for (var i = 0; i < 5; i++)
          CustomPaint(
            size: const Size.square(16),
            painter: _StarPainter((value - i).clamp(0.0, 1.0)),
          ),
      ],
    ),
  );
}

// Use a single outline for the empty and filled parts of fractional ratings.
class _StarPainter extends CustomPainter {
  const _StarPainter(
    this.fill, {
    this.burst = 0,
    this.muted = const Color(0xff9aaac0),
  });
  final double fill;
  final double burst;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * .46;
    final path = Path();
    for (int i = 0; i < 10; i++) {
      final point =
          center +
          Offset.fromDirection(
            i * math.pi / 5 - math.pi / 2,
            radius * (i.isEven ? 1 : .54),
          );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = size.width / 12
      ..color = muted;
    canvas.drawPath(path, stroke);
    if (fill > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width * fill, size.height));
      canvas.drawPath(path, Paint()..color = const Color(0xffffc34d));
      canvas.drawPath(path, stroke..color = const Color(0xffa95309));
      canvas.restore();
    }
    if (burst > 0 && burst < 1) {
      final spark = Paint()
        ..color = const Color(0xffdb830a).withValues(alpha: 1 - burst)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6;
      for (int i = 0; i < 8; i++) {
        final dir = Offset.fromDirection(i * math.pi / 4);
        canvas.drawLine(
          center + dir * (10 + burst * 20),
          center + dir * (14 + burst * 20),
          spark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_StarPainter old) =>
      old.fill != fill || old.burst != burst || old.muted != muted;
}

class StarRate extends StatefulWidget {
  const StarRate({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int>? onChanged;

  @override
  State<StarRate> createState() => _StarRateState();
}

class _StarRateState extends State<StarRate>
    with SingleTickerProviderStateMixin {
  static const _words = [
    'Tap a star to rate',
    'Not for me',
    'It was fine',
    'Good',
    'Really good',
    'Loved it',
  ];
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 690),
    value: 1,
  );

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  Widget _button(BuildContext context, int index) {
    final filled = index <= widget.value;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final label = 'Rate $index ${index == 1 ? 'star' : 'stars'}';
    return Flexible(
      child: Semantics(
        selected: index == widget.value,
        child: Tooltip(
          message: label,
          child: Material(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: filled
                    ? const Color(0xffe7be76)
                    : dark
                    ? const Color(0xff46607c)
                    : const Color(0xffd5e0ec),
              ),
            ),
            color: filled
                ? const Color(0xfffff8e9)
                : dark
                ? const Color(0xff1b2a41)
                : Colors.white,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onChanged == null
                  ? null
                  : () {
                      if (!reduced) _beat.forward(from: 0);
                      widget.onChanged!(index);
                    },
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: AnimatedBuilder(
                    animation: _beat,
                    builder: (_, _) {
                      final ms = _beat.value * 690 - (index - 1) * 65;
                      final t = filled && !reduced
                          ? (ms / 390).clamp(0.0, 1.0)
                          : 1.0;
                      final pop = math.sin(t * math.pi);
                      return Transform.rotate(
                        angle: -.14 * pop,
                        child: Transform.scale(
                          scale: 1 + .24 * pop,
                          child: CustomPaint(
                            size: const Size.square(24),
                            painter: _StarPainter(
                              filled ? 1 : 0,
                              muted: dark
                                  ? const Color(0xffb5c9df)
                                  : const Color(0xff65758c),
                              burst: index == 5 && filled && !reduced
                                  ? (ms / 430).clamp(0.0, 1.0)
                                  : 0,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 5,
        children: [for (var i = 1; i <= 5; i++) _button(context, i)],
      ),
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        child: Text(
          _words[widget.value],
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ],
  );
}
