import 'package:flutter/foundation.dart';

/// Debug-only logging. Never pass personal data to this.
void nabdLog(String message) {
  if (kDebugMode) debugPrint('[Nabd] $message');
}
