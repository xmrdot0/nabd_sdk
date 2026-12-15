import 'dart:convert';

import '../core/storage.dart';

/// A value the dashboard can change without a new app release.
typedef NabdConfigValue = Object; // String, num or bool

const _maxConfigValues = 100;

/// One experiment: devices are split into variants by weight.
class NabdExperiment {
  const NabdExperiment(this.name, this.variants);

  final String name;
  final List<NabdVariant> variants;

  static NabdExperiment? parse(String name, Object? raw) {
    if (raw is! Map || raw['variants'] is! List) return null;
    final variants = [
      for (final v in raw['variants'] as List) ?NabdVariant.parse(v),
    ];
    return variants.isEmpty ? null : NabdExperiment(name, variants);
  }

  /// Always the same variant for the same device and experiment.
  NabdVariant? assign(String deviceId) {
    final total = variants.fold<int>(0, (sum, v) => sum + v.weight);
    if (total <= 0) return null;
    var point = _hash('$deviceId:$name') % total;
    for (final variant in variants) {
      if (point < variant.weight) return variant;
      point -= variant.weight;
    }
    return null;
  }
}

class NabdVariant {
  const NabdVariant(this.name, this.weight, this.values);

  final String name;
  final int weight;
  final Map<String, NabdConfigValue> values;

  static NabdVariant? parse(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final weight = raw['weight'];
    if (name is! String || weight is! int || weight < 0) return null;
    return NabdVariant(name, weight, _values(raw['values']));
  }
}

/// FNV-1a: small, stable across runs and platforms.
int _hash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(text)) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}

Map<String, NabdConfigValue> _values(Object? raw) {
  final result = <String, NabdConfigValue>{};
  if (raw is! Map) return result;
  for (final MapEntry(:key, :value) in raw.entries) {
    if (key is String &&
        (value is String || value is num || value is bool) &&
        result.length < _maxConfigValues) {
      result[key] = value as Object;
    }
  }
  return result;
}

/// What the dashboard published for this app.
class NabdRemoteSettings {
  const NabdRemoteSettings({
    this.values = const {},
    this.experiments = const [],
  });

  factory NabdRemoteSettings.parse(Map<String, Object?> data) {
    final experiments = data['experiments'];
    return NabdRemoteSettings(
      values: _values(data['values']),
      experiments: [
        if (experiments is Map)
          for (final MapEntry(:key, :value) in experiments.entries)
            if (key is String) ?NabdExperiment.parse(key, value),
      ],
    );
  }

  final Map<String, NabdConfigValue> values;
  final List<NabdExperiment> experiments;

  Map<String, Object?> toJson() => {
    'values': values,
    'experiments': {
      for (final e in experiments)
        e.name: {
          'variants': [
            for (final v in e.variants)
              {'name': v.name, 'weight': v.weight, 'values': v.values},
          ],
        },
    },
  };
}

/// Feature flags, variables and experiments, as last downloaded.
///
/// Like Firebase Remote Config: [fetch] downloads, [activate] makes it live,
/// and what was last activated is kept for the next launch.
class NabdConfig {
  NabdConfig(this._storage, {required this.deviceId}) {
    final saved = _storage.read(PreferencesStorage.configKey);
    if (saved != null) {
      try {
        final decoded = jsonDecode(saved);
        if (decoded is Map) {
          _active = NabdRemoteSettings.parse(
            Map<String, Object?>.from(decoded),
          );
        }
      } catch (_) {}
    }
    final fetched = _storage.read(PreferencesStorage.configFetchedKey);
    _lastFetch = fetched == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(int.tryParse(fetched) ?? 0);
  }

  final NabdStorage _storage;
  final String deviceId;

  var _defaults = <String, NabdConfigValue>{};
  var _active = const NabdRemoteSettings();
  NabdRemoteSettings? _fetched;
  DateTime? _lastFetch;
  Duration minimumFetchInterval = const Duration(hours: 12);

  final _listeners = <void Function()>[];

  DateTime? get lastFetchTime => _lastFetch;

  bool canFetch(DateTime now) =>
      _lastFetch == null || now.difference(_lastFetch!) >= minimumFetchInterval;

  void setDefaults(Map<String, Object?> defaults) {
    _defaults = {
      for (final MapEntry(:key, :value) in defaults.entries)
        if (value is String || value is num || value is bool)
          key: value as Object,
    };
  }

  void onFetched(NabdRemoteSettings settings, DateTime now) {
    _fetched = settings;
    _lastFetch = now;
    _storage.write(
      PreferencesStorage.configFetchedKey,
      '${now.millisecondsSinceEpoch}',
    );
  }

  /// Returns false when there was nothing new to activate.
  bool activate() {
    final fetched = _fetched;
    if (fetched == null) return false;
    _active = fetched;
    _fetched = null;
    _storage.write(PreferencesStorage.configKey, jsonEncode(_active.toJson()));
    for (final listener in List.of(_listeners)) {
      listener();
    }
    return true;
  }

  void reset() {
    _active = const NabdRemoteSettings();
    _fetched = null;
    _lastFetch = null;
    _storage.write(PreferencesStorage.configKey, null);
    _storage.write(PreferencesStorage.configFetchedKey, null);
  }

  void addListener(void Function() listener) => _listeners.add(listener);

  /// The variant this device got in each experiment.
  Map<String, String> get variants => {
    for (final e in _active.experiments) e.name: ?e.assign(deviceId)?.name,
  };

  /// A variant's value wins over the published value, which wins over the
  /// default in the app.
  Object? value(String key) {
    for (final e in _active.experiments) {
      final v = e.assign(deviceId)?.values[key];
      if (v != null) return v;
    }
    return _active.values[key] ?? _defaults[key];
  }

  Map<String, Object?> get all => {
    ..._defaults,
    ..._active.values,
    for (final e in _active.experiments) ...?e.assign(deviceId)?.values,
  };

  bool getBool(String key, bool fallback) {
    final v = value(key);
    if (v is bool) return v;
    if (v is String) {
      return v == 'true' ? true : (v == 'false' ? false : fallback);
    }
    return fallback;
  }

  String getString(String key, String fallback) {
    final v = value(key);
    return v == null ? fallback : '$v';
  }

  num getNumber(String key, num fallback) {
    final v = value(key);
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? fallback;
    return fallback;
  }
}
