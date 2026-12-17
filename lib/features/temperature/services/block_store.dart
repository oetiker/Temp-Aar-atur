import 'dart:typed_data';

/// Persistent storage for completed 7-day blocks, as opaque bytes keyed by
/// block index.
///
/// Implementations never throw: a failure is logged and reads as `null` (or,
/// for [write], is silently dropped).
abstract class BlockStore {
  Future<Uint8List?> read(int blockIndex);

  /// Completes once the bytes are stored (or storing failed).
  Future<void> write(int blockIndex, Uint8List bytes);
}

/// A store that keeps blocks in memory only; used where nothing else exists
/// and in tests.
class MemoryBlockStore implements BlockStore {
  final Map<int, Uint8List> _blocks = {};

  @override
  Future<Uint8List?> read(int blockIndex) async => _blocks[blockIndex];

  @override
  Future<void> write(int blockIndex, Uint8List bytes) async {
    _blocks[blockIndex] = bytes;
  }
}
