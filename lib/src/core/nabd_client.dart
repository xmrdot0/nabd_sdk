import 'dart:math';

import '../backend/nabd_backend.dart';
import 'log.dart';
import 'record.dart';
import 'storage.dart';
import 'validation.dart';

/// The SDK's rules: who the user is and what gets sent.
///
/// Knows nothing about Firebase.
class NabdClient {
  NabdClient({
    required this._backend,
    required this._storage,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _identity = _storage.read(PreferencesStorage.identityKey);
    _anonId = _storage.read(PreferencesStorage.anonIdKey) ?? _newAnonId();
  }

  final NabdBackend _backend;
  final NabdStorage _storage;
  final DateTime Function() _clock;
  final Random _random = Random.secure();

  late String _anonId;
  String? _identity;

  String get anonId => _anonId;
  String? get identity => _identity;

  void onUserLogin(Map<String, Object?> profile) {
    final identity = parseIdentity(profile['Identity']);
    if (identity == null) {
      // Without it, this data could be attached to the wrong person.
      nabdLog('onUserLogin ignored: "Identity" is missing or invalid.');
      return;
    }

    // Another account on the same device must not inherit the history.
    if (_identity != null && _identity != identity) _anonId = _newAnonId();
    _identity = identity;
    _storage.write(PreferencesStorage.identityKey, identity);

    _send(
      NabdRecordType.login,
      props: cleanProperties(
        Map.of(profile)..remove('Identity'),
        maxCount: maxProfileProperties,
        allowLists: true,
      ),
    );
  }

  void logEvent(String name, [Map<String, Object?> properties = const {}]) {
    if (!isValidEventName(name)) {
      nabdLog('Event "$name" dropped: invalid name.');
      return;
    }
    _send(
      NabdRecordType.event,
      name: name,
      props: cleanProperties(properties, maxCount: maxEventProperties),
    );
  }

  void logout() {
    if (_identity == null) return;
    _identity = null;
    _storage.write(PreferencesStorage.identityKey, null);
    _anonId = _newAnonId();
  }

  void _send(
    NabdRecordType type, {
    String? name,
    Map<String, Object> props = const {},
  }) {
    _backend.send(
      NabdRecord(
        id: _randomId(),
        type: type,
        name: name,
        ts: _clock().toUtc(),
        anonId: _anonId,
        identity: _identity,
        props: props,
      ),
    );
  }

  String _newAnonId() {
    final id = 'a-${_randomId()}';
    _storage.write(PreferencesStorage.anonIdKey, id);
    return id;
  }

  /// 128 random bits as 32 hex characters.
  String _randomId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
