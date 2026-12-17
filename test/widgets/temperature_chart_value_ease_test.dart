import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_chart.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_chart_painter.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

void main() {
  testWidgets('the value axis eases to a new range instead of jumping', (WidgetTester tester) async {
    // Cold until five days ago, warm since.
    final now = DateTime.now();
    final repository = MockTemperatureRepository()
      ..setMockData({
        'airTempFaehrweg': [
          for (var h = 24 * 20; h >= 0; h -= 2)
            {'t': now.subtract(Duration(hours: h)), 'v': h > 24 * 5 ? 5.0 + h % 3 : 25.0 + h % 3},
        ],
      });
    final service = TemperatureService(repository: repository);
    await tester.runAsync(() => service.load(now.subtract(const Duration(days: 20)), now));

    Future<void> show(DateTime min, DateTime max) => tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TemperatureChart(
                series: const [ChartSeries(dataKey: 'airTempFaehrweg', label: 'Air', color: Colors.blue)],
                unit: '°C',
                temperatureService: service,
                minTime: min,
                maxTime: max,
              ),
            ),
          ),
        );

    TemperatureChartPainter painter() => tester
        .widget<CustomPaint>(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is TemperatureChartPainter))
        .painter as TemperatureChartPainter;

    // The first window shows its range at once.
    await show(now.subtract(const Duration(days: 14)), now.subtract(const Duration(days: 7)));
    final cold = painter().minValue;
    expect(cold, lessThan(6));

    // Moving to the warm days: a frame later the axis is on its way, not there.
    await show(now.subtract(const Duration(days: 2)), now);
    await tester.pump(const Duration(milliseconds: 16));
    final moving = painter().minValue;
    expect(moving, greaterThan(cold));
    expect(moving, lessThan(20));

    // Half a second later it has arrived.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 16));
    expect(painter().minValue, greaterThan(23));
    await tester.pumpAndSettle();
  });
}
