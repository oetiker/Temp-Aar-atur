import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'block_store.dart';

BlockStore createBlockStore() => IoBlockStore();

/// Stores each block as `<index>.bin` below `<app support dir>/blocks`.
///
/// A write goes to `<index>.bin.tmp` first and is renamed into place, so a
/// reader never sees a half-written block. Writes of the same block run one
/// after the other, so they cannot share a temporary file.
class IoBlockStore implements BlockStore {
  IoBlockStore({Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;
  final Map<int, Future<void>> _pendingWrites = {};

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/blocks');
  }

  @override
  Future<Uint8List?> read(int blockIndex) async {
    try {
      final dir = await _directory();
      final file = File('${dir.path}/$blockIndex.bin');
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (e) {
      debugPrint('IoBlockStore: read of block $blockIndex failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(int blockIndex, Uint8List bytes) {
    final previous = _pendingWrites[blockIndex] ?? Future<void>.value();
    final next = previous.then((_) => _write(blockIndex, bytes));
    _pendingWrites[blockIndex] = next;
    return next.whenComplete(() {
      if (identical(_pendingWrites[blockIndex], next)) {
        _pendingWrites.remove(blockIndex);
      }
    });
  }

  Future<void> _write(int blockIndex, Uint8List bytes) async {
    try {
      final dir = await _directory();
      await dir.create(recursive: true);
      final target = '${dir.path}/$blockIndex.bin';
      final tmp = File('$target.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(target);
    } catch (e) {
      debugPrint('IoBlockStore: write of block $blockIndex failed: $e');
    }
  }
}
