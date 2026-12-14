import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'temperature_repository.dart';
import 'block_loader.dart';
import '../models/data_loading_level.dart';
import '../../../core/exceptions/temperature_exceptions.dart';
import '../../../core/utils/time_series.dart';

class TemperatureRepositoryImpl implements TemperatureRepository {
  static final Map<String, List<Map<String, dynamic>>> _dataReadings = {};
  // Fixed 7-day blocks, fetched at most once each and up to 4 in parallel.
  static final BlockLoader _blocks = BlockLoader(
    fetch: (start, end) => _fetchWithStartEndParameters(
      (start.millisecondsSinceEpoch / 1000).floor(),
      (end.millisecondsSinceEpoch / 1000).floor(),
    ),
  );
  static Function()? _onDataUpdated; // Callback for when data is updated
  
  @override
  Map<String, List<Map<String, dynamic>>> get data => _dataReadings;
  
  @override
  List<DataRange> get loadedRanges => _blocks.loadedRanges;
  
  // Shared like the data and the block loader.
  static bool _isOffline = false;
  
  @override
  bool get isOffline => _isOffline;
  
  static int _lastLatestCall =
      (DateTime.now().millisecondsSinceEpoch / 1000).floor() - 14 * 24 * 3600;
  
  @override
  Future<bool> updateLatestData({int maxRetries = 3}) async {
    int now = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
    int interval = now - _lastLatestCall;
    if (interval < 10) {
      return true;
    }

    return await _fetchWithLastParameter(interval, maxRetries: maxRetries);
  }
  
  @override
  Future<bool> updateData({int maxRetries = 3}) async {
    return await updateLatestData(maxRetries: maxRetries);
  }
  
  @override
  Future<bool> loadDataForRange(DataRange range, {int maxRetries = 3}) {
    return _blocks.ensure(range.start, range.end);
  }

  @override
  bool hasDataForRange(DataRange range) => _blocks.hasData(range.start, range.end);

  @override
  List<DataRange> getMissingRanges(DataRange requestedRange) =>
      _blocks.missing(requestedRange.start, requestedRange.end);

  @override
  void clearData() {
    _dataReadings.clear();
    _blocks.clear();
  }
  
  @override
  Map<String, List<Map<String, dynamic>>> getDataForRange(DataRange range) {
    final filteredData = <String, List<Map<String, dynamic>>>{};
    
    for (final key in _dataReadings.keys) {
      final keyData = _dataReadings[key]!;
      final filteredKeyData = keyData.where((point) {
        final pointTime = point['t'] as DateTime;
        return range.contains(pointTime);
      }).toList();
      
      if (filteredKeyData.isNotEmpty) {
        filteredData[key] = filteredKeyData;
      }
    }
    
    return filteredData;
  }
  
