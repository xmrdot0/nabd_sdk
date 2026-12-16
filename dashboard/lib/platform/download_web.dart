import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool downloadCsv(String name, String content) {
  // The mark tells Excel the file is UTF-8, so Arabic text stays readable.
  final blob = web.Blob(
    ['﻿$content'.toJS].toJS,
    web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..click();
  web.URL.revokeObjectURL(url);
  return true;
}
