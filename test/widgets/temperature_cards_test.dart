import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/features/temperature/widgets/temperature_cards_widget.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';

import '../mocks/mock_temperature_repository.dart';

Future<void> _pumpCards(
  WidgetTester tester,
  Map<String, List<Map<String, dynamic>>> data,
) async {
  final repository = MockTemperatureRepository()..setMockData(data);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: TemperatureCardsWidget(
          temperatureService: TemperatureService(repository: repository),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Map<String, List<Map<String, dynamic>>> _readingsAt(DateTime t) => {
  'waterTempFaehrweg': [
    {'t': t, 'v': 8.3},
  ],
  'airTempFaehrweg': [
    {'t': t, 'v': 12.5},
  ],
};

/// The circles' label starts with [text]; the circle's own texts follow.
Finder _spoken(String text) =>
    find.bySemanticsLabel(RegExp('^${RegExp.escape(text)}'));

void main() {
  testWidgets('a current water reading shows its value', (tester) async {
    await _pumpCards(
      tester,
      _readingsAt(DateTime.now().subtract(const Duration(minutes: 5))),
    );
    expect(find.text('8.3\u200a°C'), findsOneWidget);
    expect(find.text('12.5\u200a°C'), findsOneWidget);
    expect(find.textContaining('offline since'), findsNothing);
    expect(
      _spoken(
        'Temperature update: Water temperature 8.3 degrees Celsius, '
        'Air temperature 12.5 degrees Celsius',
      ),
      findsOneWidget,
    );
  });

  testWidgets('water older than 60 minutes shows ? and offline since', (
    tester,
  ) async {
    final now = DateTime.now();
    // Midnight today is more than 60 minutes ago once it is past 01:00; the
    // expected time is computed with the widget's own format, so the test
    // does not depend on the clock otherwise. Before 02:00 there is no time
    // that is both today and safely older than an hour: skip then.
    if (now.hour < 2) {
      markTestSkipped('needs a time that is today and over 60 minutes ago');
      return;
    }
    final lastGood = DateTime(now.year, now.month, now.day, 0, 10);
    await _pumpCards(tester, _readingsAt(lastGood));
    expect(find.text('?\u200a°C'), findsNWidgets(2));
    expect(
      find.text('offline since ${DateFormat('H:mm').format(lastGood)}'),
      findsWidgets,
    );
  });

  testWidgets('offline since an earlier day shows the date', (tester) async {
    final now = DateTime.now();
    final lastGood = DateTime(now.year, now.month, now.day - 3, 14, 10);
    await _pumpCards(tester, _readingsAt(lastGood));
    expect(
      find.text('offline since ${DateFormat('d.M. H:mm').format(lastGood)}'),
      findsWidgets,
    );
    final time = DateFormat('d.M. H:mm').format(lastGood);
    expect(
      _spoken(
        'Temperature update: Water temperature unknown, offline since $time, '
        'Air temperature unknown, offline since $time',
      ),
      findsOneWidget,
    );
  });

  testWidgets('no readings at all shows ? without offline since', (
    tester,
  ) async {
    await _pumpCards(tester, {});
    expect(find.text('?\u200a°C'), findsNWidgets(2));
    expect(find.textContaining('offline since'), findsNothing);
    expect(
      _spoken(
        'Temperature update: Water temperature unknown, Air temperature unknown',
      ),
      findsOneWidget,
    );
  });
}
