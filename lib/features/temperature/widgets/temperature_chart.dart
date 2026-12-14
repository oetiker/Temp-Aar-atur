import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:graphic/graphic.dart';

import '../../../core/utils/time_series.dart';
import '../../../core/utils/size_config.dart';
import '../services/temperature_service.dart';
import '../../../core/constants/constants.dart';
import '../../../l10n/app_localizations.dart';

import 'package:intl/intl.dart' as intl;
import 'package:time_axis_ticks/time_axis_ticks.dart';

import 'chart_header.dart';
import 'chart_axis_builder.dart';

class TemperatureChart extends StatefulWidget {
  final String dataKey;
  final String title;
  final String unit;
  final Color color;
  final TemperatureService temperatureService;
  final bool isLoading;
  final DateTime? minTime;
  final DateTime? maxTime;
  final StreamController<GestureEvent>? gestureStream;

  /// Shown as a "today" button in the header when set.
  final VoidCallback? onToday;

  const TemperatureChart({
    super.key,
    required this.dataKey,
    required this.title,
    required this.unit,
    required this.color,
    required this.temperatureService,
    this.isLoading = false,
    this.minTime,
    this.maxTime,
    this.gestureStream,
    this.onToday,
  });

  @override
  State<TemperatureChart> createState() => _TemperatureChartState();
}

class _TemperatureChartState extends State<TemperatureChart> {
  late DateTime _minTime;
  late DateTime _maxTime;
  late StreamController<GestureEvent> _gestureStream;
  bool _ownsGestureStream = false;
  Timer? _dataCheckTimer;
  bool _lastBuildHadData = true;

  @override
  void initState() {
    super.initState();
    final data = widget.temperatureService.data[widget.dataKey];
    _minTime = widget.minTime ?? data?.first['t'] ?? DateTime.now();
    _maxTime = widget.maxTime ?? data?.last['t'] ?? DateTime.now();
    debugPrint(
      'TemperatureChart.initState [${widget.dataKey}]: ${_minTime.toIso8601String()} -> ${_maxTime.toIso8601String()}',
    );
    if (widget.gestureStream != null) {
      _gestureStream = widget.gestureStream!;
      _ownsGestureStream = false;
    } else {
      _gestureStream = StreamController<GestureEvent>.broadcast();
      _ownsGestureStream = true;
    }
    _gestureStream.stream.listen(_handleGesture);
    _startDataCheckTimer();
  }

  void _startDataCheckTimer() {
    // Only start timer when we're in "no data" state
    if (_lastBuildHadData) {
      debugPrint('TemperatureChart [${widget.dataKey}]: Skipping timer start - chart has data');
      return;
    }

    _dataCheckTimer?.cancel();
    debugPrint('TemperatureChart [${widget.dataKey}]: Starting data check timer (no data state)');
    _dataCheckTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted) {
        timer.cancel();
        debugPrint('TemperatureChart [${widget.dataKey}]: Timer cancelled - widget disposed');
        return;
      }

      // Only check if we're still in "no data" state
      if (_lastBuildHadData) {
        timer.cancel();
        debugPrint('TemperatureChart [${widget.dataKey}]: Timer cancelled - chart now has data');
        return;
      }

