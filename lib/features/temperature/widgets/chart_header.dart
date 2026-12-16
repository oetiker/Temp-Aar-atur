import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' as intl;
import '../../../core/constants/chart_constants.dart';
import '../../../l10n/app_localizations.dart';

class ChartHeader extends StatelessWidget {
  /// The chart's titles, each in the colour of its series.
  final List<({String text, Color color})> titles;
  final DateTime maxTime;
  final bool showTimestamp;

  /// Called by the icon after the timestamp. While the window reaches the
  /// present this is null and the icon is a dot instead.
  final VoidCallback? onShowCurrentWeek;

  const ChartHeader({
    super.key,
    required this.titles,
    required this.maxTime,
    this.showTimestamp = false,
    this.onShowCurrentWeek,
  });

  Widget _titles() => Wrap(
        spacing: 16,
        children: [
          for (final t in titles)
            Text(
              t.text,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: ChartConstants.titleSize,
                color: t.color,
              ),
            ),
        ],
      );

  /// A fixed slot after the timestamp, so the header keeps its height:
  /// a yellow dot while the window reaches the present, else an arrow.
  Widget _nowIndicator(BuildContext context) => SizedBox.square(
        dimension: ChartConstants.nowIndicatorSize,
        child: onShowCurrentWeek == null
            ? Semantics(
                label: AppLocalizations.of(context)!.chartShowsNow,
                child: Center(
                  child: Container(
                    width: ChartConstants.nowDotSize,
                    height: ChartConstants.nowDotSize,
                    decoration: const BoxDecoration(
                      color: ChartConstants.nowDotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              )
            : const Icon(Icons.last_page, size: ChartConstants.nowIndicatorSize, color: Colors.white),
      );

  /// Timestamp and indicator. Away from the present the whole block, out to
  /// the panel's top and right edges, jumps to the current week: the arrow
  /// alone would be a small target.
  Widget _timestampBlock(BuildContext context) {
    final block = Padding(
      padding: const EdgeInsets.only(
        left: ChartConstants.nowTapExtraLeft,
        top: ChartConstants.titleTopSpacing,
        right: ChartConstants.headerRightPadding,
        bottom: ChartConstants.titleBottomSpacing,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            intl.DateFormat('yyyy-MM-dd HH:mm').format(maxTime.toLocal()),
            style: const TextStyle(
              fontWeight: FontWeight.normal,
              fontSize: ChartConstants.timestampSize,
              color: Colors.white70,
            ),
          ),
          const SizedBox(width: ChartConstants.nowIndicatorGap),
          _nowIndicator(context),
        ],
      ),
    );
    final onTap = onShowCurrentWeek;
    if (onTap == null) return block;
    return Tooltip(
      message: AppLocalizations.of(context)!.showCurrentWeek,
      child: Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: block,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const titlePadding = EdgeInsets.only(
      left: ChartConstants.headerLeftPadding,
      top: ChartConstants.titleTopSpacing,
      bottom: ChartConstants.titleBottomSpacing,
    );
    if (!showTimestamp) {
      return Padding(
        padding: titlePadding.copyWith(right: ChartConstants.headerRightPadding),
        child: Align(alignment: Alignment.centerLeft, child: _titles()),
      );
    }
    // Stretched to the taller of titles and timestamp block, so the tap
    // area spans the full header height.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Padding(
            padding: titlePadding,
            child: Align(alignment: Alignment.centerLeft, child: _titles()),
          ),
          _timestampBlock(context),
        ],
      ),
    );
  }
}
