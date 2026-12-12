import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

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
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : placeholder(Icons.image_outlined),
      errorBuilder: (context, error, trace) =>
          placeholder(Icons.broken_image_outlined),
    );
  }
}

class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 30});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(dark ? 70 : 24),
            blurRadius: 24,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: (dark ? const Color(0xff162744) : Colors.white).withAlpha(
                219,
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: (dark ? const Color(0xff7198dc) : Colors.white)
                    .withAlpha(155),
              ),
            ),
            child: child,
          ),
        ),
      ),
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
            child: Lottie.asset(
              'assets/pulse-orb.json',
              animate: !MediaQuery.disableAnimationsOf(context),
              fit: BoxFit.cover,
              errorBuilder: (context, error, trace) =>
                  const Icon(Icons.auto_awesome_rounded, color: blue),
            ),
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
