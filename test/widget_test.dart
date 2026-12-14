import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/screens/home_screen.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import 'package:temp_aar_ature/l10n/app_localizations.dart';
import 'mocks/mock_temperature_repository.dart';

void main() {
  late MockTemperatureRepository mockRepository;

  setUp(() {
    mockRepository = MockTemperatureRepository();
  });

  /// Wraps HomeScreen in a German-localized MaterialApp backed by the mock repository.
  Widget buildApp() {
    return MaterialApp(
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomeScreen(
        temperatureService: TemperatureService(repository: mockRepository),
      ),
    );
  }

  group('TemperAare Widget Tests', () {
    testWidgets('should load app without errors', (WidgetTester tester) async {
      // Arrange
      mockRepository.setMockData({
        'waterTempFaehrweg': [
          {'t': DateTime.now(), 'v': 15.5}
        ],
        'airTempFaehrweg': [
          {'t': DateTime.now(), 'v': 20.2}
        ],
        'batFaehrweg': [
          {'t': DateTime.now(), 'v': 3.7}
        ],
      });
      mockRepository.setUpdateResult(true);

      // Act
      await tester.pumpWidget(
        buildApp(),
      );
      await tester.pump(); // Allow initial build

      // Assert
      expect(find.text('Aare-Temperatur in Olten'), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsOneWidget);
    });

    testWidgets('should show loading indicator while data loads', (WidgetTester tester) async {
      // Arrange
      mockRepository.setUpdateResult(true);

      // Act
      await tester.pumpWidget(
        buildApp(),
      );

      // Assert - Should show loading initially
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('should display temperature data when loaded', (WidgetTester tester) async {
      // Arrange
      mockRepository.setMockData({
        'waterTempFaehrweg': [
          {'t': DateTime.now(), 'v': 15.5}
        ],
        'airTempFaehrweg': [
          {'t': DateTime.now(), 'v': 20.2}
        ],
        'batFaehrweg': [
          {'t': DateTime.now(), 'v': 3.7}
        ],
      });
      mockRepository.setUpdateResult(true);

      // Act
      await tester.pumpWidget(
        buildApp(),
      );
      await tester.pumpAndSettle(); // Wait for all async operations

      // Assert
      // Value and unit are separated by a hair space (U+200A)
      expect(find.text('15.5\u200A°C'), findsOneWidget); // Water temp
      expect(find.text('20.2\u200A°C'), findsOneWidget); // Air temp
      expect(find.text('Aare'), findsOneWidget);
      expect(find.text('Luft'), findsOneWidget);
    });

    // Note: Error state and retry button tests are complex due to async exception handling
    // in Flutter widget tests. The error handling logic is tested separately in unit tests.

    testWidgets('should navigate between tabs', (WidgetTester tester) async {
      // Arrange
      mockRepository.setMockData({
        'waterTempFaehrweg': [
          {'t': DateTime.now(), 'v': 15.5}
        ],
        'airTempFaehrweg': [
          {'t': DateTime.now(), 'v': 20.2}
        ],
        'batFaehrweg': [
          {'t': DateTime.now(), 'v': 3.7}
        ],
      });
      mockRepository.setUpdateResult(true);

      await tester.pumpWidget(
        buildApp(),
      );
      await tester.pumpAndSettle();

      // Act - Tap on "Info" tab (skip chart tab due to graphic package issues in tests)
      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();

      // Assert - Should show info content
      expect(find.textContaining('Über TemperAare'), findsOneWidget);
      expect(find.textContaining('Tobias Oetiker'), findsOneWidget);

      // Act - Navigate back to main tab
      await tester.tap(find.text('Jetzt'));
      await tester.pumpAndSettle();

      // Assert - Should be back on main tab
      expect(find.byType(BottomNavigationBar), findsOneWidget);
    });

    testWidgets('should have proper accessibility semantics', (WidgetTester tester) async {
      // Arrange
      mockRepository.setMockData({
        'waterTempFaehrweg': [
          {'t': DateTime.now(), 'v': 15.5}
        ],
        'airTempFaehrweg': [
          {'t': DateTime.now(), 'v': 20.2}
        ],
        'batFaehrweg': [
          {'t': DateTime.now(), 'v': 3.7}
        ],
      });
      mockRepository.setUpdateResult(true);

      // Act
      await tester.pumpWidget(
        buildApp(),
      );
      await tester.pumpAndSettle();

      // Assert - The temperature circles announce both readings to screen readers
      expect(
        find.bySemanticsLabel(RegExp(
          r'Wassertemperatur 15\.5 Grad Celsius, Lufttemperatur 20\.2 Grad Celsius',
        )),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Letzte Messung und Batteriespannung: .* / 3\.70 V')),
        findsOneWidget,
      );
    });
  });
}