import 'block_store.dart';

/// Fallback for platforms with neither dart:io nor dart:js_interop.
BlockStore createBlockStore() => MemoryBlockStore();
