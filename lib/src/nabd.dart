import 'package:flutter/foundation.dart';

import 'backend/firebase_config.dart';
import 'backend/firestore_backend.dart';
import 'core/log.dart';
import 'core/nabd_client.dart';
import 'core/storage.dart';

/// Where the data is hosted. Ignored in phase 0, part of the final API.
enum NabdRegion { ksa, eu }

/// Entry point of the SDK.
///
/// No method here ever throws: a problem inside the SDK must not crash the
/// host app. Problems are printed in debug builds.
abstract final class Nabd {
  static Future<NabdClient?>? _client;

  /// Call once, after `WidgetsFlutterBinding.ensureInitialized()`.
  ///
  /// Awaiting it is optional: calls made before it completes run afterwards,
  /// in the order they were made.
  static Future<void> init({
    required String accountId,
    required String token, // Not verified until there is a server (phase 1).
    NabdRegion region = NabdRegion.ksa,
  }) {
    return _client ??= _connect(accountId);
  }

  /// Identifies the user. Call on login and sign-up only.
  ///
  /// [profile] must contain `Identity`, your own ID for this user.
  static Future<void> onUserLogin(Map<String, Object?> profile) {
    final copy = Map.of(profile);
    return _run((client) => client.onUserLogin(copy));
  }

  /// Records something the user did.
  static Future<void> logEvent(
    String name, [
    Map<String, Object?> properties = const {},
  ]) {
    final copy = Map.of(properties);
    return _run((client) => client.logEvent(name, copy));
  }

  /// Call when the user logs out. Later events go to a new anonymous profile.
  static Future<void> logout() => _run((client) => client.logout());

  /// Replaces the real connection in tests. Pass null to reset.
  @visibleForTesting
  static set clientForTesting(Future<NabdClient?>? client) => _client = client;

  static Future<NabdClient?> _connect(String accountId) async {
    try {
      final options = nabdFirebaseOptions();
      if (options == null) {
        nabdLog('Firebase is not configured, so nothing will be recorded.');
        return null;
      }
      return NabdClient(
        backend: await FirestoreBackend.connect(options, accountId: accountId),
        storage: await PreferencesStorage.load(),
      );
    } catch (error) {
      nabdLog('init failed: $error');
      return null;
    }
  }

  static Future<void> _run(void Function(NabdClient client) action) async {
    final pending = _client;
    if (pending == null) {
      nabdLog('Call Nabd.init() first. This call was ignored.');
      return;
    }
    try {
      final client = await pending;
      if (client != null) action(client);
    } catch (error) {
      nabdLog('call failed: $error');
    }
  }
}
