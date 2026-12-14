import 'package:flutter/painting.dart';

/// Measures label widths with a [TextPainter] and caches the results.
///
/// An instance can be passed wherever a `LabelMeasurer` is expected. Create a
/// new one when the style, text scaler or text direction changes.
class TextPainterLabelMeasurer {
  final TextStyle style;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final int maxCacheSize;

  final Map<String, double> _cache = {};

  TextPainterLabelMeasurer({
    required this.style,
    this.textScaler = TextScaler.noScaling,
    this.textDirection = TextDirection.ltr,
    this.maxCacheSize = 512,
  });

  /// The width of [text] in logical pixels.
  double call(String text) {
    final cached = _cache[text];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    if (_cache.length >= maxCacheSize) _cache.clear();
    _cache[text] = width;
    return width;
  }
}
