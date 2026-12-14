import 'package:flutter_test/flutter_test.dart';
import 'package:graphic/graphic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/data_chart.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

void main() {
  testWidgets('today button appears after panning into the past and jumps back',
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

    // Initially the chart shows the present: no today button.
    expect(find.text('Heute'), findsNothing);

    // Drag right to move back in time.
    await tester.drag(find.byWidgetPredicate((w) => w is Chart).first, const Offset(200, 0));
    // graphic emits gesture events from a zero-delay timer; let the debounce settle too.
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Heute'), findsOneWidget);

    await tester.tap(find.text('Heute'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Heute'), findsNothing);
  });
}
