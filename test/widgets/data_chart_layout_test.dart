import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/core/constants/chart_constants.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/data_chart.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_chart.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

Future<void> pumpDataChart(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  // Readings every 5 minutes over 30 days: far more than one per pixel, so the
  // chart aggregates them into min/max bands.
  final now = DateTime.now();
  final repository = MockTemperatureRepository()
    ..setMockData({
      for (final (key, base) in [('airTempFaehrweg', 5.0), ('waterTempFaehrweg', 9.0)])
        key: [
          for (var m = 30 * 24 * 60; m >= 0; m -= 5)
            {'t': now.subtract(Duration(minutes: m)), 'v': base + (m % 47) / 10},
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
  // The initial load is asynchronous; let it finish.
  for (var i = 0; i < 5 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.byType(CircularProgressIndicator), findsNothing);
}

Color? titleColor(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style?.color;

void main() {
  testWidgets('landscape shows one chart with both series and coloured titles', (tester) async {
    await pumpDataChart(tester, const Size(1200, 600));

    expect(find.byType(TemperatureChart), findsOneWidget);
    expect(titleColor(tester, 'Luft'), ChartConstants.airColor);
    expect(titleColor(tester, 'Aare'), ChartConstants.waterColor);
    expect(tester.takeException(), isNull);
  });

  testWidgets('portrait shows one chart per series with coloured titles', (tester) async {
    await pumpDataChart(tester, const Size(600, 1200));

    expect(find.byType(TemperatureChart), findsNWidgets(2));
    expect(titleColor(tester, 'Luft'), ChartConstants.airColor);
    expect(titleColor(tester, 'Aare'), ChartConstants.waterColor);
    expect(tester.takeException(), isNull);
  });
}
