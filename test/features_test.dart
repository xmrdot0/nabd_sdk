import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/src/backend/firebase/firestore_backend.dart';
import 'package:nabd_engage/src/backend/nabd_backend.dart';
import 'package:nabd_engage/src/core/device_info.dart';
import 'package:nabd_engage/src/core/nabd_client.dart';
import 'package:nabd_engage/src/core/record.dart';
import 'package:nabd_engage/src/core/storage.dart';

class FakeBackend implements NabdBackend {
  final records = <NabdRecord>[];
  bool? offline;

  @override
  void send(NabdRecord record) => records.add(record);

  @override
  void setOffline(bool offline) => this.offline = offline;
}

class MemoryStorage implements NabdStorage {
  final values = <String, String>{};

  @override
  String? read(String key) => values[key];

  @override
  void write(String key, String? value) =>
      value == null ? values.remove(key) : values[key] = value;
}

void main() {
  late FakeBackend backend;
  late MemoryStorage storage;
  late DateTime now;
  late NabdClient client;

  NabdClient newClient() => NabdClient(
    backend: backend,
    storage: storage,
    device: const NabdDeviceInfo(os: 'android'),
    clock: () => now,
  );

  List<NabdWrite> writes() =>
      FirestoreBackend.writesFor(backend.records.last, accountId: 'ACC');

  Map<String, Object?> properties() =>
      writes()
              .firstWhere((w) => w.path.startsWith('profiles/'))
              .data['properties']
          as Map<String, Object?>;

  setUp(() {
    backend = FakeBackend();
    storage = MemoryStorage();
    now = DateTime.utc(2026, 1, 1, 10);
    client = newClient();
  });

  group('charged events and screens', () {
    test('a charged event carries its items next to the order details', () {
      client.recordChargedEvent(
        {'Amount': 50.5, 'Currency': 'SAR', 'bad': null},
        [
          {'name': 'Shirt', 'qty': 2},
          {
            'name': 'Cap',
            'tags': ['x'],
          }, // lists are not allowed in items
        ],
      );

      final record = backend.records.single;
      expect(record.name, 'Charged');
      expect(record.props, {'Amount': 50.5, 'Currency': 'SAR'});
      expect(record.items, [
        {'name': 'Shirt', 'qty': 2},
        {'name': 'Cap'},
      ]);
      expect(writes().first.data['items'], record.items);
    });

    test('at most 50 items are kept', () {
      client.recordChargedEvent({}, [
        for (var i = 0; i < 60; i++) {'n': i},
      ]);
      expect(backend.records.single.items, hasLength(50));
    });

    test('a screen view is an event with the screen name', () {
      client.recordScreenView('  Cart ');
      client.recordScreenView('');

      expect(backend.records.single.name, 'Screen Viewed');
      expect(backend.records.single.props, {'Screen Name': 'Cart'});
      expect(client.screenCount, 1);
    });
  });

  group('profile changes', () {
    test('profileSet writes only the profile, never an event', () {
      client.profileSet({'Name': 'Ahmed', 'Identity': 'hijack', 'x': null});

      expect(backend.records.single.type, NabdRecordType.profile);
      expect(writes().map((w) => w.path), ['profiles/${client.anonId}']);
      expect(properties(), {'Name': 'Ahmed'});
      expect(client.identity, isNull);
    });

    test('operations become Firestore field operations', () {
      client.profileIncrementValue('Points', 5);
      expect(properties()['Points'], isA<FieldValue>());
      client.profileRemoveValueForKey('Old');
      expect(properties()['Old'], isA<FieldValue>());
      client.profileAddMultiValues('Tags', ['a', 'b']);
      expect(properties()['Tags'], isA<FieldValue>());
      client.profileRemoveMultiValues('Tags', ['a']);
      expect(properties()['Tags'], isA<FieldValue>());
      client.profileSetMultiValues('Fav', ['x']);
      expect(properties()['Fav'], ['x']);
    });

    test('the profile as this device set it can be read back', () {
      client.profileSet({'Name': 'Ahmed', 'Plan': 'free'});
      client.profileIncrementValue('Points', 5);
      client.profileIncrementValue('Points', -2);
      client.profileAddMultiValues('Tags', ['a', 'b']);
      client.profileAddMultiValues('Tags', ['b', 'c']);
      client.profileRemoveMultiValues('Tags', ['a']);
      client.profileRemoveValueForKey('Plan');

      expect(client.profileGetProperty('Name'), 'Ahmed');
      expect(client.profileGetProperty('Points'), 3);
      expect(client.profileGetProperty('Tags'), ['b', 'c']);
      expect(client.profileGetProperty('Plan'), isNull);
      expect(newClient().profileGetProperty('Points'), 3);
    });

    test('another user starts with an empty profile', () {
      client.onUserLogin({'Identity': 'u1', 'Name': 'Ahmed'});
      client.onUserLogin({'Identity': 'u2'});
      expect(client.profileGetProperty('Name'), isNull);

      client.profileSet({'Name': 'Sara'});
      client.logout();
      expect(client.profileGetProperty('Name'), isNull);
    });

    test('unusable names and values are dropped', () {
      client.profileIncrementValue('', 1);
      client.profileIncrementValue('P', double.nan);
      client.profileAddMultiValues('T', []);
      client.profileAddMultiValues('T', [1]);
      client.profileSetMultiValues('__x__', ['a']);

      expect(backend.records, isEmpty);
    });
  });

  group('opt out', () {
    test('records nothing, and remembers the choice after a restart', () {
      client.setOptOut(true);
      client.recordEvent('A');
      client.onUserLogin({'Identity': 'u1'});
      client.profileSet({'a': 1});
      client.start();

      expect(backend.records, isEmpty);
      expect(newClient().isOptedOut, isTrue);

      client.setOptOut(false);
      client.recordEvent('B');
      expect(backend.records.single.name, 'B');
    });

    test('can still allow the SDK\'s own events', () {
      client.setOptOut(true, true);
      client.recordEvent('A');
      client.start();

      expect(backend.records.map((r) => r.name), ['App Launched']);
    });
  });

  group('settings', () {
    test('offline mode goes to the backend', () {
      client.setOffline(true);
      expect(backend.offline, isTrue);
    });

    test('location is sent once and checked', () {
      client.setLocation(91, 0);
      expect(backend.records, isEmpty);

      client.setLocation(24.7, 46.7);
      expect(backend.records.last.location, (lat: 24.7, lng: 46.7));
      expect(writes().single.data['location'], {'lat': 24.7, 'lng': 46.7});

      client.recordEvent('Later');
      expect(backend.records.last.location, isNull);
    });

    test('the push token goes on the device entry, not on events', () {
      client.setPushToken('tok-123');
      client.recordEvent('Later');

      final [event, profile] = writes();
      expect(event.data['device'], isNot(contains('pushToken')));
      final devices = profile.data['devices'] as Map;
      expect((devices[client.deviceId] as Map)['pushToken'], 'tok-123');
      expect(newClient().deviceId, client.deviceId);

      client.setPushToken('');
      client.setPushToken('x' * 513);
      expect(backend.records, hasLength(2));
    });

    test('a push from the dashboard counts a click, others are ignored', () {
      client.pushNotificationClicked({'nabdCampaignId': 'job-1', 'url': '/x'});
      client.pushNotificationViewed({'nabdCampaignId': 'job-1'});
      client.pushNotificationClicked({'google.message_id': 'x'});
      client.pushNotificationClicked({'nabdCampaignId': 5});
      client.pushNotificationClicked({'nabdCampaignId': ''});

      expect(backend.records.map((r) => r.name), [
        'Notification Clicked',
        'Notification Viewed',
      ]);
      expect(backend.records.first.props, {
        'campaignId': 'job-1',
        'channel': 'push',
      });
    });

    test('signing out tells the server which profile the phone is in now', () {
      client.setPushToken('tok');
      client.onUserLogin({'Identity': 'u1'});
      final before = backend.records.length;
      client.logout();

      expect(backend.records, hasLength(before + 1));
      final touch = backend.records.last;
      expect(touch.type, NabdRecordType.profile);
      expect(touch.identity, isNull);
      expect(touch.anonId, client.anonId);
      expect(touch.pushToken, 'tok');
    });

    test('signing out without a push token sends nothing extra', () {
      client.onUserLogin({'Identity': 'u1'});
      final before = backend.records.length;
      client.logout();
      expect(backend.records, hasLength(before));
    });

    test('an install referrer is an event and can be read back', () {
      client.pushInstallReferrer(source: 'ads', medium: 'cpc', campaign: 'eid');

      expect(backend.records.single.name, 'UTM Visited');
      expect(client.utm, (source: 'ads', medium: 'cpc', campaign: 'eid'));
    });
  });

  group('visits and counters', () {
    test('the first launch starts a visit and records App Launched', () {
      client.start();

      expect(backend.records.single.name, 'App Launched');
      expect(backend.records.single.session, isNotNull);
      expect(client.launchCount, 1);
      expect(client.visitCount, 1);
      expect(client.lastVisit!.toUtc(), now);
      expect(client.previousVisit, isNull);
    });

    test('events in a visit share its session', () {
      client.start();
      client.recordEvent('A');

      expect(backend.records[1].session, backend.records[0].session);
    });

    test('coming back soon continues the visit, later starts a new one', () {
      client.start();
      now = now.add(const Duration(minutes: 10));
      client.touch();
      expect(client.visitCount, 1);
      expect(backend.records, hasLength(1));

      now = now.add(const Duration(minutes: 21));
      client.touch();
      expect(client.visitCount, 2);
      expect(backend.records.map((r) => r.name), [
        'App Launched',
        'App Launched',
      ]);
      expect(backend.records[1].session, isNot(backend.records[0].session));
      expect(client.previousVisit!.toUtc(), DateTime.utc(2026, 1, 1, 10));
    });

    test('activity keeps a long visit alive', () {
      client.start();
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(minutes: 15));
        client.recordEvent('Tick');
      }
      now = now.add(const Duration(minutes: 15));
      client.touch();

      expect(client.visitCount, 1);
    });

    test('launches and visits are counted across restarts', () {
      client.start();
      final again = newClient()..start();

      expect(again.launchCount, 2);
      expect(again.visitCount, 2); // A cold start is a new visit.
    });

    test('event counts, first and last time', () {
      client.recordEvent('Buy');
      now = now.add(const Duration(hours: 1));
      client.recordEvent('Buy');
      client.recordEvent('Other');

      final log = client.eventLog('Buy')!;
      expect(log.count, 2);
      expect(log.firstTime.toUtc(), DateTime.utc(2026, 1, 1, 10));
      expect(log.lastTime.toUtc(), DateTime.utc(2026, 1, 1, 11));
      expect(client.eventLog('Never'), isNull);
      expect(client.eventHistory().keys, containsAll(['Buy', 'Other']));
      expect(newClient().eventLog('Buy')!.count, 2);
    });

    test('session time counts from the start of the visit', () {
      client.start();
      now = now.add(const Duration(minutes: 5));
      expect(client.sessionElapsed, const Duration(minutes: 5));
    });
  });

  test('a corrupt saved state does not break startup', () {
    storage.values[PreferencesStorage.eventLogKey] = '{not json';
    storage.values[PreferencesStorage.statsKey] = '[1]';
    storage.values[PreferencesStorage.profileKey] = '5';

    final broken = newClient()..start();
    expect(broken.launchCount, 1);
    expect(broken.eventHistory().keys, ['App Launched']);
  });
}
