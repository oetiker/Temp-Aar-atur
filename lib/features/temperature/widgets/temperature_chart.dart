import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:time_axis_ticks/time_axis_ticks.dart';

import '../../../core/constants/chart_constants.dart';
import '../../../core/utils/size_config.dart';
import '../../../core/utils/time_series.dart';
import '../../../l10n/app_localizations.dart';
import '../services/temperature_service.dart';
import 'chart_axis_builder.dart';
import 'chart_header.dart';
import 'temperature_chart_painter.dart';

/// One temperature series drawn by a [TemperatureChart].
class ChartSeries {
  /// Key of the series in [TemperatureService.data].
  final String dataKey;
  final String label;
  final Color color;

  const ChartSeries({required this.dataKey, required this.label, required this.color});
}

/// A time chart of one or more temperature series. Panning and zooming are
/// handled by the parent, which passes the window as [minTime]..[maxTime].
///
/// Each series is drawn as a line through the mean of every pixel column and,
/// where a column aggregates several readings, a translucent band from their
/// minimum to their maximum.
class TemperatureChart extends StatefulWidget {
  /// Distance from the widget's left edge to the plot area.
  static final double plotInsetLeft =
      ChartConstants.chartLeftMargin + ChartConstants.chartInsetLeft + TemperatureChartPainter.plotPadding.left;

  /// Distance from the plot area to the widget's right edge.
  static final double plotInsetRight =
      ChartConstants.chartRightMargin + ChartConstants.chartInsetRight + TemperatureChartPainter.plotPadding.right;

  final List<ChartSeries> series;
  final String unit;
  final TemperatureService temperatureService;
  final bool isLoading;
  final DateTime? minTime;
  final DateTime? maxTime;

  /// Shows the time of the latest reading in the header.
  final bool showTimestamp;

  /// Passed on to [ChartHeader.onShowCurrentWeek].
  final VoidCallback? onShowCurrentWeek;

  const TemperatureChart({
    super.key,
    required this.series,
    required this.unit,
    required this.temperatureService,
    this.isLoading = false,
    this.minTime,
    this.maxTime,
    this.showTimestamp = false,
    this.onShowCurrentWeek,
  }) : assert(series.length > 0);

  @override
  State<TemperatureChart> createState() => _TemperatureChartState();
}

class _TemperatureChartState extends State<TemperatureChart> with SingleTickerProviderStateMixin {
  static const _labelTextStyle = TextStyle(color: Colors.white, fontSize: ChartConstants.labelSize);

  late DateTime _minTime;
  late DateTime _maxTime;
  Timer? _dataCheckTimer;
  bool _lastBuildHadData = true;

  /// The value range drawn now, and the one it eases towards: the axis
  /// visibly zooms and shifts instead of jumping.
  ({double min, double max})? _shownRange;
  ({double min, double max}) _targetRange = (min: 0, max: 0);
  late final Ticker _rangeTicker = createTicker(_easeRange);
  Duration _lastRangeTick = Duration.zero;