      // Check if data became available
      final hasDataNow = _hasDataForCurrentRange();
      if (hasDataNow) {
        debugPrint('TemperatureChart [${widget.dataKey}]: Timer detected data became available - forcing rebuild');
        timer.cancel();
        if (mounted) {
          setState(() {
            // Force rebuild to show newly available data
          });
        }
      }
    });
  }

  void _stopDataCheckTimer() {
    if (_dataCheckTimer != null) {
      debugPrint('TemperatureChart [${widget.dataKey}]: Stopping data check timer');
      _dataCheckTimer?.cancel();
      _dataCheckTimer = null;
    }
  }

  bool _hasDataForCurrentRange() {
    final rawData = widget.temperatureService.data[widget.dataKey] ?? [];
    final i = lowerBoundByTime(rawData, _minTime);
    return i < rawData.length && !(rawData[i]['t'] as DateTime).isAfter(_maxTime);
  }

  // Cache for the downsampled series: build() also runs for reasons unrelated
  // to the data or the window (e.g. the parent rebuilding).
  List<Map<String, dynamic>>? _cachedSource;
  int _cachedSourceLength = -1;
  DateTime? _cachedMin;
  DateTime? _cachedMax;
  int _cachedBuckets = -1;
  List<Map<String, dynamic>> _cachedPoints = const [];

  /// The visible window reduced to at most two points per pixel column.
  List<Map<String, dynamic>> _visiblePoints(List<Map<String, dynamic>> rawData, int buckets) {
    if (!identical(rawData, _cachedSource) ||
        rawData.length != _cachedSourceLength ||
        _minTime != _cachedMin ||
        _maxTime != _cachedMax ||
        buckets != _cachedBuckets) {
      _cachedSource = rawData;
      _cachedSourceLength = rawData.length;
      _cachedMin = _minTime;
      _cachedMax = _maxTime;
      _cachedBuckets = buckets;
      _cachedPoints = minMaxDownsample(rawData, _minTime, _maxTime, buckets);
    }
    return _cachedPoints;
  }

  @override
  void dispose() {
    _dataCheckTimer?.cancel();
    if (_ownsGestureStream) {
      _gestureStream.close();
    }
    super.dispose();
  }

  void _handleGesture(GestureEvent event) {
    // Implement pan/zoom logic as in the old DataChart if needed
  }

  /// Left plus right padding graphic puts around the plot area by default
  /// (`EdgeInsets.fromLTRB(40, 5, 10, 20)`).
  static const double _chartHorizontalPadding = 50;

  /// graphic draws axis labels unscaled unless told otherwise; the measurer
  /// must use the same scaler or the label spacing is computed wrongly.
  static const TextScaler _labelTextScaler = TextScaler.noScaling;

  static const _labelTextStyle = TextStyle(color: Colors.white, fontSize: AppConstants.chartLabelSize);

  final _measureLabel = TextPainterLabelMeasurer(style: _labelTextStyle, textScaler: _labelTextScaler);

  String? _formatsLocale;
  TimeTickFormats? _formats;

  TimeTickFormats _tickFormats(BuildContext context) {
    final locale = intl.Intl.canonicalizedLocale(Localizations.localeOf(context).toString());
    if (_formats == null || locale != _formatsLocale) {
      final l10n = AppLocalizations.of(context)!;
      _formatsLocale = locale;
      _formats = TimeTickFormats.intl(locale, (t) => l10n.chartCalendarWeek(isoWeekNumber(t)));
    }
    return _formats!;
  }

  /// Value range of [points] inside the visible window. The min/max
  /// downsampling keeps every extreme, so this equals the range of the raw data.
  Map<String, double> _getValueRange(List<Map<String, dynamic>> points) {
    double minVal = double.infinity;
    double maxVal = double.negativeInfinity;

    for (final point in points) {
      final pointTime = point['t'] as DateTime;
      // Skip the neighbours just outside the window.
      if (pointTime.isBefore(_minTime) || pointTime.isAfter(_maxTime)) continue;
      final value = point['v'] as double;
      if (value < minVal) minVal = value;
      if (value > maxVal) maxVal = value;
    }

    if (minVal != double.infinity && maxVal != double.negativeInfinity) {
      final padding = (maxVal - minVal) * 0.15;
      return {'min': minVal - padding, 'max': maxVal + padding};
    } else {
      return {'min': 0.0, 'max': 30.0};
    }
  }

  @override
  void didUpdateWidget(TemperatureChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newMinTime = widget.minTime ?? _minTime;
    final newMaxTime = widget.maxTime ?? _maxTime;

    // Check if time range changed
    bool timeRangeChanged = newMinTime != _minTime || newMaxTime != _maxTime;

    // More robust data change detection
    bool dataChanged = false;

    // Check if the service reference changed
    if (widget.temperatureService != oldWidget.temperatureService) {
      dataChanged = true;
    }

    // Check if data content changed (including new data in the same count)
    final currentData = widget.temperatureService.data[widget.dataKey];
    final oldData = oldWidget.temperatureService.data[widget.dataKey];

    if (currentData != oldData) {
      // Check if data count changed
      if ((currentData?.length ?? 0) != (oldData?.length ?? 0)) {
        dataChanged = true;
      }
      // Check if data content changed (different timestamps even with same count)
      else if (currentData != null && oldData != null && currentData.isNotEmpty && oldData.isNotEmpty) {
        final currentFirst = currentData.first['t'] as DateTime;
        final currentLast = currentData.last['t'] as DateTime;
        final oldFirst = oldData.first['t'] as DateTime;
        final oldLast = oldData.last['t'] as DateTime;

        if (currentFirst != oldFirst || currentLast != oldLast) {
          dataChanged = true;
        }
      }
    }

    if (timeRangeChanged || dataChanged) {
      if (timeRangeChanged) {
        debugPrint('TemperatureChart.didUpdateWidget [${widget.dataKey}]: time range changed');
        debugPrint('  Old: ${_minTime.toIso8601String()} -> ${_maxTime.toIso8601String()}');
        debugPrint('  New: ${newMinTime.toIso8601String()} -> ${newMaxTime.toIso8601String()}');
      }
      if (dataChanged) {
        debugPrint('TemperatureChart.didUpdateWidget [${widget.dataKey}]: data changed');
      }

      setState(() {
        _minTime = newMinTime;
        _maxTime = newMaxTime;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('TemperatureChart [${widget.dataKey}]: build() called');
    SizeConfig().init(context);
    final rawData = widget.temperatureService.data[widget.dataKey] ?? [];
    // One bucket per logical pixel of screen width; each keeps its min and max.
    final data = _visiblePoints(rawData, SizeConfig.screenWidth.ceil());

    // Track data state change for timer management
    final hadData = _lastBuildHadData;
    final hasData = data.isNotEmpty;
    _lastBuildHadData = hasData;

    // Log data state transitions
    if (hadData != hasData) {
      debugPrint('TemperatureChart [${widget.dataKey}]: Data state changed: $hadData -> $hasData');
      if (!hasData) {
        // Switched from "has data" to "no data" - start timer
        _startDataCheckTimer();
      } else {
        // Switched from "no data" to "has data" - stop timer
        _stopDataCheckTimer();
      }
    }

    // Even without data in the visible range (e.g. a gap in the sensor data) the
    // chart itself must stay on screen: it owns the gesture surface, so replacing
    // it would make it impossible to pan across the gap. The "no data" hint is
    // drawn as a non-interactive overlay instead.
    if (data.isEmpty) {
      debugPrint(
        'TemperatureChart [${widget.dataKey}]: no data for range ${_minTime.toIso8601String()} -> ${_maxTime.toIso8601String()}',
      );
    } else {
      debugPrint('TemperatureChart [${widget.dataKey}]: RENDERING chart with ${data.length} data points');
    }

    final tickFormats = _tickFormats(context);

    final valueRange = _getValueRange(data);
    final chartMinValue = valueRange['min']!;
    final chartMaxValue = valueRange['max']!;

    final temperatureTicks = ChartAxisBuilder.generateTemperatureTicks(chartMinValue, chartMaxValue);
    final majorTemperatureTicks = temperatureTicks['major']!;
    final minorTemperatureTicks = temperatureTicks['minor']!;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(0, ChartConstants.titleTopSpacing, 0, 0),
          child: ChartHeader(
            title: widget.title,
            maxTime: _maxTime,
            showTimestamp: widget.dataKey == 'airTempFaehrweg',
            onToday: widget.onToday,
          ),
        ),
        Flexible(
          flex: 1,
          child: Container(
            margin: const EdgeInsets.fromLTRB(
              ChartConstants.chartLeftMargin,
              ChartConstants.chartTopMargin,
              ChartConstants.chartRightMargin,
              ChartConstants.chartBottomMargin,
            ),
            child: Stack(
              children: [
                // Background panel for better grid visibility
                Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: ChartConstants.backgroundAlpha),
                    borderRadius: BorderRadius.circular(ChartConstants.borderRadius),
                  ),
                ),
                Semantics(
                  label: AppLocalizations.of(context)!.temperatureChart(widget.title),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      ChartConstants.chartInsetLeft,
                      ChartConstants.chartInsetTop,
                      ChartConstants.chartInsetRight,
                      ChartConstants.chartInsetBottom,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final timeTicks = computeTimeTicks(
                          // Ticks follow the calendar of the zone of min: local time.
                          min: _minTime.toLocal(),
                          max: _maxTime.toLocal(),
                          width: constraints.maxWidth - _chartHorizontalPadding,
                          measureLabel: _measureLabel.call,
                          formats: tickFormats,
                        );
                        return Chart(
                          data: data,
                          gestureStream: _gestureStream,
                          variables: {
                            'time': Variable(
                              accessor: (dynamic map) => (map['t'] ?? DateTime.now()) as DateTime,
                              scale: TimeScale(
                                min: _minTime,
                                max: _maxTime,
                                ticks: timeTicks.major,
                                formatter: timeTicks.labelAt,
                              ),
                            ),
                            'minorTime': Variable(
                              accessor: (dynamic map) => (map['t'] ?? DateTime.now()) as DateTime,
                              scale: TimeScale(
                                min: _minTime,
                                max: _maxTime,
                                ticks: timeTicks.minor,
                                formatter: (t) => "",
                              ),
                            ),
                            'value': Variable(
                              accessor: (dynamic map) => (map['v'] ?? double.nan) as num,
                              scale: LinearScale(
                                min: chartMinValue,
                                max: chartMaxValue,
                                formatter: (v) => '${v.toStringAsFixed(1)} ${widget.unit}',
                                ticks: majorTemperatureTicks,
                              ),
                            ),
                            'minorTemp': Variable(
                              accessor: (dynamic map) => (map['v'] ?? double.nan) as num,
                              scale: LinearScale(
                                min: chartMinValue,
                                max: chartMaxValue,
                                ticks: minorTemperatureTicks,
                                formatter: (v) => "",
                              ),
                            ),
                          },
                          // graphic cannot render marks without data, so a gap shows only axes and grid.
                          marks: data.isEmpty
                              ? []
                              : [
                                  AreaMark(
                                    shape: ShapeEncode(value: BasicAreaShape(smooth: false)),
                                    position: Varset('time') * Varset('value'),
                                    color: ColorEncode(value: widget.color.withValues(alpha: 140 / 255.0)),
                                  ),
                                  LineMark(
                                    shape: ShapeEncode(value: BasicLineShape(smooth: false)),
                                    size: SizeEncode(value: 1),
                                    position: Varset('time') * Varset('value'),
                                    color: ColorEncode(value: widget.color),
                                  ),
                                ],
                          axes: [
                            // Major X-axis (time) with labels and major grid
                            AxisGuide(
                              dim: Dim.x,
                              variable: 'time',
                              line: PaintStyle(strokeColor: Colors.white, strokeWidth: 1, dash: [1, 1]),
                              tickLine: TickLine(
                                style: PaintStyle(strokeColor: Colors.white, strokeWidth: 1),
                                length: 4,
                              ),
                              label: LabelStyle(
                                textStyle: _labelTextStyle,
                                textScaler: _labelTextScaler,
                                offset: const Offset(0, 10),
                              ),
                              grid: PaintStyle(
                                strokeColor: Colors.white.withValues(alpha: ChartConstants.majorGridAlpha),
                                strokeWidth: ChartConstants.majorGridWidth,
                                dash: [1, 1],
                              ),
                            ),
                            // Minor X-axis (time) - grid only, no labels
                            AxisGuide(
                              dim: Dim.x,
                              variable: 'minorTime',
                              line: PaintStyle(strokeColor: Colors.transparent),
                              tickLine: TickLine(style: PaintStyle(strokeColor: Colors.transparent), length: 0),
                              label: LabelStyle(
                                textStyle: const TextStyle(color: Colors.transparent, fontSize: 0),
                                offset: const Offset(0, 0),
                              ),
                              grid: PaintStyle(
                                strokeColor: Colors.white.withValues(alpha: ChartConstants.minorGridAlpha),
                                strokeWidth: ChartConstants.minorGridWidth,
                                dash: [1, 1],
                              ),
                            ),
                            // Major Y-axis (temperature) with labels and major grid
                            AxisGuide(
                              dim: Dim.y,
                              variable: 'value',
                              line: PaintStyle(strokeColor: Colors.white, strokeWidth: 1, dash: [1, 1]),
                              tickLine: TickLine(
                                style: PaintStyle(strokeColor: Colors.white, strokeWidth: 1),
                                length: 4,
                              ),
                              label: LabelStyle(
                                textStyle: const TextStyle(color: Colors.white, fontSize: AppConstants.chartLabelSize),
                                offset: const Offset(-10, 0),
                              ),
                              grid: PaintStyle(
                                strokeColor: Colors.white.withValues(alpha: ChartConstants.majorGridAlpha),
                                strokeWidth: ChartConstants.majorGridWidth,
                                dash: [1, 1],
                              ),
                            ),
                            // Minor Y-axis (temperature) - grid only, no labels
                            AxisGuide(
                              dim: Dim.y,
                              variable: 'minorTemp',
                              line: PaintStyle(strokeColor: Colors.transparent),
                              tickLine: TickLine(style: PaintStyle(strokeColor: Colors.transparent), length: 0),
                              label: LabelStyle(
                                textStyle: const TextStyle(color: Colors.transparent, fontSize: 0),
                                offset: const Offset(0, 0),
                              ),
                              grid: PaintStyle(
                                strokeColor: Colors.white.withValues(alpha: ChartConstants.minorGridAlpha),
                                strokeWidth: ChartConstants.minorGridWidth,
                                dash: [1, 1],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (data.isEmpty && !widget.isLoading)
                  IgnorePointer(
                    child: Center(
                      child: Text(
                        AppLocalizations.of(context)!.noDataForPeriod,
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ),
                  ),
                if (widget.isLoading)
                  Container(
                    color: Colors.black26,
                    child: const Center(
                      child: CircularProgressIndicator(
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
