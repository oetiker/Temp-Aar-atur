import 'dart:async';

import 'package:graphic/graphic.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:time_axis_ticks/time_axis_ticks.dart';

import '../../../core/constants/constants.dart';
import '../../../core/utils/size_config.dart';
import '../../../core/utils/time_series.dart';
import '../../../l10n/app_localizations.dart';
import '../services/temperature_service.dart';
import 'chart_axis_builder.dart';
import 'chart_header.dart';

/// One temperature series drawn by a [TemperatureChart].
class ChartSeries {
  /// Key of the series in [TemperatureService.data].
  final String dataKey;
  final String label;
  final Color color;

  const ChartSeries({required this.dataKey, required this.label, required this.color});
}

/// A pannable time chart of one or more temperature series.
///
/// Each series is drawn as a line through the mean of every pixel column and,
/// where a column aggregates several readings, a translucent band from their
/// minimum to their maximum.
class TemperatureChart extends StatefulWidget {
  final List<ChartSeries> series;
  final String unit;
  final TemperatureService temperatureService;
  final bool isLoading;
  final DateTime? minTime;
  final DateTime? maxTime;
  final StreamController<GestureEvent>? gestureStream;

  /// Shows the time of the latest reading in the header.
  final bool showTimestamp;

  /// Shown as a "today" button in the header when set.
  final VoidCallback? onToday;

  const TemperatureChart({
    super.key,
    required this.series,
    required this.unit,
    required this.temperatureService,
    this.isLoading = false,
    this.minTime,
    this.maxTime,
    this.gestureStream,
    this.showTimestamp = false,
    this.onToday,
  }) : assert(series.length > 0);

  @override
  State<TemperatureChart> createState() => _TemperatureChartState();
}

class _TemperatureChartState extends State<TemperatureChart> {
  /// Left plus right padding graphic puts around the plot area by default
  /// (`EdgeInsets.fromLTRB(40, 5, 10, 20)`).
  static const double _chartHorizontalPadding = 50;

  /// graphic draws axis labels unscaled unless told otherwise; the measurer
  /// must use the same scaler or the label spacing is computed wrongly.
  static const TextScaler _labelTextScaler = TextScaler.noScaling;

  static const _labelTextStyle = TextStyle(color: Colors.white, fontSize: AppConstants.chartLabelSize);

  static const double _bandAlpha = 0.35;

  late DateTime _minTime;
  late DateTime _maxTime;
  late StreamController<GestureEvent> _gestureStream;
  bool _ownsGestureStream = false;
  Timer? _dataCheckTimer;
  bool _lastBuildHadData = true;

  final _measureLabel = TextPainterLabelMeasurer(style: _labelTextStyle, textScaler: _labelTextScaler);

  String? _formatsLocale;
  TimeTickFormats? _formats;

  List<Map<String, dynamic>> _rawData(String key) => widget.temperatureService.data[key] ?? const [];

  @override
  void initState() {
    super.initState();
    final data = _rawData(widget.series.first.dataKey);
    _minTime = widget.minTime ?? (data.isEmpty ? DateTime.now() : data.first['t'] as DateTime);
    _maxTime = widget.maxTime ?? (data.isEmpty ? DateTime.now() : data.last['t'] as DateTime);
    if (widget.gestureStream != null) {
      _gestureStream = widget.gestureStream!;
    } else {
      _gestureStream = StreamController<GestureEvent>.broadcast();
      _ownsGestureStream = true;
    }
    _startDataCheckTimer();
  }

