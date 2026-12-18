import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' as intl;

import '../../../core/utils/size_config.dart';
import '../services/temperature_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/widgets/blur_shapes.dart';

/// Displays live temperature readings in overlaid circles for immediate visual recognition.
/// Uses semantic layouts optimized for one-handed mobile use with large touch targets.
class TemperatureCardsWidget extends StatelessWidget {
  final TemperatureService temperatureService;

  const TemperatureCardsWidget({super.key, required this.temperatureService});

  @override
  Widget build(BuildContext context) {
    debugPrint('[TemperatureCardsWidget] build called');
    return FutureBuilder<bool>(
      future: temperatureService.update(),
      builder: (context, snapshot) {
        SizeConfig().init(context);

        debugPrint(
          '[TemperatureCardsWidget] FutureBuilder state: ${snapshot.connectionState}',
        );
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasError) {
            debugPrint('[TemperatureCardsWidget] Error: ${snapshot.error}');
            return _buildErrorState(context, snapshot);
          }
          try {
            debugPrint('[TemperatureCardsWidget] Rendering temperature cards');
            return _buildTemperatureCards(context, temperatureService);
          } catch (e, stack) {
            debugPrint(
              '[TemperatureCardsWidget] Exception in _buildTemperatureCards: $e\n$stack',
            );
            return Center(
              child: Text(
                'Widget error: $e',
                style: const TextStyle(color: Colors.red, fontSize: 18),
              ),
            );
          }
        }

        if (snapshot.hasError) {
          debugPrint(
            '[TemperatureCardsWidget] Error (loading): ${snapshot.error}',
          );
          return _buildErrorState(context, snapshot);
        }

        debugPrint('[TemperatureCardsWidget] Loading state');
        return _buildLoadingState(context);
      },
    );
  }

  Widget _buildErrorState(BuildContext context, AsyncSnapshot<bool> snapshot) {
    return Center(
      child: Text(
        'Error loading temperature data:\n${snapshot.error}',
        style: const TextStyle(color: Colors.red, fontSize: 18),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildTemperatureCards(
    BuildContext context,
    TemperatureService temperatureService,
  ) {
    final data = temperatureService.data;
    final l10n = AppLocalizations.of(context)!;
    final now = DateTime.now();
    final water = _reading(
      l10n,
      temperatureService,
      TemperatureService.waterKey,
      'water',
      now,
    );
    final air = _reading(
      l10n,
      temperatureService,
      TemperatureService.airKey,
      'air',
      now,
    );
    final baseSize = min(SizeConfig.screenWidth, SizeConfig.screenHeight);
    final isHorizontal = SizeConfig.screenHeight < SizeConfig.screenWidth;

    return Stack(
      children: [
        // Water temperature circle (bottom left)
        Positioned(
          bottom: 30,
          left: 30,
          child: BlurShapes.circle(
            width: baseSize * (isHorizontal ? 0.6 : 0.8),
            text: '${water.value}\u200a°C',
            subtitle: l10n.waterTemperature,
            note: water.note,
            backgroundColor: const Color.fromRGBO(31, 123, 129, 0.502),
          ),
        ),

        // Air temperature circle (top right), after the water circle so it
        // is drawn on top where they overlap
        Positioned(
          top: 30,
          right: 30,
          child: Semantics(
            label: AppLocalizations.of(context)!
                .temperatureUpdate(water.spoken, air.spoken),
            child: BlurShapes.circle(
              width: baseSize / 2.3,
              text: '${air.value}\u200a°C',
              subtitle: l10n.airTemperature,
              note: air.note,
              // The air circle is the smaller one: its label needs a larger share.
              subtitleScale: 0.11,
              backgroundColor: const Color.fromRGBO(119, 170, 252, 0.5),
            ),
          ),
        ),

        // Battery info rectangle (bottom right)
        Positioned(
          bottom: 30,
          right: 30,
          child: Semantics(
            label: AppLocalizations.of(context)!
                .lastMeasurementAndBattery(_formatBatteryInfo(data)),
            child: BlurShapes.rectangle(
              text: _formatBatteryInfo(data),
              width: baseSize * 0.3,
              backgroundColor: const Color.fromRGBO(0, 0, 0, 0.3),
            ),
          ),
        ),
      ],
    );
  }

  /// What a circle shows for [key]: the value ('?' when there is no current
  /// reading), the "offline since" note if an older reading exists, and the
  /// phrase for the accessibility label. [kind] is `water` or `air`.
  ({String value, String? note, String spoken}) _reading(
    AppLocalizations l10n,
    TemperatureService service,
    String key,
    String kind,
    DateTime now,
  ) {
    final current = service.current(key, now);
    final value = current.value?.toStringAsFixed(1);
    if (value != null) {
      return (
        value: value,
        note: null,
        spoken: l10n.temperatureReading(kind, value),
      );
    }
    final lastGood = current.lastGood?.toLocal();
    if (lastGood == null) {
      return (value: '?', note: null, spoken: l10n.temperatureUnknown(kind));
    }
    final local = now.toLocal();
    final today =
        lastGood.year == local.year &&
        lastGood.month == local.month &&
        lastGood.day == local.day;
    final time = intl.DateFormat(today ? 'H:mm' : 'd.M. H:mm').format(lastGood);
    return (
      value: '?',
      note: l10n.offlineSince(time),
      spoken: l10n.temperatureOffline(kind, time),
    );
  }

  Widget _buildLoadingState(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }

  String _formatBatteryInfo(Map<String, List<Map<String, dynamic>>> data) {
    final batteryTime = data['batFaehrweg']?.last['t'] ?? DateTime.now();
    final batteryVoltage =
        data['batFaehrweg']?.last['v']?.toStringAsFixed(2) ?? '?';
    final formattedTime = intl.DateFormat("d.M.yyyy H:mm")
        .format(batteryTime.toLocal());
    return '$formattedTime / $batteryVoltage V';
  }
}
