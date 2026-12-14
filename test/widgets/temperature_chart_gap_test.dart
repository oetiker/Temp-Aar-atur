import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphic/graphic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_chart.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

void main() {
  testWidgets('chart stays pannable when the visible range falls into a data gap',
      (WidgetTester tester) async {
    // Data exists before and after the visible window, but not inside it.
    final gapStart = DateTime(2026, 11, 1);
    final gapEnd = DateTime(2026, 11, 20);
    final repository = MockTemperatureRepository()
      ..setMockData({
        'waterTempFaehrweg': [
          {'t': gapStart.subtract(const Duration(days: 2)), 'v': 8.0},
          {'t': gapStart, 'v': 8.2},
          {'t': gapEnd, 'v': 7.1},
          {'t': gapEnd.add(const Duration(days: 2)), 'v': 6.9},
        ],
      });

    final gestureStream = StreamController<GestureEvent>.broadcast();
    addTearDown(gestureStream.close);
    final gestures = <GestureEvent>[];
    gestureStream.stream.listen(gestures.add);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TemperatureChart(
            series: const [ChartSeries(dataKey: 'waterTempFaehrweg', label: 'Aare', color: Colors.blue)],
            unit: '°C',
            temperatureService: TemperatureService(repository: repository),
            minTime: DateTime(2026, 11, 8),
            maxTime: DateTime(2026, 11, 12),
            gestureStream: gestureStream,
          ),
        ),
      ),
    );
    await tester.pump();

    // The hint is shown, but the chart (and with it the gesture surface) is still there.
    expect(find.text('Keine Daten für den gewählten Zeitraum'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Chart), findsOneWidget);

    // Dragging across the hint must reach the chart's gesture stream.
    await tester.drag(
      find.text('Keine Daten für den gewählten Zeitraum'),
      const Offset(-120, 0),
    );
    // graphic emits gesture events from a zero-delay timer, so let fake time advance.
    await tester.pump(const Duration(milliseconds: 50));

    expect(gestures, isNotEmpty);
  });
}
