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
          {'t': DateTime.now(), 'v': 15.5},
        ],
        'airTempFaehrweg': [
          {'t': DateTime.now(), 'v': 20.2},
        ],
        'batFaehrweg': [
          {'t': DateTime.now(), 'v': 3.7},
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

  group('filtered data and current reading', () {
    final now = DateTime.utc(2026, 7, 1, 12);
    Map<String, dynamic> row(Duration ago, double v) => {
      't': now.subtract(ago),
      'v': v,
    };

    void setWater(List<Map<String, dynamic>> water) {
      mockRepository.setMockData({
        'waterTempFaehrweg': water,
        'airTempFaehrweg': [row(Duration.zero, 20.0)],
        'batFaehrweg': [row(Duration.zero, 3.7)],
      });
    }

    test('data hides a 38.52 water reading but keeps it in the repository', () {
      setWater([
        row(const Duration(minutes: 10), 15.0),
        row(Duration.zero, 38.52),
      ]);

      final water = temperatureService.data['waterTempFaehrweg']!;
      expect(water.map((r) => r['v']), [15.0]);
      expect(mockRepository.data['waterTempFaehrweg'], hasLength(2));
      expect(temperatureService.data['batFaehrweg'], hasLength(1));
    });

    test('data is not rebuilt while the revision is unchanged', () {
      setWater([row(Duration.zero, 15.0)]);

      final first = temperatureService.data['waterTempFaehrweg'];
      expect(
        identical(temperatureService.data['waterTempFaehrweg'], first),
        isTrue,
      );

      setWater([row(Duration.zero, 16.0)]);
      expect(
        identical(temperatureService.data['waterTempFaehrweg'], first),
        isFalse,
      );
    });

    test('current: last good value within 60 minutes', () {
      setWater([row(const Duration(minutes: 59), 15.0)]);

      final c = temperatureService.current('waterTempFaehrweg', now);
      expect(c.value, 15.0);
      expect(c.lastGood, now.subtract(const Duration(minutes: 59)));
    });

    test('current: older than 60 minutes gives null value and its time', () {
      setWater([row(const Duration(minutes: 61), 15.0)]);

      final c = temperatureService.current('waterTempFaehrweg', now);
      expect(c.value, isNull);
      expect(c.lastGood, now.subtract(const Duration(minutes: 61)));
    });

    test('current: no readings gives null value and null lastGood', () {
      final c = temperatureService.current('waterTempFaehrweg', now);
      expect(c.value, isNull);
      expect(c.lastGood, isNull);
    });

    test('current: newest reading hidden, previous good one is reported', () {
      setWater([
        row(const Duration(minutes: 20), 15.0),
        row(Duration.zero, 38.52),
      ]);

      final c = temperatureService.current('waterTempFaehrweg', now);
      expect(c.value, 15.0);
      expect(c.lastGood, now.subtract(const Duration(minutes: 20)));
    });
  });
}
