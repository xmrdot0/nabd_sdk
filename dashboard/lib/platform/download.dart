/// Saving a file, which only the web build can do.
library;

export 'download_stub.dart' if (dart.library.js_interop) 'download_web.dart';
