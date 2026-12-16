import 'dart:async';

import 'package:flutter/material.dart';

import 'backend/firebase_config.dart';
import 'backend/firestore_backend.dart';
import 'backend/firestore_content.dart';
import 'core/device_info.dart';
import 'core/log.dart';
import 'core/local_state.dart' show NabdEventLog;
import 'core/nabd_client.dart';
import 'core/storage.dart';
import 'core/validation.dart';
import 'engage/config.dart';
import 'engage/engage.dart';
import 'ui/in_app.dart';
import 'ui/inbox.dart';

/// Where the data is hosted. Ignored in phase 0, part of the final API.
enum NabdRegion { ksa, eu }

/// Entry point of the SDK.
///
/// No method here ever throws: a problem inside the SDK must not crash the
/// host app. Problems are printed in debug builds.
abstract final class Nabd {
  static Future<NabdClient?>? _client;
  static NabdEngage? _engage;
  static final ValueNotifier<NabdInAppMessage?> _message = ValueNotifier(null);
  static final StreamController<NabdAction> _actions =
      StreamController<NabdAction>.broadcast();

  /// Shows in-app messages. Use in `MaterialApp.builder`:
  ///
  /// ```dart
  /// builder: (context, child) => Nabd.inAppHost(child!)
  /// ```
  static Widget inAppHost(Widget child) =>
      NabdInApp(messages: _message, child: child);

  /// Buttons of in-app messages the user tapped. Your app decides what a link
  /// means: open a screen, a web page, a product.
  static Stream<NabdAction> get inAppActions => _actions.stream;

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
  static Future<void> recordEvent(
    String name, [
    Map<String, Object?> properties = const {},
  ]) {
    final copy = Map.of(properties);
    return _run((client) => client.recordEvent(name, copy));
  }

  /// Same as [recordEvent].
  static Future<void> logEvent(
    String name, [
    Map<String, Object?> properties = const {},
  ]) => recordEvent(name, properties);

  /// A purchase. [details] describe the whole order (`Amount`, `Currency`...),
  /// [items] what was in it, one map per product.
  static Future<void> recordChargedEvent(
    Map<String, Object?> details,
    List<Map<String, Object?>> items,
  ) {
    final copyDetails = Map.of(details);
    final copyItems = [for (final item in items) Map.of(item)];
    return _run((client) => client.recordChargedEvent(copyDetails, copyItems));
  }

  /// Call when the user opens a screen.
  static Future<void> recordScreenView(String screenName) =>
      _run((client) => client.recordScreenView(screenName));

  /// Call when the user logs out. Later events go to a new anonymous profile.
  static Future<void> logout() => _run((client) => client.logout());

  // ---- Profile. These change the current user, signed in or not.

  /// Sets properties on the profile without signing in anyone.
  static Future<void> profileSet(Map<String, Object?> properties) {
    final copy = Map.of(properties);
    return _run((client) => client.profileSet(copy));
  }

  static Future<void> profileRemoveValueForKey(String key) =>
      _run((client) => client.profileRemoveValueForKey(key));

  /// Replaces a list property.
  static Future<void> profileSetMultiValues(String key, List<String> values) {
    final copy = List<Object?>.of(values);
    return _run((client) => client.profileSetMultiValues(key, copy));
  }

  static Future<void> profileAddMultiValue(String key, String value) =>
      profileAddMultiValues(key, [value]);

  static Future<void> profileAddMultiValues(String key, List<String> values) {
    final copy = List<Object?>.of(values);
    return _run((client) => client.profileAddMultiValues(key, copy));
  }

  static Future<void> profileRemoveMultiValue(String key, String value) =>
      profileRemoveMultiValues(key, [value]);

  static Future<void> profileRemoveMultiValues(
    String key,
    List<String> values,
  ) {
    final copy = List<Object?>.of(values);
    return _run((client) => client.profileRemoveMultiValues(key, copy));
  }

  static Future<void> profileIncrementValue(String key, num amount) =>
      _run((client) => client.profileIncrementValue(key, amount));

  static Future<void> profileDecrementValue(String key, num amount) =>
      _run((client) => client.profileIncrementValue(key, -amount));

  /// What this app last set on the profile, from this device.
  static Future<Object?> profileGetProperty(String key) =>
      _ask(null, (client) => client.profileGetProperty(key));

  // ---- Settings

  /// Stops all recording. With [allowSystemEvents] the SDK's own events, such
  /// as the app being launched, still go out. Remembered between launches.
  static Future<void> setOptOut(
    bool optOut, [
    bool allowSystemEvents = false,
  ]) => _run((client) => client.setOptOut(optOut, allowSystemEvents));

  /// While offline nothing is sent. It is kept on the device and sent once
  /// back online. Not remembered between launches.
  static Future<void> setOffline(bool offline) =>
      _run((client) => client.setOffline(offline));

