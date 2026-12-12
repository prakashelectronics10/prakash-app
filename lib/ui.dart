import 'dart:ui';

import 'package:flutter/material.dart';

import 'data.dart';

const blue = Color(0xff155bd7);
const navy = Color(0xff10244a);

class NetworkPicture extends StatelessWidget {
  const NetworkPicture(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.small = false,
  });
  final String url;
  final BoxFit fit;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final src = pictureUrl(url, small: small);
    Widget placeholder(IconData icon) => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          icon,
          color: Theme.of(context).colorScheme.primary.withAlpha(100),
        ),
      ),
    );
    if (src.isEmpty) return placeholder(Icons.image_outlined);
    return Image.network(
      src,
      width: double.infinity,
      height: double.infinity,
      fit: fit,
      frameBuilder: (context, child, frame, synchronous) =>
          synchronous || frame != null ? child : const Skeleton(radius: 0),
      errorBuilder: (context, error, trace) =>
          placeholder(Icons.broken_image_outlined),
    );
  }
}

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 30,
    this.floating = false,
  });
  final Widget child;
  final double radius;
  final bool floating;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: (dark ? Colors.black : navy).withAlpha(dark ? 70 : 24),
            blurRadius: 24,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: floating ? 22 : 18,
            sigmaY: floating ? 22 : 18,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: floating
                  ? null
                  : (dark ? const Color(0xff162744) : Colors.white).withAlpha(
                      219,
                    ),
              gradient: floating
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: dark
                          ? const [Color(0xc32a3e5d), Color(0xbb121f36)]
                          : const [Color(0xeaffffff), Color(0xabdceaff)],
                    )
                  : null,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: (dark ? const Color(0xff7198dc) : Colors.white)
                    .withAlpha(floating ? 218 : 155),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = 12});
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Shimmer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: SizedBox(width: width, height: height),
      ),
    );
  }
}

class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.highlight});
  final Widget child;
  final Color? highlight;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.highlight == null ? 1450 : 3000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final highlight =
        widget.highlight ??
        Theme.of(context).colorScheme.surface.withValues(alpha: .67);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) {
          final progress = (_controller.value * 1.75 - .35).clamp(-.35, 1.4);
          return LinearGradient(
            begin: Alignment(-2 + progress * 2, -.55),
            end: Alignment(-.65 + progress * 2, .55),
            colors: [
              highlight.withValues(alpha: 0),
              highlight,
              highlight.withValues(alpha: 0),
            ],
            stops: const [0, .5, 1],
          ).createShader(bounds);
        },
        child: child,
      ),
    );
  }
}

class ContentSkeleton extends StatelessWidget {
  const ContentSkeleton({super.key, this.rows = 3});
  final int rows;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Skeleton(
                width: i.isEven ? double.infinity : 170,
                height: i == 0 ? 23 : 14,
                radius: 7,
              ),
            ),
        ],
      ),
    ),
  );
}

class PulseOrbArt extends StatelessWidget {
  const PulseOrbArt({super.key, required this.size, this.play = true});
  final double size;
  final bool play;

  @override
  Widget build(BuildContext context) {
    final animated =
        play &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.of(context);
    return Image.asset(
      animated ? 'assets/pulse-orb-motion.webp' : 'assets/pulse-orb-still.webp',
      width: size,
      height: size,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      excludeFromSemantics: true,
    );
  }
}

class PulseOrb extends StatelessWidget {
  const PulseOrb({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Open Pulse AI',
    child: Tooltip(
      message: 'Pulse AI',
      child: Glass(
        radius: 28,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            width: 56,
            height: 56,
            child: const PulseOrbArt(size: 56),
          ),
        ),
      ),
    ),
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 19, 12, 9),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_outlined,
            color: Theme.of(context).colorScheme.primary,
            size: 30,
          ),
          const SizedBox(height: 12),
          Text(
            error is ApiError
                ? error.toString()
                : 'Could not load this content.',
            textAlign: TextAlign.center,
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

void notify(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Route<T> nativeRoute<T>(Widget child) => PageRouteBuilder<T>(
  pageBuilder: (_, _, _) => child,
  transitionDuration: const Duration(milliseconds: 240),
  reverseTransitionDuration: const Duration(milliseconds: 180),
  transitionsBuilder: (context, animation, _, page) {
    if (MediaQuery.disableAnimationsOf(context)) return page;
    final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(.025, 0),
          end: Offset.zero,
        ).animate(progress),
        child: page,
      ),
    );
  },
);

String errorText(Object error) => error is ApiError
    ? error.message
    : 'Something went wrong. Please try again.';

class FormNotice extends StatelessWidget {
  const FormNotice(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

class ButtonProgress extends StatelessWidget {
  const ButtonProgress({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

class ShopContent extends StatelessWidget {
  const ShopContent({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
        children: children,
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title, required this.icon});
  final String title;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 14),
    child: Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}
