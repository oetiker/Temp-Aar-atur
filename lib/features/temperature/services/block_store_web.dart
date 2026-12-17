import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'block_store.dart';

BlockStore createBlockStore() => WebBlockStore();

const _dbName = 'temperaare';
const _storeName = 'blocks';
const _dbVersion = 1;

/// Stores blocks in the IndexedDB database `temperaare`, object store
/// `blocks`, keyed by block index.
///
/// Every future completes on success, error and abort. If IndexedDB is
/// missing or blocked, reads give null and writes are dropped; the next call
/// tries to open the database again.
class WebBlockStore implements BlockStore {
  Future<web.IDBDatabase?>? _db;

  Future<web.IDBDatabase?> _open() {
    return _db ??= _openDatabase().then((db) {
      if (db == null) {
        _db = null; // do not remember a failure
      } else {
        // Another tab upgrading or the browser evicting the data closes us.
        db.onclose = ((web.Event _) => _db = null).toJS;
        db.onversionchange = ((web.Event _) {
          db.close();
          _db = null;
        }).toJS;
      }
      return db;
    });
  }

  Future<web.IDBDatabase?> _openDatabase() {
    final completer = Completer<web.IDBDatabase?>();
    void fail(String why) {
      debugPrint('WebBlockStore: cannot open IndexedDB: $why');
      if (!completer.isCompleted) completer.complete(null);
    }

    try {
      final request = web.window.indexedDB.open(_dbName, _dbVersion);
      request.onupgradeneeded = ((web.Event _) {
        try {
          final db = request.result as web.IDBDatabase;
          if (!db.objectStoreNames.contains(_storeName)) {
            db.createObjectStore(_storeName);
          }
        } catch (e) {
          fail('upgrade: $e');
        }
      }).toJS;
      request.onsuccess = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.complete(request.result as web.IDBDatabase);
        }
      }).toJS;
      request.onerror = ((web.Event _) => fail('error')).toJS;
      request.onblocked = ((web.Event _) => fail('blocked')).toJS;
    } catch (e) {
      fail('$e');
    }
    return completer.future;
  }

  @override
  Future<Uint8List?> read(int blockIndex) async {
    try {
      final db = await _open();
      if (db == null) return null;
      final completer = Completer<Uint8List?>();
      final tx = db.transaction(_storeName.toJS, 'readonly');
      final request = tx.objectStore(_storeName).get(blockIndex.toJS);
      void finish(Uint8List? value) {
        if (!completer.isCompleted) completer.complete(value);
      }

      request.onsuccess = ((web.Event _) {
        final result = request.result;
        finish(
          result.isA<JSUint8Array>() ? (result as JSUint8Array).toDart : null,
        );
      }).toJS;
      request.onerror = ((web.Event _) => finish(null)).toJS;
      tx.onabort = ((web.Event _) => finish(null)).toJS;
      tx.onerror = ((web.Event _) => finish(null)).toJS;
      return await completer.future;
    } catch (e) {
      debugPrint('WebBlockStore: read of block $blockIndex failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(int blockIndex, Uint8List bytes) async {
    try {
      final db = await _open();
      if (db == null) return;
      final completer = Completer<void>();
      void finish([String? problem]) {
        if (problem != null) {
          debugPrint('WebBlockStore: write of block $blockIndex: $problem');
        }
        if (!completer.isCompleted) completer.complete();
      }

      final tx = db.transaction(_storeName.toJS, 'readwrite');
      tx.oncomplete = ((web.Event _) => finish()).toJS;
      tx.onerror = ((web.Event _) => finish('error')).toJS;
      tx.onabort = ((web.Event _) => finish('aborted')).toJS;
      tx.objectStore(_storeName).put(bytes.toJS, blockIndex.toJS);
      await completer.future;
    } catch (e) {
      debugPrint('WebBlockStore: write of block $blockIndex failed: $e');
    }
  }
}