  /// What the SDK prints in debug builds. Release builds never print.
  static void setDebugLevel(NabdLogLevel level) => nabdLogLevel = level;

  /// The place the user is, as your app knows it. The SDK never asks the
  /// device for it.
  static Future<void> setLocation(double latitude, double longitude) =>
      _run((client) => client.setLocation(latitude, longitude));

  /// The device's push token, such as the one from `firebase_messaging`.
  /// Call again when it changes.
  static Future<void> setPushToken(String token) =>
      _run((client) => client.setPushToken(token));

  /// Call when the user opens a push from the dashboard, with the message's
  /// `data`. Counts the click for that campaign. Pushes from anywhere else are
  /// ignored, so it is safe to call for every push.
  static Future<void> pushNotificationClickedEvent(Map<String, Object?> data) {
    final copy = Map.of(data);
    return _run((client) => client.pushNotificationClicked(copy));
  }

  /// Call when a push from the dashboard arrives or is shown.
  static Future<void> pushNotificationViewedEvent(Map<String, Object?> data) {
    final copy = Map.of(data);
    return _run((client) => client.pushNotificationViewed(copy));
  }

  /// Same as [pushNotificationViewedEvent].
  static Future<void> processPushNotification(Map<String, Object?> data) =>
      pushNotificationViewedEvent(data);

  /// Where this install came from, such as the campaign link that was opened.
  static Future<void> pushInstallReferrer({
    String? source,
    String? medium,
    String? campaign,
  }) => _run(
    (client) => client.pushInstallReferrer(
      source: source,
      medium: medium,
      campaign: campaign,
    ),
  );

  // ---- What this device knows about the user

  /// The ID of the current anonymous profile. It changes when the user signs
  /// out or another user signs in.
  static Future<String?> getNabdId() => _ask(null, (client) => client.anonId);

  /// Random ID of this install. Stays the same across sign-ins.
  static Future<String?> getDeviceId() =>
      _ask(null, (client) => client.deviceId);

  /// How often, and when, this device recorded the event. Null if never.
  static Future<NabdEventLog?> getEventLog(String name) =>
      _ask(null, (client) => client.eventLog(name));

  static Future<int> getEventCount(String name) =>
      _ask(0, (client) => client.eventLog(name)?.count ?? 0);

  static Future<DateTime?> getEventFirstTime(String name) =>
      _ask(null, (client) => client.eventLog(name)?.firstTime);

  static Future<DateTime?> getEventLastTime(String name) =>
      _ask(null, (client) => client.eventLog(name)?.lastTime);

  /// Every event this device has recorded, by name.
  static Future<Map<String, NabdEventLog>> getEventHistory() =>
      _ask(const {}, (client) => client.eventHistory());

  /// How many times the app was launched.
  static Future<int> getAppLaunchCount() =>
      _ask(0, (client) => client.launchCount);

  /// How many visits (sessions) the user has had.
  static Future<int> getTotalVisits() => _ask(0, (client) => client.visitCount);

  static Future<DateTime?> getLastVisitTime() =>
      _ask(null, (client) => client.lastVisit);

  static Future<DateTime?> getPreviousVisitTime() =>
      _ask(null, (client) => client.previousVisit);

  /// Screens viewed in this visit.
  static Future<int> getScreenCount() =>
      _ask(0, (client) => client.screenCount);

  /// How long this visit has lasted.
  static Future<Duration> getSessionElapsed() =>
      _ask(Duration.zero, (client) => client.sessionElapsed);

  static Future<NabdUtm?> getUtmDetails() => _ask(null, (client) => client.utm);

  /// Replaces the real connection in tests. Pass null to reset.
  @visibleForTesting
  static set clientForTesting(Future<NabdClient?>? client) {
    _client = client;
    _engage = null;
  }

  static Future<NabdClient?> _connect(String accountId) async {
    try {
      if (!isValidAccountId(accountId)) {
        nabdLog(
          'Invalid accountId, so nothing will be recorded. Use 1 to 64 '
          'letters, digits, "-", "_" or ".".',
        );
        return null;
      }
      final options = nabdFirebaseOptions();
      if (options == null) {
        nabdLog('Firebase is not configured, so nothing will be recorded.');
        return null;
      }
      final client = NabdClient(
        backend: await FirestoreBackend.connect(options, accountId: accountId),
        storage: await PreferencesStorage.load(),
        device: await readDeviceInfo(),
      )..start();
      final backend = client.backendForEngage;
      if (backend is FirestoreBackend) {
        final storage = client.storageForEngage;
        _engage = NabdEngage(
          client: client,
          source: FirestoreContentSource(
            backend.firestore,
            accountId: accountId,
          ),
          storage: storage,
          config: NabdConfig(storage, deviceId: client.deviceId),
          current: _message,
          actions: _actions,
        )..start();
      }
      _watchForeground(client);
      return client;
    } catch (error) {
      nabdLog('init failed: $error');
      return null;
    }
  }

