import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/nabd_engage.dart';
import 'package:nabd_engage/src/backend/firebase/firestore_backend.dart';
import 'package:nabd_engage/src/backend/nabd_backend.dart';
import 'package:nabd_engage/src/core/device_info.dart';
import 'package:nabd_engage/src/core/nabd_client.dart';
import 'package:nabd_engage/src/core/record.dart';
import 'package:nabd_engage/src/core/storage.dart';
import 'package:nabd_engage/src/core/validation.dart';

class FakeBackend implements NabdBackend {
  final records = <NabdRecord>[];

  @override
  void send(NabdRecord record) => records.add(record);

  bool? offline;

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
  late NabdClient client;

  const phone = NabdDeviceInfo(
    os: 'android',
    osVersion: '15',
    model: 'SM-S921B',
    brand: 'samsung',
    isPhysical: true,
    language: 'ar-SA',
    timezoneName: '+03',
    timezoneOffsetMinutes: 180,
    appVersion: '2.4.0',
    appBuild: '240',
    appId: 'com.example.app',
  );

  NabdClient newClient() =>
      NabdClient(backend: backend, storage: storage, device: phone);

  setUp(() {
    backend = FakeBackend();
    storage = MemoryStorage();
    client = newClient();
  });

  tearDown(() => Nabd.clientForTesting = null);

  group('identity', () {
    test('a new device is anonymous and keeps its ID after restart', () {
      expect(client.identity, isNull);
      expect(newClient().anonId, client.anonId);
    });

    test('login keeps the anonymous ID, so earlier events can be linked', () {
      final anonId = client.anonId;
      client.logEvent('Product Viewed');
      client.onUserLogin({'Identity': 'user_1', 'Name': 'Ahmed'});

      final login = backend.records.last;
      expect(login.type, NabdRecordType.login);
      expect(login.anonId, anonId);
      expect(login.identity, 'user_1');
      expect(login.props, {'Name': 'Ahmed'});
      expect(newClient().identity, 'user_1');
    });

    test('switching accounts starts a new anonymous ID', () {
      client.onUserLogin({'Identity': 'user_1'});
      final first = client.anonId;
      client.onUserLogin({'Identity': 'user_1'});
      expect(client.anonId, first);

      client.onUserLogin({'Identity': 'user_2'});
      expect(client.anonId, isNot(first));
    });

    test('logout starts a new anonymous profile', () {
      client.onUserLogin({'Identity': 'user_1'});
      final before = client.anonId;
      client.logout();

      expect(client.identity, isNull);
      expect(client.anonId, isNot(before));
    });

    test('logout while anonymous changes nothing', () {
      final before = client.anonId;
      client.logout();
      expect(client.anonId, before);
    });

    test('login without a usable Identity is ignored', () {
      client.onUserLogin({'Name': 'Ahmed'});
      client.onUserLogin({'Identity': '   '});
      client.onUserLogin({'Identity': 'x' * 201});

      expect(backend.records, isEmpty);
      expect(client.identity, isNull);
    });
  });

  group('device', () {
    test('every record carries the device and app details', () {
      client.logEvent('Product Viewed');
      client.onUserLogin({'Identity': 'user_1'});

      for (final record in backend.records) {
        expect(record.device, same(phone));
        expect(record.deviceId, client.deviceId);
      }
    });

    test('the device ID survives restarts, logout and account switches', () {
      final id = client.deviceId;
      client.onUserLogin({'Identity': 'user_1'});
      client.onUserLogin({'Identity': 'user_2'});
      client.logout();

      expect(client.deviceId, id);
      expect(newClient().deviceId, id);
      expect(id, startsWith('d-'));
    });
  });

  group('events', () {
    test('invalid names are dropped', () {
      for (final name in ['', r'$x', 'a.b', 'a:b', 'x' * 121]) {
        client.logEvent(name);
      }
      expect(backend.records, isEmpty);
    });

    test('unsupported properties are dropped, the rest are sent', () {
      client.logEvent('Product Viewed', {
        'id': 'SKU-88',
        'price': 32.5,
        'inStock': true,
        'nothing': null,
        'list': ['a'],
        'nan': double.nan,
        'long': 'x' * 1025,
      });

      expect(backend.records.single.props, {
        'id': 'SKU-88',
        'price': 32.5,
        'inStock': true,
      });
    });

    test('at most 50 properties are kept', () {
      client.logEvent('Big', {for (var i = 0; i < 60; i++) 'p$i': i});
      expect(backend.records.single.props, hasLength(50));
    });
  });

