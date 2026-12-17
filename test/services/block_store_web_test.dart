@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/block_store_web.dart'
    hide createBlockStore;
import 'package:temp_aar_ature/features/temperature/services/block_store_factory.dart'
    as store_factory;

void main() {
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
}