  // ---- Settings, flags and experiments (set in the dashboard)

  /// Values to use until something newer has been downloaded.
  static Future<void> setDefaultsMap(Map<String, Object?> defaults) =>
      _withEngage((e) => e.config.setDefaults(defaults));

  /// Downloads the latest settings without using them yet.
  /// Skipped when the last download was recent (12 hours by default).
  static Future<bool> fetch() => _askEngage(false, (e) => e.fetchConfig());

  static Future<bool> fetchWithMinimumIntervalInSeconds(int seconds) =>
      _askEngage(false, (e) async {
        final before = e.config.minimumFetchInterval;
        e.config.minimumFetchInterval = Duration(seconds: seconds);
        try {
          return await e.fetchConfig();
        } finally {
          e.config.minimumFetchInterval = before;
        }
      });

  static Future<void> setMinimumFetchIntervalInSeconds(int seconds) =>
      _withEngage(
        (e) => e.config.minimumFetchInterval = Duration(seconds: seconds),
      );

  /// Makes what [fetch] downloaded live. Returns false if there was nothing new.
  static Future<bool> activate() =>
      _askEngage(false, (e) async => e.activateConfig());

  static Future<bool> fetchAndActivate() => _askEngage(false, (e) async {
    final fetched = await e.fetchConfig();
    return e.activateConfig() || fetched;
  });

  static Future<int?> getLastFetchTimeStampInMillis() => _askEngage(
    null,
    (e) async => e.config.lastFetchTime?.millisecondsSinceEpoch,
  );

  static Future<void> resetProductConfig() =>
      _withEngage((e) => e.config.reset());

  static Future<bool> getFeatureFlag(String key, bool defaultValue) =>
      _askEngage(
        defaultValue,
        (e) async => e.config.getBool(key, defaultValue),
      );

  static Future<String> getProductConfigString(
    String key, [
    String fallback = '',
  ]) => _askEngage(fallback, (e) async => e.config.getString(key, fallback));

  static Future<bool> getProductConfigBoolean(
    String key, [
    bool fallback = false,
  ]) => _askEngage(fallback, (e) async => e.config.getBool(key, fallback));

  static Future<int> getProductConfigLong(String key, [int fallback = 0]) =>
      _askEngage(
        fallback,
        (e) async => e.config.getNumber(key, fallback).toInt(),
      );

  static Future<double> getProductConfigDouble(
    String key, [
    double fallback = 0,
  ]) => _askEngage(
    fallback,
    (e) async => e.config.getNumber(key, fallback).toDouble(),
  );

  /// Variables are settings your app declares in code, with defaults, that
  /// the dashboard can change. Only flat values are supported.
  static Future<void> defineVariables(Map<String, Object?> variables) =>
      _withEngage((e) => e.config.setDefaults({...e.config.all, ...variables}));

  /// Downloads and uses the latest values now.
  static Future<bool> fetchVariables() => _askEngage(false, (e) async {
    final fetched = await e.fetchConfig(force: true);
    e.activateConfig();
    return fetched;
  });

  /// Nothing to upload in this version: the dashboard accepts any name.
  static Future<void> syncVariables() async {}

  static Future<Map<String, Object?>> getVariables() =>
      _askEngage(const {}, (e) async => e.config.all);

  static Future<Object?> getVariable(String name) =>
      _askEngage(null, (e) async => e.config.value(name));

  /// Called each time new values are made live.
  static Future<void> onVariablesChanged(void Function() handler) =>
      _withEngage((e) => e.config.addListener(handler));

  /// The experiments this device is in, and its variant of each.
  static Future<Map<String, String>> getVariants() =>
      _askEngage(const {}, (e) async => e.config.variants);

  // ---- In-app messages

  /// Downloads campaigns now. Also done at every launch.
  static Future<bool> fetchInApps() =>
      _askEngage(false, (e) => e.fetchCampaigns());

  /// New messages wait until [resumeInAppNotifications].
  static Future<void> suspendInAppNotifications() =>
      _withEngage((e) => e.suspend());

  /// New messages are dropped until [resumeInAppNotifications].
  static Future<void> discardInAppNotifications() =>
      _withEngage((e) => e.discard());

  static Future<void> resumeInAppNotifications() =>
      _withEngage((e) => e.resume());

  /// Forgets downloaded campaigns, or only those that are over.
  static Future<void> clearInAppResources(bool expiredOnly) =>
      _withEngage((e) => e.clearCampaigns(expiredOnly: expiredOnly));

  // ---- Inbox

