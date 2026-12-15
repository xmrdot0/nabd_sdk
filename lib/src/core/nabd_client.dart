import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../backend/nabd_backend.dart';
import 'device_info.dart';
import 'local_state.dart';
import 'log.dart';
import 'record.dart';
import 'storage.dart';
import 'validation.dart';

/// A visit ends after this long without activity, like most analytics tools.
const sessionTimeout = Duration(minutes: 20);

/// Where a user came from, as the app reported it.
typedef NabdUtm = ({String? source, String? medium, String? campaign});

/// The SDK's rules: who the user is and what gets sent.
///
/// Knows nothing about Firebase.
class NabdClient {
  NabdClient({
    required this._backend,
    required this._storage,
    required this.device,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _identity = _storage.read(PreferencesStorage.identityKey);
    _anonId = _storage.read(PreferencesStorage.anonIdKey) ?? _newAnonId();
    _deviceId = _storage.read(PreferencesStorage.deviceIdKey) ?? _newDeviceId();
    _optOut = _storage.read(PreferencesStorage.optOutKey);
    _pushToken = _storage.read(PreferencesStorage.pushTokenKey);
    _state = NabdLocalState(_storage);
  }

  final NabdBackend _backend;
  final NabdStorage _storage;
  final DateTime Function() _clock;
  final Random _random = Random.secure();

  final NabdDeviceInfo device;

  /// For the engagement layer, which shares this client's backend and storage.
  NabdBackend get backendForEngage => _backend;
  NabdStorage get storageForEngage => _storage;

  late String _anonId;
  late final String _deviceId;
  late final NabdLocalState _state;
  String? _identity;

  /// null: sending. 'all': nothing is recorded. 'system': only events the SDK
  /// makes itself (app launched and the like) are recorded.
  String? _optOut;
  String? _pushToken;
  String? _sessionId;
  DateTime? _sessionStart;
  int _screens = 0;
  DateTime? _lastTouchSaved;
  ({double lat, double lng})? _pendingLocation;

  /// Called after every event is recorded, so that campaigns can react.
  void Function(String name, Map<String, Object> props)? onEvent;

  String get anonId => _anonId;
  String get deviceId => _deviceId;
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
    final switched = _identity != null && _identity != identity;
    _identity = identity;
    _storage.write(PreferencesStorage.identityKey, identity);

    final props = cleanProperties(
      Map.of(profile)..remove('Identity'),
      maxCount: maxProfileProperties,
      allowLists: true,
    );
    if (switched) {
      _state.replaceProfile(props);
    } else {
      _state.setProfile(props);
    }
    _send(NabdRecordType.login, props: props);
  }

  /// Same as [recordEvent].
  void logEvent(String name, [Map<String, Object?> properties = const {}]) =>
      recordEvent(name, properties);

