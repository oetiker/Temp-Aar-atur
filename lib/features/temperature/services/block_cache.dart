import 'package:flutter/foundation.dart';

import 'block_codec.dart';
import 'block_loader.dart';
import 'block_store.dart';

/// Puts a [BlockStore] in front of the network for aligned 7-day blocks.
///
/// [fetch] has the signature of `BlockFetcher`. A block that was stored is
/// merged from the store; otherwise it comes from [network] and, once the
/// block is complete, is stored for next time. Stored data is raw.
class BlockCache {
  BlockCache({
    required this.store,
    required this.network,
    required this.merge,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// A block counts as complete only this long after it ended, so that late
  /// readings still arrive before it is frozen in the store.
  static const Duration _settleTime = Duration(hours: 1);

  final BlockStore store;

  /// Fetches a block from the server: null on failure, `{}` for no content.
  final Future<SeriesMap?> Function(DateTime start, DateTime end) network;

  /// Receives the readings of every block that [fetch] serves.
  final void Function(SeriesMap series) merge;
  final DateTime Function() _clock;

  /// Merges the readings of the block starting at [start]. Completes with
  /// false if the network failed.
  Future<bool> fetch(DateTime start, DateTime end) async {
    final index = BlockLoader.blockIndexOf(start);

    final cached = await _readStored(index, start);
    if (cached != null) {
      merge(cached);
      return true;
    }

    // Judge completeness by when the answer was asked for, not when it came.
    final requestedAt = _clock();
    final answer = await network(start, end);
    if (answer == null) return false;

    final blockEnd = BlockLoader.blockStartOf(index + 1);
    final trimmed = <String, List<Map<String, dynamic>>>{
      for (final entry in answer.entries)
        entry.key: [
          for (final p in entry.value)
            if (!(p['t'] as DateTime).isBefore(start) &&
                (p['t'] as DateTime).isBefore(blockEnd))
              p,
        ],
    };
    merge(trimmed);

    // A range clipped by the caller's "now" covers only part of the block,
    // even if the block counts as complete by the time the answer is in.
    final coversBlock = !end.isBefore(blockEnd);
    if (coversBlock && blockEnd.isBefore(requestedAt.subtract(_settleTime))) {
      await _tryStore(index, start, trimmed);
    }
    return true;
  }

  Future<SeriesMap?> _readStored(int index, DateTime start) async {
    try {
      final bytes = await store.read(index);
      return bytes == null ? null : decodeBlock(bytes, start);
    } catch (e) {
      debugPrint('BlockCache: read of block $index failed: $e');
      return null;
    }
  }

  /// Storing is best effort: a failure costs a refetch later, nothing more.
  Future<void> _tryStore(int index, DateTime start, SeriesMap series) async {
    try {
      await store.write(index, encodeBlock(start, series));
    } catch (e) {
      debugPrint('BlockCache: cannot store block $index: $e');
    }
  }
}
