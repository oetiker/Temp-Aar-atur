import 'package:temp_aar_ature/features/temperature/services/temperature_repository.dart';
import 'package:temp_aar_ature/features/temperature/models/data_loading_level.dart';

class MockTemperatureRepository implements TemperatureRepository {
  Map<String, List<Map<String, dynamic>>> _mockData = {};
  bool _isOffline = false;
  bool _updateResult = true;
  int _updateDataCallCount = 0;
  int _lastMaxRetries = 3;

  @override
  Map<String, List<Map<String, dynamic>>> get data => _mockData;

  // One span per revision; the log is never cut and reset() never rewinds.
  int _revision = 0;
  final List<DataRange> _log = [];

  @override
  int get revision => _revision;

  @override
  List<DataRange> changesSince(int revision) {
    if (revision >= _revision) return const [];
    return _log.sublist(revision);
  }

  /// Bumps the revision and logs one span covering [old] and [replacement].
  void _logChange(Map<String, List<Map<String, dynamic>>> old,
      Map<String, List<Map<String, dynamic>>> replacement) {
    DateTime? first;
    DateTime? last;
    for (final points in [...old.values, ...replacement.values]) {
      if (points.isEmpty) continue;
      final f = points.first['t'] as DateTime;
      final l = points.last['t'] as DateTime;
      if (first == null || f.isBefore(first)) first = f;
      if (last == null || l.isAfter(last)) last = l;
    }
    if (first == null) return;
    _revision++;
    _log.add(DataRange(start: first, end: last!));
  }

  @override
  bool get isOffline => _isOffline;

  @override
  Future<void> updateLatestData({int maxRetries = 3}) async {
    _updateDataCallCount++;
    _lastMaxRetries = maxRetries;
    if (!_updateResult) {
      throw Exception('Mock update failed');
    }
  }

  @override
  Future<void> loadDataForRange(DataRange range, {int maxRetries = 3}) async {
    _updateDataCallCount++;
    _lastMaxRetries = maxRetries;
    if (!_updateResult) {
      throw Exception('Mock load failed');
    }
  }

  // Test helper methods
  void setMockData(Map<String, List<Map<String, dynamic>>> data) {
    _logChange(_mockData, data);
    _mockData = data;
  }

  void setOfflineStatus(bool offline) {
    _isOffline = offline;
  }

  void setUpdateResult(bool result) {
    _updateResult = result;
  }

  int get updateDataCallCount => _updateDataCallCount;
  int get lastMaxRetries => _lastMaxRetries;

  void reset() {
    _logChange(_mockData, {});
    _mockData = {};
    _isOffline = false;
    _updateResult = true;
    _updateDataCallCount = 0;
    _lastMaxRetries = 3;
  }
}