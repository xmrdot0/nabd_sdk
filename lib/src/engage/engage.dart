import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/log.dart';
import '../core/nabd_client.dart';
import '../core/storage.dart';
import '../core/validation.dart';
import 'campaign.dart';
import 'config.dart';
import 'content_source.dart';
import 'rules.dart';

/// Nothing is shown again sooner than this after an in-app message.
const inAppGap = Duration(minutes: 1);
const _maxCachedBytes = 256 * 1024;

/// A button the user tapped. The app decides what the link means.
class NabdAction {
  const NabdAction({required this.campaignId, required this.label, this.url});

  final String campaignId;
  final String label;
  final String? url;
}

/// An in-app message that is on screen now.
class NabdInAppMessage {
  const NabdInAppMessage({
    required this.id,
    required this.name,
    required this.content,
    required this.onClick,
    required this.onDismiss,
  });

  final String id;
  final String name;
  final NabdContent content;

  /// Tell the SDK a button was tapped. This also closes the message.
  final void Function(NabdButton button) onClick;
  final VoidCallback onDismiss;
}

class NabdInboxMessage {
  const NabdInboxMessage({
    required this.id,
    required this.content,
    required this.date,
    required this.isRead,
  });

  final String id;
  final NabdContent content;
  final DateTime date;
  final bool isRead;

  String? get title => content.title;
  String? get body => content.body;
}

class NabdDisplayUnit {
  const NabdDisplayUnit({
    required this.id,
    required this.name,
    required this.content,
  });

  final String id;
  final String name;
  final NabdContent content;
}

