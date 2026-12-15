import 'package:shared_preferences/shared_preferences.dart';

/// The little the SDK has to remember between app launches.
abstract interface class NabdStorage {
  String? read(String key);

  /// A null [value] removes the key. Later reads see the change immediately.
  void write(String key, String? value);
}

class PreferencesStorage implements NabdStorage {
  PreferencesStorage._(this._preferences);

  static const anonIdKey = 'nabd.anonId';
  static const identityKey = 'nabd.identity';
  static const deviceIdKey = 'nabd.deviceId';
  static const optOutKey = 'nabd.optOut'; // 'all' or 'system'
  static const eventLogKey = 'nabd.eventLog';
  static const profileKey = 'nabd.profile';
  static const statsKey = 'nabd.stats';
  static const pushTokenKey = 'nabd.pushToken';
  static const utmKey = 'nabd.utm';
  static const configKey = 'nabd.config';
  static const configFetchedKey = 'nabd.configFetched';
  static const campaignsKey = 'nabd.campaigns';
  static const shownKey = 'nabd.shown';
  static const inboxKey = 'nabd.inbox';

  static Future<PreferencesStorage> load() async {
    return PreferencesStorage._(
      await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(
          allowList: {
            anonIdKey,
            identityKey,
            deviceIdKey,
            optOutKey,
            eventLogKey,
            profileKey,
            statsKey,
            pushTokenKey,
            utmKey,
            configKey,
            configFetchedKey,
            campaignsKey,
            shownKey,
            inboxKey,
          },
        ),
      ),
    );
  }

  final SharedPreferencesWithCache _preferences;

  @override
  String? read(String key) => _preferences.getString(key);

  @override
  void write(String key, String? value) {
    if (value == null) {
      _preferences.remove(key);
    } else {
      _preferences.setString(key, value);
    }
  }
}
