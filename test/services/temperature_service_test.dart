import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_service.dart';
import '../mocks/mock_temperature_repository.dart';

void main() {
  late TemperatureService temperatureService;
  late MockTemperatureRepository mockRepository;

  setUp(() {
    mockRepository = MockTemperatureRepository();
    temperatureService = TemperatureService(repository: mockRepository);
  });

  group('TemperatureService', () {
    test('should return temperature data from repository', () {
      // Arrange
      final mockData = {
        'waterTempFaehrweg': [
          {'t': DateTime.now(), 'v': 15.5}
        ],
        'airTempFaehrweg': [
          {'t': DateTime.now(), 'v': 20.2}
        ],
        'batFaehrweg': [
          {'t': DateTime.now(), 'v': 3.7}
        ],
      };
      mockRepository.setMockData(mockData);

      // Act & Assert
      expect(temperatureService.data, equals(mockData));
    });

    test('should return offline status from repository', () {
      // Arrange
      mockRepository.setOfflineStatus(true);

      // Act & Assert
      expect(temperatureService.isOffline, isTrue);
      
      // Arrange
      mockRepository.setOfflineStatus(false);

      // Act & Assert
      expect(temperatureService.isOffline, isFalse);
    });

    test('should delegate update to repository', () async {
      // Arrange
      mockRepository.setUpdateResult(true);

      // Act
      final result = await temperatureService.update();

      // Assert
      expect(result, isTrue);
      expect(mockRepository.updateDataCallCount, equals(1));
    });

    test('should pass maxRetries parameter to repository', () async {
      // Arrange
      mockRepository.setUpdateResult(false);

      // Act
      await temperatureService.update(maxRetries: 5);

      // Assert
      expect(mockRepository.lastMaxRetries, equals(5));
    });
  });
}