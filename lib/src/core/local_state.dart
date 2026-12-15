import 'dart:convert';

import 'storage.dart';

/// What the app asked about an event, kept on the device.
class NabdEventLog {
  const NabdEventLog({
    required this.count,
    required this.firstTime,
    required this.lastTime,
  });

  final int count;
  final DateTime firstTime;
  final DateTime lastTime;
}

const _maxLoggedEvents = 200;

/// Numbers the SDK keeps about this install: event counts, launches, visits.
/// Stored as small JSON values, because the preferences store takes strings.
class NabdLocalState {
  NabdLocalState(this._storage) {
    _events = _decodeMap(_storage.read(PreferencesStorage.eventLogKey));
    _stats = _decodeMap(_storage.read(PreferencesStorage.statsKey));
    _profile = _decodeMap(_storage.read(PreferencesStorage.profileKey));
  }

  final NabdStorage _storage;
  late final Map<String, Object?> _events;
  late final Map<String, Object?> _stats;
  late Map<String, Object?> _profile;

  // ---- Event log

  void countEvent(String name, DateTime now) {
    final ms = now.millisecondsSinceEpoch;
    final old = _events[name];
    if (old is List && old.length == 3) {
      _events[name] = [(old[0] as int) + 1, old[1], ms];
    } else if (_events.length < _maxLoggedEvents) {
      _events[name] = [1, ms, ms];
    } else {
      return;
    }
    _storage.write(PreferencesStorage.eventLogKey, jsonEncode(_events));
  }

  NabdEventLog? eventLog(String name) => _toLog(_events[name]);

  Map<String, NabdEventLog> eventHistory() => {
    for (final MapEntry(:key, :value) in _events.entries) key: ?_toLog(value),
  };

  static NabdEventLog? _toLog(Object? value) {
    if (value is! List || value.length != 3) return null;
    return NabdEventLog(
      count: value[0] as int,
      firstTime: DateTime.fromMillisecondsSinceEpoch(value[1] as int),
      lastTime: DateTime.fromMillisecondsSinceEpoch(value[2] as int),
    );
  }

  // ---- Launches and visits

  int get launches => (_stats['launches'] as int?) ?? 0;
  int get visits => (_stats['visits'] as int?) ?? 0;
  DateTime? get lastVisit => _time('lastVisit');
  DateTime? get previousVisit => _time('prevVisit');
  DateTime? get lastActivity => _time('activity');

  DateTime? _time(String key) {
    final ms = _stats[key];
    return ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  void countLaunch() => _setStats({'launches': launches + 1});

  /// A new visit (session) starts now.
  void startVisit(DateTime now) {
    final last = _stats['lastVisit'];
    _setStats({
      'visits': visits + 1,
      'prevVisit': ?last,
      'lastVisit': now.millisecondsSinceEpoch,
      'activity': now.millisecondsSinceEpoch,
    });
  }

  void touch(DateTime now) =>
      _setStats({'activity': now.millisecondsSinceEpoch});

  void _setStats(Map<String, Object?> changes) {
    _stats.addAll(changes);
    _storage.write(PreferencesStorage.statsKey, jsonEncode(_stats));
  }

  // ---- Profile as the app last set it

  Object? profileValue(String key) => _profile[key];

  void setProfile(Map<String, Object?> values) {
    _profile = {..._profile, ...values};
    _saveProfile();
  }

  void replaceProfile(Map<String, Object?> values) {
    _profile = {...values};
    _saveProfile();
  }

  void removeProfileKey(String key) {
    _profile.remove(key);
    _saveProfile();
  }

  void _saveProfile() {
    final encoded = jsonEncode(
      _profile,
      toEncodable: (value) =>
          value is DateTime ? value.toUtc().toIso8601String() : '$value',
    );
    // A cap, so a huge profile cannot bloat the preferences file.
    if (encoded.length <= 64 * 1024) {
      _storage.write(PreferencesStorage.profileKey, encoded);
    }
  }

  static Map<String, Object?> _decodeMap(String? json) {
    if (json == null) return {};
    try {
      final decoded = jsonDecode(json);
      return decoded is Map ? Map<String, Object?>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }
}
