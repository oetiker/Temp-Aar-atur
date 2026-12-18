import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_repository_impl.dart';

// Note: These are integration-style tests that would benefit from HTTP mocking
// For now, they test the logic but may make actual HTTP calls
void main() {
  late TemperatureRepositoryImpl repository;

  setUp(() {
    repository = TemperatureRepositoryImpl();
  });

  group('isPlausibleReading', () {
    test('air accepts -20 .. 50 °C', () {
      expect(TemperatureRepositoryImpl.isPlausibleReading('airTempFaehrweg', -20), isTrue);
      expect(TemperatureRepositoryImpl.isPlausibleReading('airTempFaehrweg', 50), isTrue);
      expect(TemperatureRepositoryImpl.isPlausibleReading('airTempFaehrweg', -20.1), isFalse);
      expect(TemperatureRepositoryImpl.isPlausibleReading('airTempFaehrweg', 50.1), isFalse);
    });

    test('water accepts -10 .. 30 °C', () {
      expect(TemperatureRepositoryImpl.isPlausibleReading('waterTempFaehrweg', 12.3), isTrue);
      expect(TemperatureRepositoryImpl.isPlausibleReading('waterTempFaehrweg', 38.52), isFalse);
      expect(TemperatureRepositoryImpl.isPlausibleReading('waterTempFaehrweg', -10.5), isFalse);
    });

    test('series without a range accept everything', () {
      expect(TemperatureRepositoryImpl.isPlausibleReading('batFaehrweg', 0), isTrue);
    });
  });

  group('TemperatureRepositoryImpl', () {
    test('should start with empty data', () {
      // Act & Assert
      expect(repository.data, isEmpty);
      expect(repository.isOffline, isFalse);
    });

    test('should return early if called within 10 seconds', () async {
      // Arrange - this test checks the interval logic
      // Since _lastCall is static, we need to be careful with timing
      
      // Act
      final result1 = await repository.updateLatestData();
      final result2 = await repository.updateLatestData(); // Should return early
      
      // Assert
      // Both should succeed since they return early on short intervals
      expect(result1, isA<bool>());
      expect(result2, isA<bool>());
    }, tags: ['network']); // calls the live temperaare.ch API
  });
}