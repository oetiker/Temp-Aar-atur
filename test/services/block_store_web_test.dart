@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/block_store_web.dart'
    hide createBlockStore;
import 'package:temp_aar_ature/features/temperature/services/block_store_factory.dart'
    as store_factory;
import 'package:web/web.dart' as web;

const _db = 'temperaare';

Future<void> _deleteDb() {
  final done = Completer<void>();
  final request = web.window.indexedDB.deleteDatabase(_db);
  void finish(web.Event _) {
    if (!done.isCompleted) done.complete();
  }

  request.onsuccess = finish.toJS;
  request.onerror = finish.toJS;
  request.onblocked = finish.toJS;
  return done.future;
}

/// Opens the test database directly; [withStore] creates the `blocks` store.
Future<web.IDBDatabase> _rawOpen(int version, {required bool withStore}) {
  final done = Completer<web.IDBDatabase>();
  final request = web.window.indexedDB.open(_db, version);
  request.onupgradeneeded = ((web.Event _) {
    if (withStore) {
      (request.result as web.IDBDatabase).createObjectStore('blocks');
    }
  }).toJS;
  request.onsuccess = ((web.Event _) {
    done.complete(request.result as web.IDBDatabase);
  }).toJS;
  request.onerror = ((web.Event _) => done.completeError('open failed')).toJS;
  return done.future;
}

/// An IDBFactory whose open() returns a request that never fires an event.
({web.IDBFactory factory, int Function() opens}) _silentFactory() {
  var opens = 0;
  final object = JSObject();
  object.setProperty(
    'open'.toJS,
    ((JSAny? name, JSAny? version) {
      opens++;
      return JSObject();
    }).toJS,
  );
  return (factory: object as web.IDBFactory, opens: () => opens);
}

/// An IDBFactory that opens the real database but whose deleteDatabase()
/// returns a request that never fires an event.
({web.IDBFactory factory, int Function() opens}) _silentDeleteFactory() {
  var opens = 0;
  final object = JSObject();
  object.setProperty(
    'open'.toJS,
    ((JSString name, JSNumber version) {
      opens++;
      return web.window.indexedDB.open(name.toDart, version.toDartInt);
    }).toJS,
  );
  object.setProperty('deleteDatabase'.toJS, ((JSAny? name) => JSObject()).toJS);
  return (factory: object as web.IDBFactory, opens: () => opens);
}

/// Typed to return a JS value so it can back a JS function.
JSAny? _throwBoom() => throw StateError('boom');

void main() {
  setUp(_deleteDb);
  tearDown(_deleteDb);

  test('read of an unknown block is null', () async {
    expect(await WebBlockStore().read(987654), isNull);
  });

  test('write then read returns the same bytes', () async {
    final store = WebBlockStore();
    await store.write(11, Uint8List.fromList([1, 2, 3, 255]));
    expect(await store.read(11), [1, 2, 3, 255]);
  });

  test('a second write replaces the first', () async {
    final store = WebBlockStore();
    await store.write(12, Uint8List.fromList([1, 2, 3, 4, 5]));
    await store.write(12, Uint8List.fromList([9]));
    expect(await store.read(12), [9]);
  });

  test('concurrent writes of one block leave one intact value', () async {
    final store = WebBlockStore();
    final a = Uint8List.fromList(List.filled(5000, 1));
    final b = Uint8List.fromList(List.filled(7000, 2));
    await Future.wait([store.write(13, a), store.write(13, b)]);
    expect(await store.read(13), anyOf(equals(a), equals(b)));
  });

  test('a second store instance sees persisted data', () async {
    await WebBlockStore().write(14, Uint8List.fromList([4, 2]));
    expect(await WebBlockStore().read(14), [4, 2]);
  });

  test('the factory resolves to the web store', () {
    expect(store_factory.createBlockStore(), isA<WebBlockStore>());
  });

  group('storage unavailable', () {
    test(
      'a newer database version (VersionError): null, write completes',
      () async {
        (await _rawOpen(2, withStore: true)).close();
        final store = WebBlockStore();
        expect(await store.read(1), isNull);
        await store.write(1, Uint8List.fromList([1]));
        expect(await store.read(1), isNull);
      },
    );

    test('a database without the blocks store is recreated', () async {
      (await _rawOpen(1, withStore: false)).close();
      final store = WebBlockStore();
      await store.write(1, Uint8List.fromList([7]));
      expect(await store.read(1), [7]);
    });

    test('indexedDB access throwing: null, write completes', () async {
      final store = WebBlockStore(indexedDb: () => throw StateError('no idb'));
      expect(await store.read(1), isNull);
      await store.write(1, Uint8List.fromList([1]));
    });

    test('open throwing synchronously: null, write completes', () async {
      final object = JSObject();
      object.setProperty(
        'open'.toJS,
        ((JSAny? n, JSAny? v) => _throwBoom()).toJS,
      );
      final store = WebBlockStore(indexedDb: () => object as web.IDBFactory);
      expect(await store.read(1), isNull);
      await store.write(1, Uint8List.fromList([1]));
    });

    test(
      'blocked open: null, and a late success closes the connection',
      () async {
        final holder = await _rawOpen(1, withStore: true); // no versionchange
        final store = WebBlockStore(
          version: 2,
          openTimeout: const Duration(milliseconds: 300),
        );
        expect(await store.read(1), isNull);
        await store.write(1, Uint8List.fromList([1]));
        // Release the old connection: the pending upgrade now succeeds and
        // must close itself, or this delete would stay blocked.
        holder.close();
        final deleted = Completer<bool>();
        final request = web.window.indexedDB.deleteDatabase(_db);
        request.onsuccess = ((web.Event _) => deleted.complete(true)).toJS;
        request.onblocked = ((web.Event _) => deleted.complete(false)).toJS;
        expect(await deleted.future, isTrue);
      },
    );

    test(
      'an open that never answers times out once, then stays null',
      () async {
        final silent = _silentFactory();
        final store = WebBlockStore(
          indexedDb: () => silent.factory,
          openTimeout: const Duration(milliseconds: 50),
        );
        expect(await store.read(1), isNull);
        await store.write(1, Uint8List.fromList([1]));
        expect(await store.read(1), isNull);
        expect(silent.opens(), 1);
      },
    );

    test(
      'a delete that never answers times out, then the store stays null',
      () async {
        (await _rawOpen(1, withStore: false)).close();
        final silent = _silentDeleteFactory();
        final store = WebBlockStore(
          indexedDb: () => silent.factory,
          openTimeout: const Duration(milliseconds: 50),
        );
        expect(await store.read(1), isNull);
        await store.write(1, Uint8List.fromList([1]));
        expect(await store.read(1), isNull);
        expect(silent.opens(), 1);
      },
    );
  });
}