  static Future<bool> initializeInbox() => fetchInbox();

  static Future<bool> fetchInbox() =>
      _askEngage(false, (e) => e.fetchCampaigns());

  static Future<List<NabdInboxMessage>> getAllInboxMessages() =>
      _askEngage(const [], (e) async => e.inboxMessages());

  static Future<List<NabdInboxMessage>> getUnreadInboxMessages() => _askEngage(
    const [],
    (e) async => [
      for (final m in e.inboxMessages())
        if (!m.isRead) m,
    ],
  );

  static Future<int> getInboxMessageCount() =>
      _askEngage(0, (e) async => e.inboxMessages().length);

  static Future<int> getInboxMessageUnreadCount() => _askEngage(
    0,
    (e) async => e.inboxMessages().where((m) => !m.isRead).length,
  );

  static Future<NabdInboxMessage?> getInboxMessageForId(String id) =>
      _askEngage(null, (e) async {
        for (final m in e.inboxMessages()) {
          if (m.id == id) return m;
        }
        return null;
      });

  static Future<void> markReadInboxMessageForId(String id) =>
      _withEngage((e) => e.markInboxRead(id));

  static Future<void> markReadInboxMessagesForIds(List<String> ids) =>
      _withEngage((e) => ids.forEach(e.markInboxRead));

  static Future<void> markReadAllInboxMessage() => _withEngage((e) {
    for (final m in e.inboxMessages()) {
      e.markInboxRead(m.id);
    }
  });

  static Future<void> deleteInboxMessageForId(String id) =>
      _withEngage((e) => e.deleteInboxMessage(id));

  static Future<void> deleteInboxMessagesForIds(List<String> ids) =>
      _withEngage((e) => ids.forEach(e.deleteInboxMessage));

  static Future<void> pushInboxNotificationViewedEventForId(String id) =>
      _withEngage((e) => e.inboxViewed(id));

  static Future<void> pushInboxNotificationClickedEventForId(String id) =>
      _withEngage((e) => e.inboxClicked(id));

  /// Opens a ready-made inbox screen.
  static Future<void> showInbox(
    BuildContext context, {
    String title = 'Inbox',
  }) {
    final engage = _engage;
    if (engage == null) return Future.value();
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NabdInboxPage(
          title: title,
          load: () async => engage.inboxMessages(),
          onViewed: engage.inboxViewed,
          onOpened: (message) {
            engage.markInboxRead(message.id);
            engage.inboxClicked(message.id);
            final url = message.content.buttons.firstOrNull?.url;
            _actions.add(
              NabdAction(
                campaignId: message.id,
                label: message.content.buttons.firstOrNull?.label ?? '',
                url: url,
              ),
            );
          },
          onDelete: engage.deleteInboxMessage,
        ),
      ),
    );
  }

  // ---- Display units: content you draw yourself, such as a home banner

  static Future<List<NabdDisplayUnit>> getAllDisplayUnits() =>
      _askEngage(const [], (e) async => e.displayUnits());

  static Future<NabdDisplayUnit?> getDisplayUnitForId(String id) =>
      _askEngage(null, (e) async {
        for (final u in e.displayUnits()) {
          if (u.id == id) return u;
        }
        return null;
      });

  static Future<bool> fetchNativeDisplayMeta() => fetchInApps();

  static Future<void> pushDisplayUnitViewedEvent(String id) =>
      _withEngage((e) => e.displayViewed(id));

  static Future<void> pushDisplayUnitClickedEvent(String id) =>
      _withEngage((e) => e.displayClicked(id));

  static _ForegroundWatcher? _watcher;

  /// A visit that went quiet for 20 minutes ends when the app comes back.
  static void _watchForeground(NabdClient client) {
    try {
      _watcher ??= _ForegroundWatcher(client);
      WidgetsBinding.instance.addObserver(_watcher!);
    } catch (error) {
      nabdLog('Could not watch the app lifecycle: $error');
    }
  }

  static Future<void> _withEngage(void Function(NabdEngage engage) action) =>
      _askEngage<void>(null, (e) async => action(e));

  static Future<T> _askEngage<T>(
    T fallback,
    Future<T> Function(NabdEngage engage) read,
  ) async {
    try {
      await _client;
      final engage = _engage;
      return engage == null ? fallback : await read(engage);
    } catch (error) {
      nabdLog('call failed: $error');
      return fallback;
    }
  }

  static Future<T> _ask<T>(
    T fallback,
    T Function(NabdClient client) read,
  ) async {
    try {
      final client = await _client;
      return client == null ? fallback : read(client);
    } catch (error) {
      nabdLog('call failed: $error');
      return fallback;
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

class _ForegroundWatcher with WidgetsBindingObserver {
  _ForegroundWatcher(this._client);

  final NabdClient _client;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _client.touch();
  }
}
