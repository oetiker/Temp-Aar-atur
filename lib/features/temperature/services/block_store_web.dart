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
/// tries to open the database again. An open that never answers is given up
/// after [openTimeout]; the store then stays unavailable for the session. The
/// same holds for deleting a database that lacks the store.
class WebBlockStore implements BlockStore {
  /// [indexedDb], [version] and [openTimeout] exist for tests only.
  WebBlockStore({
    web.IDBFactory Function()? indexedDb,
    this._version = _dbVersion,
    this._openTimeout = const Duration(seconds: 5),
  }) : _indexedDb = indexedDb ?? (() => web.window.indexedDB);

  final web.IDBFactory Function() _indexedDb;
  final int _version;
  final Duration _openTimeout;
  Future<web.IDBDatabase?>? _db;
  bool _unavailable = false;

  Future<web.IDBDatabase?> _open() {
    if (_unavailable) return Future.value(null);
    return _db ??= _openChecked().then((db) {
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

  /// Opens the database; if it exists without the `blocks` store, deletes it
  /// and opens it once more.
  Future<web.IDBDatabase?> _openChecked() async {
    var result = await _openOnce();
    if (result.missingStore) {
      if (!await _deleteDatabase()) return null;
      result = await _openOnce();
      if (result.missingStore) return null;
    }
    return result.db;
  }

  Future<({web.IDBDatabase? db, bool missingStore})> _openOnce() {
    final completer = Completer<({web.IDBDatabase? db, bool missingStore})>();
    Timer? timer;
    void finish(web.IDBDatabase? db, {bool missingStore = false}) {
      timer?.cancel();
      if (!completer.isCompleted) {
        completer.complete((db: db, missingStore: missingStore));
      }
    }

    void fail(String why) {
      debugPrint('WebBlockStore: cannot open IndexedDB: $why');
      finish(null);
    }

    try {
      final request = _indexedDb().open(_dbName, _version);
      timer = Timer(_openTimeout, () {
        _unavailable = true;
        fail('no answer within $_openTimeout');
      });
      request.onupgradeneeded = ((web.Event _) {
        try {
          final db = request.result as web.IDBDatabase;
          if (!db.objectStoreNames.contains(_storeName)) {
            db.createObjectStore(_storeName);
          }
        } catch (e) {
          // Do not commit a database without the store.
          try {
            request.transaction?.abort();
          } catch (_) {}
          fail('upgrade: $e');
        }
      }).toJS;
      request.onsuccess = ((web.Event _) {
        final db = request.result as web.IDBDatabase;
        if (completer.isCompleted) {
          db.close(); // answered too late: do not leak the connection
        } else if (!db.objectStoreNames.contains(_storeName)) {
          db.close();
          finish(null, missingStore: true);
        } else {
          finish(db);
        }
      }).toJS;
      request.onerror = ((web.Event _) => fail('error')).toJS;
      request.onblocked = ((web.Event _) => fail('blocked')).toJS;
    } catch (e) {
      fail('$e');
    }
    return completer.future;
  }

  /// Deletes the database; false if the delete got no answer within
  /// [openTimeout], which leaves the store unavailable for the session.
  Future<bool> _deleteDatabase() {
    final completer = Completer<bool>();
    Timer? timer;
    void done([web.Event? _]) {
      timer?.cancel();
      if (!completer.isCompleted) completer.complete(true);
    }

    try {
      final request = _indexedDb().deleteDatabase(_dbName);
      timer = Timer(_openTimeout, () {
        if (completer.isCompleted) return;
        debugPrint('WebBlockStore: delete got no answer within $_openTimeout');
        _unavailable = true;
        completer.complete(false);
      });
      request.onsuccess = done.toJS;
      request.onerror = done.toJS;
      request.onblocked = done.toJS;
    } catch (e) {
      debugPrint('WebBlockStore: cannot delete IndexedDB: $e');
      done();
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
