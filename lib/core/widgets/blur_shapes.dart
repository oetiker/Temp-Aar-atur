import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Utility class for creating blurred shape widgets
class BlurShapes {
  /// Creates a circular blurred container with text; the subtitle's font
  /// size is [subtitleScale] times the circle's width. A non-null [note] is
  /// shown as a smaller line under the subtitle.
  static Widget circle({
    required String text,
    required String subtitle,
    Color? backgroundColor,
    required double width,
    double subtitleScale = 0.08,
    String? note,
  }) {
    return SizedBox(
      width: width,
      height: width,
      child: ClipOval(
        clipBehavior: Clip.antiAlias,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
          child: Container(
            color: backgroundColor,
            padding: EdgeInsets.all(width / 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Flexible: with a note the number gives up height first.
                Flexible(
                  child: SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: Text(
                        text,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.proportionalFigures()],
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontWeight: FontWeight.normal,
                    fontSize: width * subtitleScale,
                    color: Colors.white,
                  ),
                ),
                if (note != null)
                  Text(
                    note,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.normal,
                      fontSize: width * subtitleScale * 0.75,
                      color: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Creates a rectangular blurred container with text
  static Widget rectangle({
    required String text,
    Color? backgroundColor,
    required double width,
  }) {
    return SizedBox(
      width: width,
      child: ClipRect(
        clipBehavior: Clip.antiAlias,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
          child: Container(
            padding: EdgeInsets.symmetric(
              vertical: width / 22,
              horizontal: width / 12,
            ),
            color: backgroundColor,
            child: FittedBox(
              fit: BoxFit.fitWidth,
              child: Text(
                text,
                style: const TextStyle(
                  fontFeatures: [FontFeature.proportionalFigures()],
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
