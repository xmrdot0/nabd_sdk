import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/src/backend/nabd_backend.dart';
import 'package:nabd_engage/src/core/device_info.dart';
import 'package:nabd_engage/src/core/nabd_client.dart';
import 'package:nabd_engage/src/core/record.dart';
import 'package:nabd_engage/src/core/storage.dart';
import 'package:nabd_engage/src/engage/campaign.dart';
import 'package:nabd_engage/src/engage/config.dart';
import 'package:nabd_engage/src/engage/content_source.dart';
import 'package:nabd_engage/src/engage/engage.dart';
import 'package:nabd_engage/src/engage/rules.dart';

class FakeBackend implements NabdBackend {
  final records = <NabdRecord>[];

  @override
  void send(NabdRecord record) => records.add(record);

  @override
  void setOffline(bool offline) {}
}

class MemoryStorage implements NabdStorage {
  final values = <String, String>{};

  @override
  String? read(String key) => values[key];

  @override
  void write(String key, String? value) =>
      value == null ? values.remove(key) : values[key] = value;
}

class FakeSource implements NabdContentSource {
  List<Map<String, Object?>> campaigns = [];
  Map<String, Object?>? config;
  bool failing = false;
  int campaignFetches = 0;
  int configFetches = 0;

  @override
  Future<List<Map<String, Object?>>> fetchCampaigns() async {
    campaignFetches++;
    if (failing) throw StateError('offline');
    return campaigns;
  }

  @override
  Future<Map<String, Object?>?> fetchConfig() async {
    configFetches++;
    if (failing) throw StateError('offline');
    return config;
  }
}

Map<String, Object?> campaign(
  String id, {
  String type = 'inapp',
  String? event,
  Object? where,
  int? maxViews,
  int priority = 0,
  int? endAt,
  List<Map<String, Object?>> buttons = const [],
}) => {
  'id': id,
  'name': 'Campaign $id',
  'type': type,
  'status': 'live',
  'content': {'title': 'Hello $id', 'body': 'Body', 'buttons': buttons},
  'trigger': ?(event == null ? null : {'event': event}),
  'where': ?where,
  'maxViews': ?maxViews,
  'priority': priority,
  'endAt': ?endAt,
};

