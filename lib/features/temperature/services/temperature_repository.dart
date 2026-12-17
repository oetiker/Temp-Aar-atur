import '../models/data_loading_level.dart';

/// Repository interface for temperature data following Flutter style guide patterns
/// Throws exceptions instead of returning boolean success/failure values
abstract class TemperatureRepository {
  Map<String, List<Map<String, dynamic>>> get data;
  bool get isOffline;
  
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