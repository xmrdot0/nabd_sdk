import 'package:flutter/foundation.dart';

/// How much the SDK prints. Release builds never print, whatever the level.
enum NabdLogLevel {
  /// Nothing.
  off,

  /// Problems, such as an event that was dropped. The default.
  info,

  /// Also one line for everything that is recorded (names only).
  debug,
}

NabdLogLevel nabdLogLevel = NabdLogLevel.info;

/// Debug-only logging. Never pass personal data to this.
void nabdLog(String message) {
  if (kDebugMode && nabdLogLevel != NabdLogLevel.off) {
    debugPrint('[Nabd] $message');
  }
}

/// Like [nabdLog], for the [NabdLogLevel.debug] level only.
void nabdDebug(String message) {
  if (kDebugMode && nabdLogLevel == NabdLogLevel.debug) {
    debugPrint('[Nabd] $message');
  }
}
