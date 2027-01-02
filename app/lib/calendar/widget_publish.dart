import 'widget_publish_stub.dart' if (dart.library.io) 'widget_publish_io.dart' as impl;

Future<void> publishWidgetSnapshot(String text) => impl.publishWidgetSnapshot(text);
