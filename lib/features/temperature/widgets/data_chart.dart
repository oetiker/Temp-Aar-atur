import 'dart:async';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../services/temperature_service.dart';
import '../services/temperature_repository_impl.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/constants/chart_constants.dart';
import 'temperature_chart.dart';
import 'chart_gesture_handler.dart';

class DataChart extends StatefulWidget {
  final TemperatureService? temperatureService;

  const DataChart({super.key, this.temperatureService});

  @override
  State<DataChart> createState() => _DataChartState();
}

class _DataChartState extends State<DataChart> {
  late TemperatureService _tempService;
  bool _loading = true;
  late DateTime _minTime;
  late DateTime _maxTime;
  final Duration _window = const Duration(days: 7);
  late ChartGestureHandler _gestureHandler;

  @override
  void initState() {
    super.initState();
    _tempService = widget.temperatureService ?? TemperatureService();
    final now = DateTime.now();
    _maxTime = now;
    _minTime = now.subtract(_window);
    _gestureHandler = ChartGestureHandler(
      onTimeRangeChanged: _onTimeRangeChanged,
    );
    
    // Set up callback to receive notifications when data chunks arrive
    TemperatureRepositoryImpl.setDataUpdatedCallback(_onDataChunkReceived);
    
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
    });
    await _tempService.load(_minTime, _maxTime);
    if (mounted) {
      setState(() {
        _loading = false;
      });
    }
  }

  void _onTimeRangeChanged(DateTime newMin, DateTime newMax) {
    // Check if the time range is essentially the same (within 1 second tolerance)
    if (_timeRangesEqual(newMin, newMax, _minTime, _maxTime)) {
      return;
    }

    setState(() {
      _minTime = newMin;
      _maxTime = newMax;
    });

    // Request the view plus half a view on each side. This is cheap to call on
    // every frame: the repository loads fixed blocks, each at most once, and
    // serves the most recently requested view first. Each arriving block
    // triggers a redraw through the data-updated callback.
    final margin = newMax.difference(newMin) ~/ 2;
    _tempService.load(newMin.subtract(margin), newMax.add(margin));
  }

  bool _timeRangesEqual(DateTime newMin, DateTime newMax, DateTime currentMin, DateTime currentMax) {
    const tolerance = Duration(seconds: 1);
    return (newMin.difference(currentMin).abs() < tolerance) &&
           (newMax.difference(currentMax).abs() < tolerance);
  }

  /// True when the visible window ends noticeably before the present.
  bool get _isAwayFromNow {
    final span = _maxTime.difference(_minTime);
    final tolerance = Duration(
      milliseconds: max(const Duration(minutes: 5).inMilliseconds, span.inMilliseconds ~/ 50),
    );
    return DateTime.now().difference(_maxTime) > tolerance;
  }

  /// Moves the window back to the present, keeping the current zoom level.
  void _jumpToNow() {
    final span = _maxTime.difference(_minTime);
    final now = DateTime.now();
    _onTimeRangeChanged(now.subtract(span), now);
  }

  void _onDataChunkReceived() {
    if (mounted) {
        debugPrint('DataChart: Received data chunk notification - triggering chart update');
      setState(() {
        // Trigger chart rebuild when individual data chunks arrive
      });
    }
  }

  @override
  void dispose() {
    // Clear the callback when widget is disposed
    TemperatureRepositoryImpl.clearDataUpdatedCallback();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final l10n = AppLocalizations.of(context)!;
    final air = ChartSeries(
      dataKey: 'airTempFaehrweg',
      label: l10n.airTemperature.split(' ').first,
      color: ChartConstants.airColor,
    );
    final water = ChartSeries(
      dataKey: 'waterTempFaehrweg',
      label: l10n.waterTemperature.split(' ').first,
      color: ChartConstants.waterColor,
    );

    Widget chart(List<ChartSeries> series, {bool withHeaderControls = false}) => TemperatureChart(
          series: series,
          unit: '°C',
          temperatureService: _tempService,
          minTime: _minTime,
          maxTime: _maxTime,
          showTimestamp: withHeaderControls,
          onToday: withHeaderControls && _isAwayFromNow ? _jumpToNow : null,
        );

    // One gesture surface for the whole area: both charts always show the same window.
    return LayoutBuilder(
      builder: (context, constraints) {
        final plotLeft = TemperatureChart.plotInsetLeft;
        final plotWidth = constraints.maxWidth - plotLeft - TemperatureChart.plotInsetRight;
        // Wider than high: one chart with both series is easier to compare.
        final charts = constraints.maxWidth > constraints.maxHeight
            ? chart([air, water], withHeaderControls: true)
            : Column(
                children: [
                  Flexible(flex: 1, child: chart([air], withHeaderControls: true)),
                  Flexible(flex: 1, child: chart([water])),
                ],
              );
        return Listener(
          onPointerDown: _gestureHandler.handlePointerEvent,
          onPointerMove: _gestureHandler.handlePointerEvent,
          onPointerUp: _gestureHandler.handlePointerEvent,
          onPointerCancel: _gestureHandler.handlePointerEvent,
          onPointerSignal: (event) => _gestureHandler.handlePointerSignal(event, _minTime, _maxTime),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: _gestureHandler.handleScaleStart,
            onScaleUpdate: (details) => _gestureHandler.handleScaleUpdate(
              details,
              _minTime,
              _maxTime,
              MediaQuery.sizeOf(context),
              plotLeft: plotLeft,
              plotWidth: plotWidth,
            ),
            child: charts,
          ),
        );
      },
    );
  }
}
