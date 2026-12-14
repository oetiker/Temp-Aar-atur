import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' as intl;
import '../../../core/constants/chart_constants.dart';
import '../../../l10n/app_localizations.dart';

class ChartHeader extends StatelessWidget {
  final String title;
  final DateTime maxTime;
  final bool showTimestamp;

  /// When set, a "today" button is shown next to the timestamp.
  final VoidCallback? onToday;

  const ChartHeader({
    super.key,
    required this.title,
    required this.maxTime,
    this.showTimestamp = false,
    this.onToday,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: ChartConstants.headerLeftPadding,
        right: ChartConstants.headerRightPadding,
        bottom: ChartConstants.titleBottomSpacing,
      ),
      child: showTimestamp 
        ? Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: ChartConstants.titleSize,
                  color: Colors.white,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onToday != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: OutlinedButton.icon(
                        onPressed: onToday,
                        icon: const Icon(Icons.today, size: 16),
                        label: Text(AppLocalizations.of(context)!.jumpToToday),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    ),
                  Text(
                    intl.DateFormat('yyyy-MM-dd HH:mm').format(maxTime.toLocal()),
                    style: const TextStyle(
                      fontWeight: FontWeight.normal,
                      fontSize: ChartConstants.timestampSize,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ],
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: ChartConstants.titleSize,
                color: Colors.white,
              ),
            ),
          ),
    );
  }
}