  /// Records something the user did.
  void recordEvent(String name, [Map<String, Object?> properties = const {}]) {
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

  /// A purchase: [details] for the whole order, [items] for what was in it.
  void recordChargedEvent(
    Map<String, Object?> details,
    List<Map<String, Object?>> items,
  ) {
    _send(
      NabdRecordType.event,
      name: chargedEventName,
      props: cleanProperties(details, maxCount: maxEventProperties),
      items: cleanItems(items),
    );
  }

  void recordScreenView(String screenName) {
    final name = screenName.trim();
    if (name.isEmpty || name.length > maxNameLength) {
      nabdLog('Screen view dropped: invalid name.');
      return;
    }
    _screens++;
    _send(
      NabdRecordType.event,
      name: screenViewedEventName,
      props: {'Screen Name': name},
    );
  }

  void logout() {
    if (_identity == null) return;
    _identity = null;
    _storage.write(PreferencesStorage.identityKey, null);
    _anonId = _newAnonId();
    _state.replaceProfile(const {});
    // Tells the server that this phone now belongs to the new anonymous
    // profile, so a push for the user who left is not delivered to it.
    if (_pushToken != null) _send(NabdRecordType.profile);
  }

  // ---- Profile

  void profileSet(Map<String, Object?> values) {
    final props = cleanProperties(
      Map.of(values)..remove('Identity'),
      maxCount: maxProfileProperties,
      allowLists: true,
    );
    if (props.isEmpty) return;
    _state.setProfile(props);
    _send(NabdRecordType.profile, props: props);
  }

  void profileRemoveValueForKey(String key) {
    if (!isValidPropertyKey(key)) return;
    _state.removeProfileKey(key);
    _profileOp(NabdProfileOp(NabdProfileOpKind.remove, key));
  }

  void profileSetMultiValues(String key, List<Object?> values) {
    final list = cleanStringList(values);
    if (!isValidPropertyKey(key) || list == null) {
      nabdLog('Profile list "$key" dropped: unsupported name or values.');
      return;
    }
    _state.setProfile({key: list});
    _profileOp(NabdProfileOp(NabdProfileOpKind.replaceList, key, list));
  }

  void profileAddMultiValues(String key, List<Object?> values) {
    final list = cleanStringList(values);
    if (!isValidPropertyKey(key) || list == null) {
      nabdLog('Profile list "$key" dropped: unsupported name or values.');
      return;
    }
    final now = _stringList(_state.profileValue(key));
    _state.setProfile({
      key: [
        ...now,
        for (final v in list)
          if (!now.contains(v)) v,
      ],
    });
    _profileOp(NabdProfileOp(NabdProfileOpKind.addToList, key, list));
  }

  void profileRemoveMultiValues(String key, List<Object?> values) {
    final list = cleanStringList(values);
    if (!isValidPropertyKey(key) || list == null) {
      nabdLog('Profile list "$key" dropped: unsupported name or values.');
      return;
    }
    _state.setProfile({
      key: [
        for (final v in _stringList(_state.profileValue(key)))
          if (!list.contains(v)) v,
      ],
    });
    _profileOp(NabdProfileOp(NabdProfileOpKind.removeFromList, key, list));
  }

  /// Adds [amount], which may be negative, to a number property.
  void profileIncrementValue(String key, num amount) {
    if (!isValidPropertyKey(key) || !amount.isFinite) {
      nabdLog('Profile number "$key" dropped: unsupported name or value.');
      return;
    }
    final now = _state.profileValue(key);
    _state.setProfile({key: (now is num ? now : 0) + amount});
    _profileOp(NabdProfileOp(NabdProfileOpKind.increment, key, amount));
  }

  /// The value this app last set, from this device. Never read from the server.
  Object? profileGetProperty(String key) => _state.profileValue(key);

  void _profileOp(NabdProfileOp op) {
    _send(NabdRecordType.profile, profileOps: [op]);
  }

  static List<String> _stringList(Object? value) =>
      value is List ? value.whereType<String>().toList() : <String>[];

  // ---- Settings

  /// Stops recording. With [allowSystemEvents], events the SDK makes itself,
  /// such as the app being launched, still go out.
  void setOptOut(bool optOut, [bool allowSystemEvents = false]) {
    _optOut = optOut ? (allowSystemEvents ? 'system' : 'all') : null;
    _storage.write(PreferencesStorage.optOutKey, _optOut);
  }

  bool get isOptedOut => _optOut != null;

  void setOffline(bool offline) => _backend.setOffline(offline);

  void setLocation(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      nabdLog('Location dropped: out of range.');
      return;
    }
    _pendingLocation = (lat: latitude, lng: longitude);
    _send(NabdRecordType.profile);
  }

  void setPushToken(String token) {
    final clean = token.trim();
    if (clean.isEmpty || clean.length > maxPushTokenLength) {
      nabdLog('Push token dropped: empty or too long.');
      return;
    }
    _pushToken = clean;
    _storage.write(PreferencesStorage.pushTokenKey, clean);
    _send(NabdRecordType.profile);
  }

  /// Call with the data of a push the user opened. Records a click for the
  /// campaign the dashboard sent it from. Ignores pushes from elsewhere.
  void pushNotificationClicked(Map<String, Object?> data) =>
      _recordPush('Notification Clicked', data);

  /// Call with the data of a push the app received or showed.
  void pushNotificationViewed(Map<String, Object?> data) =>
      _recordPush('Notification Viewed', data);

  void _recordPush(String event, Map<String, Object?> data) {
    final id = data['nabdCampaignId'];
    if (id is! String || id.isEmpty || id.length > 128) return;
    recordEvent(event, {'campaignId': id, 'channel': 'push'});
  }

  /// Where this install came from, such as the campaign link that was clicked.
  void pushInstallReferrer({String? source, String? medium, String? campaign}) {
    final utm = <String, Object>{
      'utm_source': ?_short(source),
      'utm_medium': ?_short(medium),
      'utm_campaign': ?_short(campaign),
    };
    if (utm.isEmpty) return;
    _storage.write(PreferencesStorage.utmKey, jsonEncode(utm));
    _send(NabdRecordType.event, name: utmVisitedEventName, props: utm);
  }

  static String? _short(String? value) {
    final v = value?.trim();
    return v == null || v.isEmpty || v.length > maxStringLength ? null : v;
  }

