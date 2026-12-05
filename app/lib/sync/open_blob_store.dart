import 'disk_blob_store_stub.dart' if (dart.library.io) 'disk_blob_store.dart' as impl;
import 'blob_store.dart';

export 'blob_store.dart';

Future<BlobStore> openDefaultBlobStore() => impl.openDefaultBlobStore();