/// Campaigns, settings and experiments: everything the dashboard controls.
///
/// Who sees what is decided here, on the device, from what the device knows.
/// That keeps the database free of per-user data the SDK could read.
class NabdEngage {
  NabdEngage({
    required this.client,
    required this.source,
    required this.storage,
    required this.config,
    required this.current,
    required this.actions,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final NabdClient client;
  final NabdContentSource source;
  final NabdStorage storage;
  final NabdConfig config;

  /// What the app's `NabdInApp` widget shows.
  final ValueNotifier<NabdInAppMessage?> current;
  final StreamController<NabdAction> actions;
  final DateTime Function() _clock;

  var _campaigns = <NabdCampaign>[];
  var _shown = <String, List<int>>{}; // id -> [times, last shown ms]
  var _inbox = <String, Map<String, Object?>>{};
  final _queue = <String>[];
  final _announcedVariants = <String>{};
  String? _suspend; // null, 'queue' or 'discard'
  bool _launchPending = false;
  DateTime? _lastInApp;

  // ---- Start

  void start() {
    _campaigns = _parseAll(_readList(PreferencesStorage.campaignsKey));
    _shown = {
      for (final MapEntry(:key, :value) in _readMap(
        PreferencesStorage.shownKey,
      ).entries)
        if (value is List && value.length == 2)
          key: [value[0] as int, value[1] as int],
    };
    _inbox = {
      for (final MapEntry(:key, :value) in _readMap(
        PreferencesStorage.inboxKey,
      ).entries)
        if (value is Map) key: Map<String, Object?>.from(value),
    };
    client.onEvent = _onEvent;
    // Settings first, so that experiments are known when messages are chosen.
    unawaited(fetchConfig().then((_) => fetchCampaigns()));
  }

  // ---- What a rule can ask about

  Object? lookup(String field) {
    if (field.startsWith('variant.')) {
      return config.variants[field.substring('variant.'.length)];
    }
    return client.lookup(field);
  }

  // ---- Settings

  /// Downloads settings. Skipped when fetched recently, unless [force].
  Future<bool> fetchConfig({bool force = false}) async {
    final now = _clock();
    if (!force && !config.canFetch(now)) return false;
    try {
      final raw = await source.fetchConfig();
      config.onFetched(
        raw == null
            ? const NabdRemoteSettings()
            : NabdRemoteSettings.parse(raw),
        now,
      );
      return true;
    } catch (error) {
      nabdDebug('fetching settings failed: $error');
      return false;
    }
  }

  /// Makes downloaded settings live, and tells the dashboard which variant
  /// this device got.
  bool activateConfig() {
    final changed = config.activate();
    for (final MapEntry(:key, :value) in config.variants.entries) {
      if (_announcedVariants.add('$key:$value')) {
        client.recordEvent('Experiment Viewed', {
          'experiment': key,
          'variant': value,
        });
        if (client.profileGetProperty('Experiment $key') != value) {
          client.profileSet({'Experiment $key': value});
        }
      }
    }
    return changed;
  }

  // ---- Campaigns

  Future<bool> fetchCampaigns() async {
    try {
      final raw = await source.fetchCampaigns();
      _campaigns = _parseAll(raw);
      final encoded = jsonEncode(raw);
      if (encoded.length <= _maxCachedBytes) {
        storage.write(PreferencesStorage.campaignsKey, encoded);
      }
      _considerLaunch();
      return true;
    } catch (error) {
      nabdDebug('fetching campaigns failed: $error');
      return false;
    }
  }

  /// Forgets saved campaigns, or only the ones that are over.
  void clearCampaigns({required bool expiredOnly}) {
    final now = _clock();
    _campaigns = expiredOnly
        ? [
            for (final c in _campaigns)
              if (c.isActive(now)) c,
          ]
        : [];
    storage.write(PreferencesStorage.campaignsKey, null);
  }

  List<NabdCampaign> _parseAll(List<Object?> raw) => [
    for (final item in raw) ?NabdCampaign.parse(item),
  ];

  // ---- In-app messages

  void suspend() => _suspend = 'queue';

  /// New messages are dropped instead of kept for later.
  void discard() => _suspend = 'discard';

  void resume() {
    _suspend = null;
    _showNextQueued();
  }

  void _onEvent(String name, Map<String, Object> props) {
    if (name.startsWith('Notification ')) return; // Our own, never a trigger.
    if (name == appLaunchedEventName) {
      _launchPending = true;
      _considerLaunch();
      return;
    }
    final match = _pick(trigger: name);
    if (match != null) _present(match);
  }

  void _considerLaunch() {
    if (!_launchPending) return;
    final match = _pick(trigger: null);
    if (match != null) {
      _launchPending = false;
      _present(match);
    }
  }

  NabdCampaign? _pick({required String? trigger}) {
    final now = _clock();
    final eligible = [
      for (final c in _campaigns)
        if (c.type == NabdCampaignType.inapp &&
            c.triggerEvent == trigger &&
            _canShow(c, now))
          c,
    ]..sort(_byImportance);
    return eligible.isEmpty ? null : eligible.first;
  }

  static int _byImportance(NabdCampaign a, NabdCampaign b) {
    final byPriority = b.priority.compareTo(a.priority);
    if (byPriority != 0) return byPriority;
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch);
  }

  bool _canShow(NabdCampaign c, DateTime now) {
    if (!c.isActive(now)) return false;
    final times = _shown[c.id]?[0] ?? 0;
    if (c.maxViews > 0 && times >= c.maxViews) return false;
    return ruleMatches(c.rule, lookup);
  }

  void _present(NabdCampaign c) {
    if (_suspend == 'discard') return;
    if (_suspend == 'queue') {
      if (!_queue.contains(c.id)) _queue.add(c.id);
      return;
    }
    final now = _clock();
    final last = _lastInApp;
    if (current.value != null ||
        (last != null && now.difference(last) < inAppGap)) {
      return;
    }
    _lastInApp = now;
    final times = _shown[c.id]?[0] ?? 0;
    _shown[c.id] = [times + 1, now.millisecondsSinceEpoch];
    storage.write(PreferencesStorage.shownKey, jsonEncode(_shown));

    _record('Notification Viewed', c.id, c.name, 'in-app');
    current.value = NabdInAppMessage(
      id: c.id,
      name: c.name,
      content: c.content,
      onClick: (button) {
        _record('Notification Clicked', c.id, c.name, 'in-app', button.label);
        actions.add(
          NabdAction(campaignId: c.id, label: button.label, url: button.url),
        );
        _close();
      },
      onDismiss: () {
        _record('Notification Dismissed', c.id, c.name, 'in-app');
        _close();
      },
    );
  }

  void _close() {
    current.value = null;
    _showNextQueued();
  }

  void _showNextQueued() {
    if (_suspend != null || current.value != null) return;
    while (_queue.isNotEmpty) {
      final id = _queue.removeAt(0);
      final now = _clock();
      for (final c in _campaigns) {
        if (c.id == id && _canShow(c, now)) {
          _present(c);
          return;
        }
      }
    }
  }

  // ---- Inbox

  List<NabdInboxMessage> inboxMessages() {
    final now = _clock();
    var changed = false;
    final messages = <NabdInboxMessage>[];
    for (final c in _campaigns) {
      if (c.type != NabdCampaignType.inbox ||
          !c.isActive(now) ||
          !ruleMatches(c.rule, lookup)) {
        continue;
      }
      final state = _inbox.putIfAbsent(c.id, () {
        changed = true;
        return {'seen': now.millisecondsSinceEpoch};
      });
      if (state['deleted'] == true) continue;
      messages.add(
        NabdInboxMessage(
          id: c.id,
          content: c.content,
          date:
              c.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(state['seen'] as int? ?? 0),
          isRead: state['read'] == true,
        ),
      );
    }
    if (changed) _saveInbox();
    messages.sort((a, b) => b.date.compareTo(a.date));
    return messages;
  }

  void markInboxRead(String id) {
    final state = _inbox[id];
    if (state == null || state['read'] == true) return;
    state['read'] = true;
    _saveInbox();
  }

  void deleteInboxMessage(String id) {
    final state = _inbox[id];
    if (state == null) return;
    state['deleted'] = true;
    _saveInbox();
  }

  void _saveInbox() =>
      storage.write(PreferencesStorage.inboxKey, jsonEncode(_inbox));

  void inboxViewed(String id) => _recordFor(id, 'Notification Viewed', 'inbox');

  void inboxClicked(String id) =>
      _recordFor(id, 'Notification Clicked', 'inbox');

  // ---- Display units

  List<NabdDisplayUnit> displayUnits() {
    final now = _clock();
    return [
      for (final c in _campaigns)
        if (c.type == NabdCampaignType.display &&
            c.isActive(now) &&
            ruleMatches(c.rule, lookup))
          NabdDisplayUnit(id: c.id, name: c.name, content: c.content),
    ];
  }

  void displayViewed(String id) =>
      _recordFor(id, 'Notification Viewed', 'display');

  void displayClicked(String id) =>
      _recordFor(id, 'Notification Clicked', 'display');

  // ---- Events about campaigns

  void _recordFor(String id, String event, String channel) {
    for (final c in _campaigns) {
      if (c.id == id) {
        _record(event, c.id, c.name, channel);
        return;
      }
    }
  }

  void _record(
    String event,
    String id,
    String name,
    String channel, [
    String? button,
  ]) {
    client.recordEvent(event, {
      'campaignId': id,
      'campaignName': name,
      'channel': channel,
      'button': ?button,
    });
  }

  // ---- Saved state

  List<Object?> _readList(String key) {
    final saved = storage.read(key);
    if (saved == null) return [];
    try {
      final decoded = jsonDecode(saved);
      return decoded is List ? decoded : [];
    } catch (_) {
      return [];
    }
  }

  Map<String, Object?> _readMap(String key) {
    final saved = storage.read(key);
    if (saved == null) return {};
    try {
      final decoded = jsonDecode(saved);
      return decoded is Map ? Map<String, Object?>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }
}
