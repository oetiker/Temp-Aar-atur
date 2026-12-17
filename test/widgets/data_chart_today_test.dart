import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/chart_header.dart';
import 'package:temp_aar_ature/features/temperature/widgets/data_chart.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_chart.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

void main() {
  testWidgets('header icon shows "now"; away from now it jumps back to the current week',
      (WidgetTester tester) async {
    final now = DateTime.now();
    final repository = MockTemperatureRepository()
      ..setMockData({
        for (final key in ['airTempFaehrweg', 'waterTempFaehrweg'])
          key: [
            for (var h = 24 * 30; h >= 0; h -= 6)
              {'t': now.subtract(Duration(hours: h)), 'v': 10.0 + h % 5},
          ],
      });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DataChart(temperatureService: TemperatureService(repository: repository)),
        ),
      ),
    );
    await tester.pump();

    final jump = find.byTooltip('Aktuelle Woche zeigen');
    final live = find.bySemanticsLabel('Diagramm zeigt die neusten Daten');
    final header = find.byType(ChartHeader).first;
    TemperatureChart topChart() => tester.widget<TemperatureChart>(find.byType(TemperatureChart).first);

    // Initially the chart shows the present: the live dot, no jump icon.
    expect(live, findsOneWidget);
    expect(jump, findsNothing);
    final headerHeight = tester.getSize(header).height;

    // Zoom out (drag up), then drag right to move back in time.
    await tester.drag(find.byType(TemperatureChart).first, const Offset(0, -150));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.drag(find.byType(TemperatureChart).first, const Offset(200, 0));
    await tester.pump(const Duration(milliseconds: 500));

    expect(jump, findsOneWidget);
    expect(live, findsNothing);
    expect(tester.getSize(header).height, headerHeight);

    // Not only the arrow: the corner of the panel above and right of it
    // jumps too.
    await tester.tapAt(tester.getTopRight(header) + const Offset(-3, 3));
    await tester.pump(const Duration(milliseconds: 500));

    expect(live, findsOneWidget);
    expect(jump, findsNothing);
    final chart = topChart();
    expect(chart.maxTime!.difference(chart.minTime!), const Duration(days: 7));
    expect(DateTime.now().difference(chart.maxTime!), lessThan(const Duration(seconds: 5)));
  });

  testWidgets('a flick keeps the chart moving after the finger lifts', (WidgetTester tester) async {
    final now = DateTime.now();
    final repository = MockTemperatureRepository()
      ..setMockData({
        for (final key in ['airTempFaehrweg', 'waterTempFaehrweg'])
          key: [
            for (var h = 24 * 60; h >= 0; h -= 6)
              {'t': now.subtract(Duration(hours: h)), 'v': 10.0 + h % 5},
          ],
      });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DataChart(temperatureService: TemperatureService(repository: repository)),
        ),
      ),
    );
    await tester.pump();
    DateTime shownEnd() => tester.widget<TemperatureChart>(find.byType(TemperatureChart).first).maxTime!;

    await tester.fling(find.byType(TemperatureChart).first, const Offset(150, 0), 1500);
    await tester.pump();
    final released = shownEnd();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    final coasting = shownEnd();
    // Still moving back in time with no finger on the screen.
    expect(coasting.isBefore(released), isTrue);
    await tester.pumpAndSettle();
  });
}
