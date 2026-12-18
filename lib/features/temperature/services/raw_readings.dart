import 'block_codec.dart';
import '../models/data_loading_level.dart';
import '../../../core/utils/time_series.dart';

/// All readings received so far, unfiltered, plus a log of what changed.
///
/// Every merge that adds a reading bumps [revision] once and logs the time
/// span of the batch, so that a consumer can recompute derived data only for
/// the spans that changed since the revision it last saw.
class RawReadings {
  RawReadings({this.maxLogEntries = 256});

  /// How many of the latest changes [changesSince] can report individually.
  final int maxLogEntries;

  final SeriesMap data = {};
  int _revision = 0;
  // One entry per revision, the last one for the current revision.
  final List<DataRange> _log = [];

  /// Increases on every change of [data].
  int get revision => _revision;

  /// Merges [batch] into [data]. Returns whether any series grew.
  bool merge(SeriesMap batch) {
    var grew = false;
    DateTime? first;
    DateTime? last;

    for (final entry in batch.entries) {
      final incoming = entry.value;
      if (incoming.isEmpty) continue;
      final firstOfSeries = incoming.first['t'] as DateTime;
      final lastOfSeries = incoming.last['t'] as DateTime;
      if (first == null || firstOfSeries.isBefore(first)) first = firstOfSeries;
      if (last == null || lastOfSeries.isAfter(last)) last = lastOfSeries;

      final existing = data[entry.key] ?? const <Map<String, dynamic>>[];
      // Linear merge keeps the series sorted (the chart relies on that) and
      // drops readings that are already there.
      final merged = mergeSortedByTime(existing, incoming);
      if (merged.length != existing.length) {
        data[entry.key] = merged;
        grew = true;
      }
    }

    if (grew) {
      _revision++;
      _log.add(DataRange(start: first!, end: last!));
      if (_log.length > maxLogEntries) _log.removeAt(0);
    }
    return grew;
  }

  /// The spans changed after [revision], oldest first. If the log no longer
  /// reaches back that far, one span covers all data.
  List<DataRange> changesSince(int revision) {
    if (revision >= _revision) return const [];
    final oldestLogged = _revision - _log.length + 1;
    if (revision + 1 >= oldestLogged) {
      return _log.sublist(_log.length - (_revision - revision));
    }
    return _allData();
  }

  List<DataRange> _allData() {
    DateTime? first;
    DateTime? last;
    for (final points in data.values) {
      if (points.isEmpty) continue;
      final f = points.first['t'] as DateTime;
      final l = points.last['t'] as DateTime;
      if (first == null || f.isBefore(first)) first = f;
      if (last == null || l.isAfter(last)) last = l;
    }
    return first == null ? const [] : [DataRange(start: first, end: last!)];
  }
}