void main() {
  group('rules', () {
    Object? lookup(String f) => {
      'profile.Plan': 'free',
      'profile.Points': 12,
      'profile.Tags': ['vip', 'new'],
      'visits': 3,
    }[f];

    bool matches(Object? rule) => ruleMatches(rule, lookup);
    Map<String, Object?> one(String field, String op, [Object? value]) => {
      'conditions': [
        {'field': field, 'op': op, 'value': ?value},
      ],
    };

    test('no rule, or an empty one, is for everyone', () {
      expect(matches(null), isTrue);
      expect(matches({}), isTrue);
      expect(matches({'conditions': []}), isTrue);
    });

    test('comparisons', () {
      expect(matches(one('profile.Plan', 'eq', 'free')), isTrue);
      expect(matches(one('profile.Plan', 'neq', 'free')), isFalse);
      expect(matches(one('profile.Points', 'gt', 10)), isTrue);
      expect(matches(one('profile.Points', 'gte', 12)), isTrue);
      expect(matches(one('profile.Points', 'lt', 12)), isFalse);
      expect(matches(one('profile.Points', 'lte', 12)), isTrue);
      expect(matches(one('profile.Points', 'eq', '12')), isTrue);
      expect(matches(one('profile.Plan', 'gt', 1)), isFalse);
    });

    test('lists, membership and presence', () {
      expect(matches(one('profile.Tags', 'contains', 'vip')), isTrue);
      expect(matches(one('profile.Tags', 'notContains', 'vip')), isFalse);
      expect(matches(one('profile.Plan', 'contains', 'fre')), isTrue);
      expect(matches(one('profile.Plan', 'in', ['free', 'pro'])), isTrue);
      expect(matches(one('profile.Plan', 'in', ['pro'])), isFalse);
      expect(matches(one('profile.Plan', 'exists')), isTrue);
      expect(matches(one('profile.Nope', 'exists')), isFalse);
      expect(matches(one('profile.Nope', 'notExists')), isTrue);
    });

    test('all or any', () {
      final conditions = [
        {'field': 'profile.Plan', 'op': 'eq', 'value': 'pro'},
        {'field': 'visits', 'op': 'gte', 'value': 3},
      ];
      expect(matches({'conditions': conditions}), isFalse);
      expect(matches({'match': 'any', 'conditions': conditions}), isTrue);
    });

    test('a broken rule matches nobody', () {
      expect(matches('x'), isFalse);
      expect(matches({'conditions': 'x'}), isFalse);
      expect(
        matches({
          'conditions': ['x'],
        }),
        isFalse,
      );
      expect(matches(one('visits', 'bogus', 1)), isFalse);
      expect(
        matches({
          'conditions': [
            {'op': 'eq'},
          ],
        }),
        isFalse,
      );
    });
  });

  group('config', () {
    late MemoryStorage storage;

    setUp(() => storage = MemoryStorage());

    NabdConfig newConfig([String device = 'd-1']) =>
        NabdConfig(storage, deviceId: device);

    test('defaults, then published values after activate', () {
      final config = newConfig()..setDefaults({'Banner': 'off', 'Limit': 3});
      expect(config.getString('Banner', ''), 'off');

      config.onFetched(
        NabdRemoteSettings.parse({
          'values': {'Banner': 'on', 'Flag': true, 'Limit': '7', 'x': null},
        }),
        DateTime(2026),
      );
      expect(config.getString('Banner', ''), 'off'); // Not active yet.

      expect(config.activate(), isTrue);
      expect(config.getString('Banner', ''), 'on');
      expect(config.getBool('Flag', false), isTrue);
      expect(config.getNumber('Limit', 0), 7);
      expect(config.getBool('Missing', true), isTrue);
      expect(config.activate(), isFalse);
    });

    test('active settings are kept for the next launch', () {
      newConfig()
        ..onFetched(
          NabdRemoteSettings.parse({
            'values': {'A': 1},
          }),
          DateTime(2026),
        )
        ..activate();

      final next = newConfig();
      expect(next.getNumber('A', 0), 1);
      expect(next.lastFetchTime, isNotNull);
    });

    test('fetches are spaced out', () {
      final config = newConfig();
      final now = DateTime(2026);
      expect(config.canFetch(now), isTrue);
      config.onFetched(const NabdRemoteSettings(), now);
      expect(config.canFetch(now.add(const Duration(hours: 1))), isFalse);
      expect(config.canFetch(now.add(const Duration(hours: 13))), isTrue);
    });

    test('a device always gets the same variant, in about the right share', () {
      final settings = NabdRemoteSettings.parse({
        'experiments': {
          'Button': {
            'variants': [
              {
                'name': 'A',
                'weight': 50,
                'values': {'Color': 'red'},
              },
              {
                'name': 'B',
                'weight': 50,
                'values': {'Color': 'blue'},
              },
            ],
          },
        },
      });
      var a = 0;
      for (var i = 0; i < 1000; i++) {
        final config = newConfig('d-$i')
          ..onFetched(settings, DateTime(2026))
          ..activate();
        final variant = config.variants['Button']!;
        expect(config.variants['Button'], variant);
        expect(config.getString('Color', ''), variant == 'A' ? 'red' : 'blue');
        if (variant == 'A') a++;
      }
      expect(a, inInclusiveRange(420, 580));
    });

    test('bad settings are ignored', () {
      final settings = NabdRemoteSettings.parse({
        'values': 'x',
        'experiments': {
          'E': {'variants': 'x'},
          'F': {
            'variants': [
              {'name': 1},
            ],
          },
        },
      });
      expect(settings.values, isEmpty);
      expect(settings.experiments, isEmpty);
    });
  });

  group('campaigns', () {
    test('a broken campaign is skipped, not shown', () {
      expect(NabdCampaign.parse('x'), isNull);
      expect(NabdCampaign.parse({'id': 'a'}), isNull);
      expect(NabdCampaign.parse({...campaign('a'), 'type': 'sms'}), isNull);
    });

    test('only web links are kept', () {
      Map<String, Object?> withImage(String url) => {
        ...campaign('a'),
        'content': {'imageUrl': url},
      };
      expect(
        NabdCampaign.parse(withImage('https://x.com/a.png'))!.content.imageUrl,
        isNotNull,
      );
      expect(
        NabdCampaign.parse(withImage('javascript:alert(1)'))!.content.imageUrl,
        isNull,
      );
      expect(
        NabdCampaign.parse(withImage('file:///etc/passwd'))!.content.imageUrl,
        isNull,
      );
    });

    test('limits on buttons and data', () {
      final parsed = NabdCampaign.parse({
        ...campaign('a'),
        'content': {
          'buttons': [
            for (var i = 0; i < 6; i++) {'label': 'B$i'},
          ],
          'data': {'k': 'v', 'n': 5},
        },
      })!;
      expect(parsed.content.buttons, hasLength(3));
      expect(parsed.content.data, {'k': 'v'});
    });
  });

  group('in-app, inbox and display', () {
    late FakeBackend backend;
    late MemoryStorage storage;
    late FakeSource source;
    late DateTime now;
    late NabdClient client;
    late NabdEngage engage;
    late ValueNotifier<NabdInAppMessage?> current;
    late StreamController<NabdAction> actions;

    NabdEngage build() {
      current = ValueNotifier(null);
      actions = StreamController<NabdAction>.broadcast();
      return NabdEngage(
        client: client,
        source: source,
        storage: storage,
        config: NabdConfig(storage, deviceId: client.deviceId),
        current: current,
        actions: actions,
        clock: () => now,
      );
    }

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    setUp(() {
      backend = FakeBackend();
      storage = MemoryStorage();
      source = FakeSource();
      now = DateTime(2026, 1, 1, 10);
      client = NabdClient(
        backend: backend,
        storage: storage,
        device: const NabdDeviceInfo(os: 'android', appVersion: '2.0.0'),
        clock: () => now,
      );
      engage = build();
    });

    List<String?> names() => backend.records.map((r) => r.name).toList();

    test('a launch message shows once the campaigns arrive', () async {
      source.campaigns = [campaign('a')];
      engage.start();
      client.start();
      await settle();
      await settle();

      expect(current.value?.id, 'a');
      expect(names(), containsAll(['App Launched', 'Notification Viewed']));
    });

    test('an event message shows when its event is recorded', () async {
      source.campaigns = [campaign('a', event: 'Checkout Started')];
      engage.start();
      await settle();
      expect(current.value, isNull);

      client.recordEvent('Checkout Started');
      await settle();
      expect(current.value?.id, 'a');
    });

    test(
      'maxViews: shown once by default, and remembered across launches',
      () async {
        source.campaigns = [campaign('a', event: 'Go')];
        engage.start();
        await settle();
        client.recordEvent('Go');
        await settle();
        current.value!.onDismiss();

        now = now.add(const Duration(minutes: 5));
        client.recordEvent('Go');
        await settle();
        expect(current.value, isNull);

        // A new launch, with the same storage.
        engage = build()..start();
        await settle();
        client.recordEvent('Go');
        await settle();
        expect(current.value, isNull);
      },
    );

    test(
      'maxViews 0 means every time, but not twice within a minute',
      () async {
        source.campaigns = [campaign('a', event: 'Go', maxViews: 0)];
        engage.start();
        await settle();
        client.recordEvent('Go');
        await settle();
        current.value!.onDismiss();

        client.recordEvent('Go');
        await settle();
        expect(current.value, isNull);

        now = now.add(const Duration(minutes: 2));
        client.recordEvent('Go');
        await settle();
        expect(current.value, isNotNull);
      },
    );

    test('the rule decides who sees it', () async {
      source.campaigns = [
        campaign(
          'a',
          event: 'Go',
          where: {
            'conditions': [
              {'field': 'profile.Plan', 'op': 'eq', 'value': 'pro'},
            ],
          },
        ),
      ];
      engage.start();
      await settle();
      client.profileSet({'Plan': 'free'});
      client.recordEvent('Go');
      await settle();
      expect(current.value, isNull);

      client.profileSet({'Plan': 'pro'});
      client.recordEvent('Go');
      await settle();
      expect(current.value?.id, 'a');
    });

    test('the most important message wins', () async {
      source.campaigns = [
        campaign('low', event: 'Go'),
        campaign('high', event: 'Go', priority: 5),
      ];
      engage.start();
      await settle();
      client.recordEvent('Go');
      await settle();
      expect(current.value?.id, 'high');
    });

    test('ended campaigns are not shown', () async {
      source.campaigns = [
        campaign(
          'a',
          event: 'Go',
          endAt: now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
        ),
      ];
      engage.start();
      await settle();
      client.recordEvent('Go');
      await settle();
      expect(current.value, isNull);
    });

    test('tapping a button records the click and tells the app', () async {
      source.campaigns = [
        campaign(
          'a',
          event: 'Go',
          buttons: [
            {'label': 'Open', 'url': 'https://example.com/x'},
          ],
        ),
      ];
      engage.start();
      await settle();
      client.recordEvent('Go');
      await settle();

      final action = actions.stream.first;
      final message = current.value!;
      message.onClick(message.content.buttons.single);

      expect((await action).url, 'https://example.com/x');
      expect(current.value, isNull);
      final click = backend.records.lastWhere(
        (r) => r.name == 'Notification Clicked',
      );
      expect(click.props, {
        'campaignId': 'a',
        'campaignName': 'Campaign a',
        'channel': 'in-app',
        'button': 'Open',
      });
    });

    test('our own events never trigger messages', () async {
      source.campaigns = [campaign('a', event: 'Notification Viewed')];
      engage.start();
      await settle();
      client.recordEvent('Notification Viewed');
      await settle();
      expect(current.value, isNull);
    });

    test('suspend keeps messages for later, discard drops them', () async {
      source.campaigns = [campaign('a', event: 'Go')];
      engage.start();
      await settle();

      engage.suspend();
      client.recordEvent('Go');
      await settle();
      expect(current.value, isNull);
      engage.resume();
      expect(current.value?.id, 'a');
      current.value!.onDismiss();

      source.campaigns = [campaign('b', event: 'Go')];
      await engage.fetchCampaigns();
      now = now.add(const Duration(minutes: 2));
      engage.discard();
      client.recordEvent('Go');
      await settle();
      engage.resume();
      expect(current.value, isNull);
    });

    test('saved campaigns are used when the network fails', () async {
      source.campaigns = [campaign('a', event: 'Go')];
      engage.start();
      await settle();

      source.failing = true;
      engage = build()..start();
      await settle();
      expect(await engage.fetchCampaigns(), isFalse);
      client.recordEvent('Go');
      await settle();
      expect(current.value?.id, 'a');
    });

    test('the inbox keeps read and deleted state on the device', () async {
      source.campaigns = [
        campaign('a', type: 'inbox'),
        campaign('b', type: 'inbox'),
        campaign(
          'c',
          type: 'inbox',
          where: {
            'conditions': [
              {'field': 'profile.Plan', 'op': 'eq', 'value': 'pro'},
            ],
          },
        ),
      ];
      engage.start();
      await settle();

      expect(
        engage.inboxMessages().map((m) => m.id),
        unorderedEquals(['a', 'b']),
      );
      engage.markInboxRead('a');
      engage.deleteInboxMessage('b');
      engage = build()..start();
      await settle();

      final messages = engage.inboxMessages();
      expect(messages.map((m) => m.id), ['a']);
      expect(messages.single.isRead, isTrue);
      engage.inboxViewed('a');
      expect(backend.records.last.props['channel'], 'inbox');
    });

    test('display units are listed for the app to draw', () async {
      source.campaigns = [
        {
          ...campaign('banner', type: 'display'),
          'content': {
            'title': 'Sale',
            'data': {'route': '/sale'},
          },
        },
      ];
      engage.start();
      await settle();

      final unit = engage.displayUnits().single;
      expect(unit.content.data, {'route': '/sale'});
      engage.displayClicked('banner');
      expect(backend.records.last.props['channel'], 'display');
      expect(current.value, isNull);
    });

    test('settings are fetched at start, and variants are announced', () async {
      source.config = {
        'values': {'Flag': true},
        'experiments': {
          'E': {
            'variants': [
              {
                'name': 'only',
                'weight': 1,
                'values': {'X': 'y'},
              },
            ],
          },
        },
      };
      engage.start();
      await settle();
      expect(source.configFetches, 1);

      expect(engage.activateConfig(), isTrue);
      expect(engage.config.getBool('Flag', false), isTrue);
      expect(names(), contains('Experiment Viewed'));
      expect(client.profileGetProperty('Experiment E'), 'only');

      engage.activateConfig();
      expect(names().where((n) => n == 'Experiment Viewed'), hasLength(1));
    });

    test('rules can use experiments', () async {
      engage.config.onFetched(
        NabdRemoteSettings.parse({
          'experiments': {
            'E': {
              'variants': [
                {'name': 'v1', 'weight': 1, 'values': <String, Object>{}},
              ],
            },
          },
        }),
        now,
      );
      engage.config.activate();
      expect(engage.lookup('variant.E'), 'v1');
      expect(engage.lookup('visits'), 0);
      expect(engage.lookup('device.os'), 'android');
      expect(engage.lookup('app.version'), '2.0.0');
    });
  });
}
