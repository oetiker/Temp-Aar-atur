import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/data_chart.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_chart.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

void main() {
  testWidgets('chart stays pannable when the visible range falls into a data gap',
      (WidgetTester tester) async {
    // Data only until 20 days ago: the initial 7-day window is one big gap.
    final now = DateTime.now();
    final repository = MockTemperatureRepository()
      ..setMockData({
        for (final key in ['airTempFaehrweg', 'waterTempFaehrweg'])
          key: [
            for (var h = 24 * 40; h >= 24 * 20; h -= 6)
              {'t': now.subtract(Duration(hours: h)), 'v': 8.0 + h % 3},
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
    await tester.pump(const Duration(milliseconds: 100));

    // The hint is shown, but the charts are still there.
    expect(find.text('Keine Daten für den gewählten Zeitraum'), findsWidgets);
    expect(find.byType(TemperatureChart), findsWidgets);
    expect(find.byTooltip('Aktuelle Woche zeigen'), findsNothing);

    // Dragging across the hint pans back in time.
    await tester.drag(find.text('Keine Daten für den gewählten Zeitraum').first, const Offset(200, 0));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byTooltip('Aktuelle Woche zeigen'), findsOneWidget);
  });
}
