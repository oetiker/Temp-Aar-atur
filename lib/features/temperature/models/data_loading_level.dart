/// Represents a time range for progressive data loading strategy.
/// Prevents memory issues with large datasets by loading only visible chart regions.
class DataRange {
  final DateTime start;
  final DateTime end;
  
  DataRange({required this.start, required this.end});
  
  /// Expand this range by a buffer amount
  DataRange withBuffer(Duration buffer) {
    return DataRange(
      start: start.subtract(buffer),
      end: end.add(buffer),
    );
  }
  
  @override
  String toString() => 'DataRange(${start.toIso8601String()} - ${end.toIso8601String()})';
}