  Future<bool> _fetchWithLastParameter(int intervalSeconds, {int maxRetries = 3}) async {
    int now = (DateTime.now().millisecondsSinceEpoch / 1000).floor();

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        debugPrint('[TemperatureRepositoryImpl] Fetching latest data (interval: $intervalSeconds s, attempt: $attempt)');
        final response = await http.get(
          Uri.parse(
              'https://temperaare.ch/REST/v1/fetch/waterTempFaehrweg,airTempFaehrweg,batFaehrweg?last=${intervalSeconds}s'),
          headers: {
            HttpHeaders.acceptHeader: 'application/json',
            HttpHeaders.authorizationHeader: 'as8jkhaksdlfhahjsfdf'
          },
        ).timeout(const Duration(seconds: 100));

        debugPrint('[TemperatureRepositoryImpl] Response status: ${response.statusCode}');
        if (response.statusCode != 200 && response.statusCode != 204) {
          debugPrint('[TemperatureRepositoryImpl] Response body: ${response.body}');
        }

      switch (response.statusCode) {
        case 200:
          try {
            _processResponseData(json.decode(response.body));
            _isOffline = false;
            _lastLatestCall = now;
            return true;
          } catch (e, stack) {
            debugPrint('[TemperatureRepositoryImpl] Exception in _processResponseData: $e\n$stack');
            rethrow;
          }
        case 204: // no content
          _lastLatestCall = now;
          _isOffline = false;
          return true;
        case 401:
          throw TemperatureAuthException();
        case 404:
          throw TemperatureNotFoundException();
        default:
          throw TemperatureApiException(
              'Unexpected status: ${response.statusCode}');
      }
      } catch (e) {
        debugPrint('[TemperatureRepositoryImpl] Exception during fetch: $e');
        if (attempt == maxRetries - 1) {
          _isOffline = true;
          return false;
        }
        await Future.delayed(Duration(seconds: (attempt + 1) * 2));
      }
    }

    _isOffline = true;
    return false;
  }
  
  static Future<bool> _fetchWithStartEndParameters(int startEpoch, int endEpoch, {int maxRetries = 3}) async {
    // Safety check: Never request data from the future
    final nowEpoch = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
    if (endEpoch > nowEpoch) {
      endEpoch = nowEpoch;
    }
    if (startEpoch > nowEpoch) {
      // If start is in future, no valid data range exists
      return false;
    }

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        debugPrint('[TemperatureRepositoryImpl] Fetching data for range $startEpoch-$endEpoch (attempt: $attempt)');
        final response = await http.get(
          Uri.parse(
              'https://temperaare.ch/REST/v1/fetch/waterTempFaehrweg,airTempFaehrweg,batFaehrweg?range=$startEpoch-$endEpoch'),
          headers: {
            HttpHeaders.acceptHeader: 'application/json',
            HttpHeaders.authorizationHeader: 'as8jkhaksdlfhahjsfdf'
          },
        ).timeout(const Duration(seconds: 10));

        debugPrint('[TemperatureRepositoryImpl] Response status: ${response.statusCode}');
        if (response.statusCode != 200 && response.statusCode != 204) {
          debugPrint('[TemperatureRepositoryImpl] Response body: ${response.body}');
        }

        switch (response.statusCode) {
          case 200:
            _processResponseData(json.decode(response.body));
            _isOffline = false;
            return true;
          case 204: // no content
            _isOffline = false;
            return true;
          default:
            debugPrint('[TemperatureRepositoryImpl] Unexpected status code: ${response.statusCode}');
            if (attempt == maxRetries - 1) {
              _isOffline = true;
              return false;
            }
            break;
        }
      } catch (e) {
        debugPrint('[TemperatureRepositoryImpl] Exception during fetch: $e');
        if (attempt == maxRetries - 1) {
          _isOffline = true;
          return false;
        }
        await Future.delayed(Duration(seconds: (attempt + 1) * 2));
      }
    }

    _isOffline = true;
    return false;
  }
  
  /// Plausible value ranges (inclusive) per series. Readings outside are sensor
  /// faults (e.g. 38.5 °C water in Dec 2026) and are dropped on arrival.
  static const Map<String, (double, double)> plausibleRanges = {
    'airTempFaehrweg': (-20.0, 50.0),
    'waterTempFaehrweg': (-10.0, 30.0),
  };

  /// Whether [value] is a believable reading for the series [key]. Series
  /// without a range (e.g. the battery voltage) accept everything.
  static bool isPlausibleReading(String key, double value) {
    final range = plausibleRanges[key];
    if (range == null) return true;
    return value >= range.$1 && value <= range.$2;
  }

  static void _processResponseData(Map<String, dynamic> responseData) {
    bool dataAdded = false;
    
    for (String key in responseData.keys) {
      final existingData = _dataReadings[key] ?? const [];

      final incoming = <Map<String, dynamic>>[
        for (final List<dynamic> row in responseData[key])
          if (isPlausibleReading(key, double.parse(row[1])))
            {'t': DateTime.parse(row[0]), 'v': double.parse(row[1])},
      ];
      if (incoming.isEmpty) continue;
      // The server returns rows in time order; sort only if it ever does not.
      for (var i = 1; i < incoming.length; i++) {
        if ((incoming[i]['t'] as DateTime).isBefore(incoming[i - 1]['t'] as DateTime)) {
          incoming.sort((a, b) => (a['t'] as DateTime).compareTo(b['t'] as DateTime));
          break;
        }
      }

      // Linear merge keeps the series sorted (the chart relies on that) without
      // rebuilding a timestamp set and re-sorting everything for every chunk.
      final merged = mergeSortedByTime(existingData, incoming);
      if (merged.length != existingData.length) {
        _dataReadings[key] = merged;
        dataAdded = true;
      }
    }
    
    // Notify listeners that data was updated
    if (dataAdded && _onDataUpdated != null) {
      debugPrint('[TemperatureRepositoryImpl] Notifying data updated callback');
      _onDataUpdated!();
    }
  }

  /// Set callback to be notified when data is updated
  static void setDataUpdatedCallback(Function() callback) {
    _onDataUpdated = callback;
  }

  /// Clear the data updated callback
  static void clearDataUpdatedCallback() {
    _onDataUpdated = null;
  }
}
