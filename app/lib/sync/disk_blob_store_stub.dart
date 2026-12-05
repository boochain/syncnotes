import 'blob_store.dart';

Future<BlobStore> openDefaultBlobStore() async => MemoryBlobStore();
