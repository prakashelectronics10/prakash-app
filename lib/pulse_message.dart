import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'data.dart';
import 'ui.dart';

class PulseFormattedMessage extends StatefulWidget {
  const PulseFormattedMessage({
    super.key,
    required this.text,
    required this.dark,
    required this.onOpen,
    this.products = const [],
    this.visibleCharacters,
  });

  final String text;
  final bool dark;
  final List<Data> products;
  final int? visibleCharacters;
  final ValueChanged<String> onOpen;

  @override
  State<PulseFormattedMessage> createState() => _PulseFormattedMessageState();
}

class _PulseFormattedMessageState extends State<PulseFormattedMessage> {
  static final _rowPattern = RegExp(r'^(#{1,3}|[-*•]|[0-9]+[.)])\s+(.+)$');
  static final _separator = RegExp(r'^([-*_])(?:\s*\1){2,}$');
  static final _inline = RegExp(
    r'(\[([^\]\n]+)\]\(((?:https?://|/(?!/))[^\s)<>]+)\))'
    r'|((?:https?://|www\.)[^\s<>]+)'
    r'|(\*\*(.+?)\*\*|__(.+?)__)'
    r'|(`([^`]+)`)'
    r'|(\*([^*\n]+)\*|_([^_\n]+)_)'
    r'|((?:₹|Rs\.?|INR)[ \t]*\d+(?:,\d{2,3})*(?:\.\d{1,2})?(?:/-)?)'
    r'|(\d{1,3}(?:\.\d{1,2})?[ \t]*%[ \t]*(?:off|discount|ऑफ|(?:की[ \t]+)?छूट))',
    caseSensitive: false,
  );
  static final _productSeparator = RegExp(r'\s+[–—-]\s+|:\s+|\s+\|\s+');
  static final _parentheses = RegExp(r'\s*\([^()]*\)\s*$');
  static final _titleCharacters = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);
  final _routes = <String, TapGestureRecognizer>{};

  @override
  void dispose() {
    for (final tap in _routes.values) {
      tap.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(PulseFormattedMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      for (final tap in _routes.values) {
        tap.dispose();
      }
      _routes.clear();
    }
  }

  String _identity(String text) =>
      text.toLowerCase().replaceAll(_titleCharacters, ' ').trim();

  String _plain(String line) => line
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
      .replaceAll(RegExp(r'[\*`_]'), '');

  Set<String> _titleVariants(String text) {
    final title = _plain(text).trim();
    return {_identity(title), _identity(title.replaceFirst(_parentheses, ''))};
  }

  Data? _matchProduct(String line) {
    final variants = {
      ..._titleVariants(line),
      for (final separator in _productSeparator.allMatches(line))
        ..._titleVariants(line.substring(0, separator.start)),
    };
    final results = <String, Data>{};
    for (final item in widget.products) {
      final name = _identity(str(item['name'] ?? item['title']));
      if (name.isEmpty ||
          !variants.contains(name) ||
          str(item['imageUrl']).isEmpty)
        continue;
      results[name] = item;
    }
    return results.length == 1 ? results.values.single : null;
  }

  InlineSpan _chip(String text, {required bool discount}) {
    final dark = widget.dark;
    final foreground = discount
        ? dark
              ? const Color(0xffbfdbfe)
              : const Color(0xff1e40af)
        : dark
        ? const Color(0xffa7f3d0)
        : const Color(0xff065f46);
    final surface = discount
        ? dark
              ? const Color(0xff233a5d)
              : const Color(0xffeff6ff)
        : dark
        ? const Color(0xff133c37)
        : const Color(0xffe7fbf0);
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(discount ? 20 : 6),
          border: Border.all(color: foreground.withValues(alpha: .24)),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: foreground,
            fontSize: 13.2,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
      ),
    );
  }

  List<InlineSpan> _spans(
    String source,
    TextStyle style,
    int limit, {
    bool productTitle = false,
  }) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _inline.allMatches(source)) {
      if (match.start >= limit) break;
      if (cursor < match.start) {
        spans.add(
          TextSpan(text: source.substring(cursor, match.start), style: style),
        );
      }
      final complete = match.end <= limit;
      if (match[13] != null || match[14] != null) {
        if (complete) spans.add(_chip(match[0]!, discount: match[14] != null));
      } else if (match[1] != null || match[4] != null) {
        final label = match[2] ?? match[4]!;
        final url = match[3] ?? match[4]!;
        if (complete) {
          spans.add(
            TextSpan(
              text: label,
              style: style.copyWith(
                color: widget.dark
                    ? const Color(0xff93c5fd)
                    : const Color(0xff1e5f99),
                decoration: TextDecoration.underline,
              ),
              recognizer: _routes.putIfAbsent(
                url,
                () => TapGestureRecognizer()..onTap = () => widget.onOpen(url),
              ),
            ),
          );
        }
      } else {
        final content =
            match[6] ?? match[7] ?? match[9] ?? match[11] ?? match[12] ?? '';
        final emphasis = match[10] != null;
        final strong = match[5] != null;
        final code = match[8] != null;
        final inset = (match[0]!.length - content.length) ~/ 2;
        final available = (limit - match.start - inset).clamp(
          0,
          content.length,
        );
        final nextStyle = style.copyWith(
          fontWeight: strong || productTitle ? FontWeight.w700 : null,
          fontStyle: emphasis ? FontStyle.italic : null,
          fontFamily: code ? 'monospace' : null,
          backgroundColor: code
              ? (widget.dark
                    ? const Color(0xff263247)
                    : const Color(0xffe6edf6))
              : null,
        );
        if (available > 0 && content != source) {
          spans.addAll(
            _spans(content, nextStyle, available, productTitle: productTitle),
          );
        }
      }
      cursor = match.end;
    }
    if (cursor < limit)
      spans.add(TextSpan(text: source.substring(cursor, limit), style: style));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      color: widget.dark ? const Color(0xffeef7ff) : const Color(0xff122033),
      fontSize: 16.1,
      height: 1.66,
      letterSpacing: .05,
    );
    final rows = <Widget>[];
    var offset = 0;
    final source = widget.text
        .replaceAllMapped(
          RegExp(r'(\[[^\]\r\n]+\]\(https?://[^)\r\n]+)\r?\n\s*([^\s)]+\))'),
          (m) => '${m[1]}${m[2]}',
        )
        .replaceAll('\r\n', '\n');
    for (final raw in source.split('\n')) {
      if (widget.visibleCharacters != null &&
          offset >= widget.visibleCharacters!)
        break;
      final line = raw.trim();
      final marker = _rowPattern.firstMatch(line);
      final heading = marker?[1]?.startsWith('#') == true
          ? marker![1]!.length
          : null;
      final content = marker?[2] ?? line;
      final count = widget.visibleCharacters == null
          ? content.length
          : (widget.visibleCharacters! - offset - (raw.length - content.length))
                .clamp(0, content.length);
      offset += raw.length + 1;
      if (line.isEmpty) {
        rows.add(const SizedBox(height: 10));
        continue;
      }
      if (_separator.hasMatch(line)) {
        rows.add(const Divider(height: 22, thickness: 1));
        continue;
      }
      if (count == 0) continue;
      final product = _matchProduct(content);
      final image = str(product?['imageUrl']);
      final rowStyle = heading == null
          ? base
          : base.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: 20 - (heading - 1) * 1.8,
              height: 1.4,
            );
      final descriptionStart = product == null
          ? -1
          : _productSeparator
                    .allMatches(content)
                    .where(
                      (match) =>
                          _titleVariants(
                            content.substring(0, match.start),
                          ).contains(
                            _identity(str(product['name'] ?? product['title'])),
                          ),
                    )
                    .map((match) => match.start)
                    .lastOrNull ??
                -1;
      final titleStyle = product != null
          ? rowStyle.copyWith(fontWeight: FontWeight.w700)
          : rowStyle;
      final spans = descriptionStart > 0
          ? [
              ..._spans(
                content
                    .substring(0, descriptionStart)
                    .replaceAll('**', '')
                    .replaceAll('__', ''),
                titleStyle,
                count.clamp(
                  0,
                  content
                      .substring(0, descriptionStart)
                      .replaceAll('**', '')
                      .replaceAll('__', '')
                      .length,
                ),
                productTitle: true,
              ),
              if (count > descriptionStart)
                ..._spans(
                  content
                      .substring(descriptionStart)
                      .replaceAll('**', '')
                      .replaceAll('__', ''),
                  rowStyle.copyWith(fontWeight: FontWeight.w400),
                  (count - descriptionStart).clamp(
                    0,
                    content
                        .substring(descriptionStart)
                        .replaceAll('**', '')
                        .replaceAll('__', '')
                        .length,
                  ),
                ),
            ]
          : _spans(content, titleStyle, count, productTitle: product != null);
      final body = Text.rich(TextSpan(style: rowStyle, children: spans));
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: image.isNotEmpty ? 8 : 2),
          child: image.isEmpty && (marker == null || heading != null)
              ? body
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (image.isNotEmpty)
                      SizedBox(
                        width: 60,
                        height: 45,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: NetworkPicture(image, small: true),
                        ),
                      )
                    else
                      Text(
                        RegExp(r'^\d').hasMatch(marker![1]!) ? marker[1]! : '•',
                        style: rowStyle.copyWith(
                          fontWeight: FontWeight.w700,
                          color: widget.dark
                              ? const Color(0xff86d5c6)
                              : const Color(0xff237c64),
                        ),
                      ),
                    const SizedBox(width: 10),
                    Expanded(child: body),
                  ],
                ),
        ),
      );
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }
}