  // ---- Visits

  /// Call once per app launch.
  void start() {
    _state.countLaunch();
    touch();
  }

  /// Call when the app comes back to the foreground. A visit that has been
  /// idle for [sessionTimeout] ends and a new one starts.
  void touch() {
    final now = _clock();
    final last = _state.lastActivity;
    if (_sessionId == null ||
        last == null ||
        now.difference(last) > sessionTimeout) {
      _sessionId = _randomId();
      _sessionStart = now;
      _screens = 0;
      _state.startVisit(now);
      _send(NabdRecordType.event, name: appLaunchedEventName, system: true);
    } else {
      _state.touch(now);
    }
    _lastTouchSaved = now;
  }

  // ---- What a campaign's rule can ask about

  /// `profile.Plan`, `event.Buy.count`, `visits`, `device.os`, `app.version`...
  Object? lookup(String field) {
    switch (field) {
      case 'visits':
        return _state.visits;
      case 'launches':
        return _state.launches;
      case 'loggedIn':
        return _identity != null;
      case 'device.os':
        return device.os;
      case 'device.osVersion':
        return device.osVersion;
      case 'device.model':
        return device.model;
      case 'device.brand':
        return device.brand;
      case 'device.language':
        return device.language;
      case 'device.physical':
        return device.isPhysical;
      case 'app.version':
        return device.appVersion;
      case 'app.build':
        return device.appBuild;
    }
    if (field.startsWith('profile.')) {
      return _state.profileValue(field.substring('profile.'.length));
    }
    if (field.startsWith('event.') && field.endsWith('.count')) {
      final name = field.substring(
        'event.'.length,
        field.length - '.count'.length,
      );
      return _state.eventLog(name)?.count ?? 0;
    }
    return null;
  }

  // ---- What the app can ask

  NabdEventLog? eventLog(String name) => _state.eventLog(name);
  Map<String, NabdEventLog> eventHistory() => _state.eventHistory();
  int get launchCount => _state.launches;
  int get visitCount => _state.visits;
  int get screenCount => _screens;
  DateTime? get lastVisit => _state.lastVisit;
  DateTime? get previousVisit => _state.previousVisit;

  Duration get sessionElapsed {
    final start = _sessionStart;
    return start == null ? Duration.zero : _clock().difference(start);
  }

  NabdUtm get utm {
    final stored = _storage.read(PreferencesStorage.utmKey);
    Map<String, Object?> map = {};
    try {
      final decoded = stored == null ? null : jsonDecode(stored);
      if (decoded is Map) map = Map<String, Object?>.from(decoded);
    } catch (_) {}
    return (
      source: map['utm_source'] as String?,
      medium: map['utm_medium'] as String?,
      campaign: map['utm_campaign'] as String?,
    );
  }

  void _send(
    NabdRecordType type, {
    String? name,
    Map<String, Object> props = const {},
    List<NabdProfileOp> profileOps = const [],
    List<Map<String, Object>>? items,
    bool system = false,
  }) {
    final location = _pendingLocation;
    _pendingLocation = null;
    if (_optOut == 'all' || (_optOut == 'system' && !system)) {
      nabdDebug('Not recorded: opted out.');
      return;
    }
    final now = _clock();
    if (type == NabdRecordType.event && name != null) {
      _state.countEvent(name, now);
    }
    // Activity keeps the visit alive. Saved at most once a minute.
    final saved = _lastTouchSaved;
    if (saved == null || now.difference(saved) > const Duration(minutes: 1)) {
      _state.touch(now);
      _lastTouchSaved = now;
    }
    nabdDebug('Recording ${name ?? type.name}.');
    final listener = onEvent;
    if (listener != null && type == NabdRecordType.event && name != null) {
      // After sending, so a message never beats the event that caused it.
      scheduleMicrotask(() => listener(name, props));
    }
    _backend.send(
      NabdRecord(
        id: _randomId(),
        type: type,
        name: name,
        ts: now.toUtc(),
        anonId: _anonId,
        deviceId: _deviceId,
        device: device,
        identity: _identity,
        props: props,
        profileOps: profileOps,
        items: items,
        session: _sessionId,
        location: location,
        pushToken: _pushToken,
      ),
    );
  }

  String _newAnonId() {
    final id = 'a-${_randomId()}';
    _storage.write(PreferencesStorage.anonIdKey, id);
    return id;
  }

  String _newDeviceId() {
    final id = 'd-${_randomId()}';
    _storage.write(PreferencesStorage.deviceIdKey, id);
    return id;
  }

  /// 128 random bits as 32 hex characters.
  String _randomId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
