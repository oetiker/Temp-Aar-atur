import '../models/data_loading_level.dart';

/// Repository interface for temperature data following Flutter style guide patterns
/// Throws exceptions instead of returning boolean success/failure values
abstract class TemperatureRepository {
  Map<String, List<Map<String, dynamic>>> get data;
  bool get isOffline;

  /// Increases on every change of [data].
  int get revision;

  /// The time spans (first to last reading of each merged batch) that changed
  /// after [revision], oldest first. Empty if nothing changed. If the log no
  /// longer reaches back that far, one span covers all data.
  List<DataRange> changesSince(int revision);
  
  /// Load latest data (equivalent to current API call with 'last' parameter)
  /// Throws [ApiException] if server returns error status
  /// Throws [NetworkException] if network connectivity fails
  /// Throws [DataParsingException] if response data is malformed
  Future<void> updateLatestData({int maxRetries = 3});
  
  /// Load data for a specific time range using range parameter
  /// Throws [ApiException] if server returns error status
  /// Throws [NetworkException] if network connectivity fails
  /// Throws [DataParsingException] if response data is malformed
  /// Throws [DataNotAvailableException] if requested range is not available
  Future<void> loadDataForRange(DataRange range, {int maxRetries = 3});
}