  group('Nabd', () {
    test('calls made while init is running keep their order', () async {
      Nabd.clientForTesting = Future.delayed(
        const Duration(milliseconds: 10),
        () => client,
      );
      Nabd.logEvent('First');
      Nabd.onUserLogin({'Identity': 'user_1'});
      await Nabd.logEvent('Second');

      expect(backend.records.map((r) => r.name), ['First', null, 'Second']);
      expect(backend.records.map((r) => r.identity), [
        null,
        'user_1',
        'user_1',
      ]);
    });

    test('calls before init, or after a failed one, do not throw', () async {
      await Nabd.logEvent('Ignored');
      Nabd.clientForTesting = Future.value(null);
      await Nabd.logEvent('Ignored');
      expect(backend.records, isEmpty);
    });
  });

  group('Firestore documents', () {
    List<NabdWrite> writes() =>
        FirestoreBackend.writesFor(backend.records.last, accountId: 'ACC');

    test('an anonymous event writes the event and touches the profile', () {
      client.logEvent('Product Viewed');

      expect(writes().map((w) => w.path), [
        'events/${backend.records.single.id}',
        'profiles/${client.anonId}',
      ]);
      expect(writes().first.data, isNot(contains('identity')));
    });

    test(
      'the device and app details are stored with the event and profile',
      () {
        client.logEvent('Product Viewed');
        final [event, profile] = writes();

        expect(event.data['device'], {
          'id': client.deviceId,
          'os': 'android',
          'osv': '15',
          'model': 'SM-S921B',
          'brand': 'samsung',
          'physical': true,
          'lang': 'ar-SA',
          'tz': '+03',
          'tzOffset': 180,
        });
        expect(event.data['app'], {
          'v': '2.4.0',
          'build': '240',
          'id': 'com.example.app',
        });
        final devices = profile.data['devices'] as Map;
        expect(devices.keys, [client.deviceId]);
        expect((devices[client.deviceId] as Map)['model'], 'SM-S921B');
      },
    );

    test('details that could not be read are left out', () {
      final bare = NabdClient(
        backend: backend,
        storage: storage,
        device: const NabdDeviceInfo(os: 'iOS'),
      )..logEvent('Product Viewed');
      final [event, _] = FirestoreBackend.writesFor(
        backend.records.last,
        accountId: 'ACC',
      );

      expect(event.data['device'], {'id': bare.deviceId, 'os': 'iOS'});
      expect(event.data, isNot(contains('app')));
    });

    test('a login also links the anonymous ID to the user', () {
      client.onUserLogin({'Identity': 'a/b'});

      expect(writes().map((w) => w.path), [
        'events/${backend.records.single.id}',
        'profiles/u_ACC:a%2Fb',
        'identities/u_ACC:a%2Fb',
        'anon/${client.anonId}',
      ]);
      expect(writes()[1].data, isNot(contains('properties')));
    });

    test('two apps can each have a user with the same ID', () {
      client.onUserLogin({'Identity': '42'});
      String profileOf(String account) => FirestoreBackend.writesFor(
        backend.records.last,
        accountId: account,
      )[1].path;

      expect(profileOf('ACC-ONE'), 'profiles/u_ACC-ONE:42');
      expect(profileOf('ACC-TWO'), 'profiles/u_ACC-TWO:42');
    });

    test('a colon in the user ID cannot be read as part of the account', () {
      client.onUserLogin({'Identity': 'shop:42'});

      expect(writes()[1].path, 'profiles/u_ACC:shop%3A42');
    });

    test('account IDs that would need encoding are refused', () {
      for (final id in ['ACC-123', 'com.shop_1', 'a' * 64]) {
        expect(isValidAccountId(id), isTrue, reason: id);
      }
      for (final id in ['', 'a b', 'a/b', 'a:b', 'متجر', 'a' * 65]) {
        expect(isValidAccountId(id), isFalse, reason: id);
      }
    });
  });
}
