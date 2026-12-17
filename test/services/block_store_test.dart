@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/block_store.dart';
import 'package:temp_aar_ature/features/temperature/services/block_store_io.dart'
    hide createBlockStore;
import 'package:temp_aar_ature/features/temperature/services/block_store_factory.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('block_store_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final stores = <String, BlockStore Function()>{
    'MemoryBlockStore': () => MemoryBlockStore(),
    'IoBlockStore': () => IoBlockStore(directory: () async => tmp),
  };

  for (final entry in stores.entries) {
    group(entry.key, () {
      test('read of an unknown block is null', () async {
        expect(await entry.value().read(7), isNull);
      });

      test('write then read returns the same bytes', () async {
        final store = entry.value();
        await store.write(3, Uint8List.fromList([1, 2, 3, 255]));
        expect(await store.read(3), [1, 2, 3, 255]);
        expect(await store.read(4), isNull);
      });

      test('a second write replaces the first', () async {
        final store = entry.value();
        await store.write(3, Uint8List.fromList([1, 2, 3, 4, 5]));
        await store.write(3, Uint8List.fromList([9]));
        expect(await store.read(3), [9]);
      });

      test('concurrent writes of one block leave one intact value', () async {
        final store = entry.value();
        final a = Uint8List.fromList(List.filled(5000, 1));
        final b = Uint8List.fromList(List.filled(7000, 2));
        await Future.wait([store.write(1, a), store.write(1, b)]);
        final read = await store.read(1);
        expect(read, anyOf(equals(a), equals(b)));
      });
    });
  }

  group('IoBlockStore failures', () {
    test(
      'on an unwritable directory: write does not throw, read is null',
      () async {
        final file = File('${tmp.path}/plain')..createSync();
        final store = IoBlockStore(
          directory: () async => Directory('${file.path}/x'),
        );
        await store.write(1, Uint8List.fromList([1]));
        expect(await store.read(1), isNull);
      },
    );

    test('when the directory cannot be determined: nothing throws', () async {
      final store = IoBlockStore(directory: () async => throw StateError('no'));
      await store.write(1, Uint8List.fromList([1]));
      expect(await store.read(1), isNull);
    });

    test('leaves no .tmp file after write', () async {
      final store = IoBlockStore(directory: () async => tmp);
      await store.write(5, Uint8List.fromList([1, 2]));
      await store.write(5, Uint8List.fromList([3]));
      final names = tmp.listSync().map((e) => e.uri.pathSegments.last).toList();
      expect(names, ['5.bin']);
    });
  });

  test('the factory resolves to the file store on the VM', () {
    expect(createBlockStore(), isA<IoBlockStore>());
  });
}