  /// While the window shows no data, poll for data arriving from the loader.
  void _startDataCheckTimer() {
    if (_lastBuildHadData) return;
    _dataCheckTimer?.cancel();
    _dataCheckTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted || _lastBuildHadData) {
        timer.cancel();
        return;
      }
      if (_hasDataForCurrentRange()) {
        timer.cancel();
        setState(() {});
      }
    });
  }

  void _stopDataCheckTimer() {
    _dataCheckTimer?.cancel();
    _dataCheckTimer = null;
  }

  bool _hasDataForCurrentRange() {
    for (final s in widget.series) {
      final rawData = _rawData(s.dataKey);
      final i = lowerBoundByTime(rawData, _minTime);
      if (i < rawData.length && !(rawData[i]['t'] as DateTime).isAfter(_maxTime)) return true;
    }
    return false;
  }

  // Cache for the downsampled series: build() also runs for reasons unrelated
  // to the data or the window (e.g. the parent rebuilding).
  final Map<String, _DownsampleCache> _caches = {};

  /// The visible window of [key] reduced to one row per pixel column, each row
  /// tagged with the series key under `'s'`.
  List<Map<String, dynamic>> _visibleRows(String key, int buckets) {
    final rawData = _rawData(key);
    final cache = _caches[key];
    if (cache != null &&
        identical(rawData, cache.source) &&
        rawData.length == cache.sourceLength &&
        _minTime == cache.min &&
        _maxTime == cache.max &&
        buckets == cache.buckets) {
      return cache.rows;
    }
    final rows = rangeDownsample(rawData, _minTime, _maxTime, buckets);
    for (final row in rows) {
      row['s'] = key;
    }
    _caches[key] = _DownsampleCache(rawData, rawData.length, _minTime, _maxTime, buckets, rows);
    return rows;
  }

  @override
  void dispose() {
    _dataCheckTimer?.cancel();
    if (_ownsGestureStream) {
      _gestureStream.close();
    }
    super.dispose();
  }

  TimeTickFormats _tickFormats(BuildContext context) {
    final locale = intl.Intl.canonicalizedLocale(Localizations.localeOf(context).toString());
    if (_formats == null || locale != _formatsLocale) {
      final l10n = AppLocalizations.of(context)!;
      _formatsLocale = locale;
      _formats = TimeTickFormats.intl(locale, (t) => l10n.chartCalendarWeek(isoWeekNumber(t)));
    }
    return _formats!;
  }

  /// Value range of [rows] inside the visible window, with some headroom.
  ({double min, double max}) _valueRange(List<Map<String, dynamic>> rows) {
    var minVal = double.infinity;
    var maxVal = double.negativeInfinity;
    for (final row in rows) {
      final t = row['t'] as DateTime;
      // Skip the neighbours just outside the window.
      if (t.isBefore(_minTime) || t.isAfter(_maxTime)) continue;
      final lo = row['lo'] as double;
      final hi = row['hi'] as double;
      if (lo < minVal) minVal = lo;
      if (hi > maxVal) maxVal = hi;
    }
    if (minVal == double.infinity) return (min: 0.0, max: 30.0);
    final padding = (maxVal - minVal) * 0.15;
    return (min: minVal - padding, max: maxVal + padding);
  }

  @override
  void didUpdateWidget(TemperatureChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newMinTime = widget.minTime ?? _minTime;
    final newMaxTime = widget.maxTime ?? _maxTime;
    // Data changes are picked up by the downsample cache on the next build.
    if (newMinTime != _minTime || newMaxTime != _maxTime) {
      setState(() {
        _minTime = newMinTime;
        _maxTime = newMaxTime;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    SizeConfig().init(context);
    // One bucket per logical pixel of screen width.
    final buckets = SizeConfig.screenWidth.ceil();
    final data = [for (final s in widget.series) ..._visibleRows(s.dataKey, buckets)];

    final hadData = _lastBuildHadData;
    final hasData = data.isNotEmpty;
    _lastBuildHadData = hasData;
    if (hadData != hasData) {
      if (hasData) {
        _stopDataCheckTimer();
      } else {
        _startDataCheckTimer();
      }
    }

    final tickFormats = _tickFormats(context);
    final range = _valueRange(data);
    final temperatureTicks = ChartAxisBuilder.generateTemperatureTicks(range.min, range.max);
    final majorTemperatureTicks = temperatureTicks['major']!;
    final minorTemperatureTicks = temperatureTicks['minor']!;

    // A lone series keeps the plain white title; several are told apart by colour.
    final multi = widget.series.length > 1;
    final titles = [
      for (final s in widget.series) (text: s.label, color: multi ? s.color : Colors.white),
    ];
    final seriesKeys = [for (final s in widget.series) s.dataKey];

    LinearScale valueScale({List<num>? ticks, String Function(num)? formatter}) =>
        LinearScale(min: range.min, max: range.max, ticks: ticks, formatter: formatter);

    num valueOf(dynamic row, String key) => (row[key] ?? double.nan) as num;

    // graphic maps a variable to colours only for two or more values.
    ColorEncode seriesColor(Color Function(ChartSeries) colorOf) => multi
        ? ColorEncode(variable: 'series', values: [for (final s in widget.series) colorOf(s)])
        : ColorEncode(value: colorOf(widget.series.single));

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(0, ChartConstants.titleTopSpacing, 0, 0),
          child: ChartHeader(
            titles: titles,
            maxTime: _maxTime,
            showTimestamp: widget.showTimestamp,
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
                  label: AppLocalizations.of(context)!.temperatureChart(titles.map((t) => t.text).join(', ')),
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
                              accessor: (dynamic row) => row['t'] as DateTime,
                              scale: TimeScale(
                                min: _minTime,
                                max: _maxTime,
                                ticks: timeTicks.major,
                                formatter: timeTicks.labelAt,
                              ),
                            ),
                            'minorTime': Variable(
                              accessor: (dynamic row) => row['t'] as DateTime,
                              scale: TimeScale(
                                min: _minTime,
                                max: _maxTime,
                                ticks: timeTicks.minor,
                                formatter: (t) => '',
                              ),
                            ),
                            'value': Variable(
                              accessor: (dynamic row) => valueOf(row, 'v'),
                              scale: valueScale(
                                ticks: majorTemperatureTicks,
                                formatter: (v) => '${v.toStringAsFixed(1)} ${widget.unit}',
                              ),
                            ),
                            // The band ends share the value scale so they line up with the axis.
                            'lo': Variable(accessor: (dynamic row) => valueOf(row, 'lo'), scale: valueScale()),
                            'hi': Variable(accessor: (dynamic row) => valueOf(row, 'hi'), scale: valueScale()),
                            'minorTemp': Variable(
                              accessor: (dynamic row) => valueOf(row, 'v'),
                              scale: valueScale(ticks: minorTemperatureTicks, formatter: (v) => ''),
                            ),
                            'series': Variable(
                              accessor: (dynamic row) => row['s'] as String,
                              scale: OrdinalScale(values: seriesKeys),
                            ),
                          },
                          // graphic cannot render marks without data, so a gap shows only axes and grid.
                          marks: data.isEmpty
                              ? []
                              : [
                                  // All bands first, so no band covers another series' line.
                                  AreaMark(
                                    shape: ShapeEncode(value: BasicAreaShape(smooth: false)),
                                    position: Varset('time') * (Varset('lo') + Varset('hi')) / Varset('series'),
                                    color: seriesColor((s) => s.color.withValues(alpha: _bandAlpha)),
                                  ),
                                  LineMark(
                                    shape: ShapeEncode(value: BasicLineShape(smooth: false)),
                                    size: SizeEncode(value: 1),
                                    position: Varset('time') * Varset('value') / Varset('series'),
                                    color: seriesColor((s) => s.color),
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
                              grid: _majorGrid,
                            ),
                            // Minor X-axis (time) - grid only, no labels
                            AxisGuide(
                              dim: Dim.x,
                              variable: 'minorTime',
                              line: PaintStyle(strokeColor: Colors.transparent),
                              tickLine: TickLine(style: PaintStyle(strokeColor: Colors.transparent), length: 0),
                              label: _noLabel,
                              grid: _minorGrid,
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
                                textStyle: _labelTextStyle,
                                textScaler: _labelTextScaler,
                                offset: const Offset(-10, 0),
                              ),
                              grid: _majorGrid,
                            ),
                            // Minor Y-axis (temperature) - grid only, no labels
                            AxisGuide(
                              dim: Dim.y,
                              variable: 'minorTemp',
                              line: PaintStyle(strokeColor: Colors.transparent),
                              tickLine: TickLine(style: PaintStyle(strokeColor: Colors.transparent), length: 0),
                              label: _noLabel,
                              grid: _minorGrid,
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

  static final _majorGrid = PaintStyle(
    strokeColor: Colors.white.withValues(alpha: ChartConstants.majorGridAlpha),
    strokeWidth: ChartConstants.majorGridWidth,
    dash: [1, 1],
  );

  static final _minorGrid = PaintStyle(
    strokeColor: Colors.white.withValues(alpha: ChartConstants.minorGridAlpha),
    strokeWidth: ChartConstants.minorGridWidth,
    dash: [1, 1],
  );

  static final _noLabel = LabelStyle(
    textStyle: const TextStyle(color: Colors.transparent, fontSize: 0),
    offset: Offset.zero,
  );
}

class _DownsampleCache {
  final List<Map<String, dynamic>> source;
  final int sourceLength;
  final DateTime min;
  final DateTime max;
  final int buckets;
  final List<Map<String, dynamic>> rows;

  _DownsampleCache(this.source, this.sourceLength, this.min, this.max, this.buckets, this.rows);
}