  void _easeRange(Duration elapsed) {
    final shown = _shownRange;
    if (shown == null) return;
    final dt = (elapsed - _lastRangeTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastRangeTick = elapsed;
    final k = 1 - math.exp(-dt / ChartConstants.valueEaseSeconds);
    final target = _targetRange;
    final next = (min: shown.min + (target.min - shown.min) * k, max: shown.max + (target.max - shown.max) * k);
    final done = (target.min - next.min).abs() < ChartConstants.valueEaseDone &&
        (target.max - next.max).abs() < ChartConstants.valueEaseDone;
    if (done) _rangeTicker.stop();
    setState(() => _shownRange = done ? target : next);
  }

  /// Sets where the value axis goes; [snap] puts it there at once.
  ({double min, double max}) _rangeFor(({double min, double max}) target, {required bool snap}) {
    _targetRange = target;
    final shown = _shownRange;
    if (snap || shown == null) {
      _rangeTicker.stop();
      return _shownRange = target;
    }
    if (shown != target && !_rangeTicker.isActive) {
      _lastRangeTick = Duration.zero;
      _rangeTicker.start();
    }
    return shown;
  }

  final _measureLabel = TextPainterLabelMeasurer(style: _labelTextStyle);

  /// Laid-out axis labels, reused across frames.
  final Map<String, TextPainter> _labelPainters = {};

  TextPainter _labelPainter(String text) {
    final cached = _labelPainters[text];
    if (cached != null) return cached;
    if (_labelPainters.length >= 256) _disposeLabelPainters();
    return _labelPainters[text] = TextPainter(
      text: TextSpan(text: text, style: _labelTextStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void _disposeLabelPainters() {
    for (final p in _labelPainters.values) {
      p.dispose();
    }
    _labelPainters.clear();
  }

  String? _formatsLocale;
  TimeTickFormats? _formats;

  List<Map<String, dynamic>> _rawData(String key) => widget.temperatureService.data[key] ?? const [];

  @override
  void initState() {
    super.initState();
    final data = _rawData(widget.series.first.dataKey);
    _minTime = widget.minTime ?? (data.isEmpty ? DateTime.now() : data.first['t'] as DateTime);
    _maxTime = widget.maxTime ?? (data.isEmpty ? DateTime.now() : data.last['t'] as DateTime);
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
  final Map<String, ConsolidationCache> _consolidationCaches = {};

  /// The visible window of [key] reduced to at most one row per pixel column.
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
    final consolidation = _consolidationCaches.putIfAbsent(key, ConsolidationCache.new);
    final rows = rangeDownsample(rawData, _minTime, _maxTime, buckets, cache: consolidation);
    _caches[key] = _DownsampleCache(rawData, rawData.length, _minTime, _maxTime, buckets, rows);
    return rows;
  }

  @override
  void dispose() {
    _dataCheckTimer?.cancel();
    _rangeTicker.dispose();
    _disposeLabelPainters();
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

  /// Value range of [rows] inside the visible window, with some headroom
  /// and at least [ChartConstants.minValueSpan] high.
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
    final paddedMin = minVal - padding;
    final paddedMax = maxVal + padding;
    if (paddedMax - paddedMin >= ChartConstants.minValueSpan) return (min: paddedMin, max: paddedMax);
    // A flat stretch would blow small wiggles up to full height: show at
    // least the minimum span, with the data centred in it.
    final centre = (minVal + maxVal) / 2;
    return (min: centre - ChartConstants.minValueSpan / 2, max: centre + ChartConstants.minValueSpan / 2);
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
    final rowsPerSeries = [for (final s in widget.series) _visibleRows(s.dataKey, buckets)];
    final data = [for (final rows in rowsPerSeries) ...rows];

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
    // Jump straight to the first range, and to data arriving in an empty window.
    final range = _rangeFor(_valueRange(data), snap: !hasData || !hadData);
    final temperatureTicks = ChartAxisBuilder.generateTemperatureTicks(range.min, range.max);
    final majorTemperatureTicks = temperatureTicks['major']!;
    final minorTemperatureTicks = temperatureTicks['minor']!;

    // Titles in the series colour double as the legend.
    final titles = [for (final s in widget.series) (text: s.label, color: s.color)];
    final painted = [
      for (var i = 0; i < widget.series.length; i++) PaintedSeries(rowsPerSeries[i], widget.series[i].color),
    ];

    // One dark panel behind the title and the plot, for readability.
    return Container(
      margin: const EdgeInsets.fromLTRB(
        ChartConstants.chartLeftMargin,
        ChartConstants.chartTopMargin,
        ChartConstants.chartRightMargin,
        ChartConstants.chartBottomMargin,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: ChartConstants.backgroundAlpha),
        borderRadius: BorderRadius.circular(ChartConstants.borderRadius),
      ),
      child: Column(
        children: [
          ChartHeader(
            titles: titles,
            maxTime: _maxTime,
            showTimestamp: widget.showTimestamp,
            onShowCurrentWeek: widget.onShowCurrentWeek,
          ),
          Flexible(
            flex: 1,
            child: Stack(
              children: [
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
                          width: constraints.maxWidth - TemperatureChartPainter.plotPadding.horizontal,
                          measureLabel: _measureLabel.call,
                          formats: tickFormats,
                        );
                        return CustomPaint(
                          size: Size.infinite,
                          painter: TemperatureChartPainter(
                            series: painted,
                            minTime: _minTime,
                            maxTime: _maxTime,
                            minValue: range.min,
                            maxValue: range.max,
                            timeTicks: timeTicks,
                            majorValueTicks: majorTemperatureTicks,
                            minorValueTicks: minorTemperatureTicks,
                            formatValue: (v) => '${v.toStringAsFixed(1)}\u200A${widget.unit}',
                            labelPainter: _labelPainter,
                          ),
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
        ],
      ),
    );
  }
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
