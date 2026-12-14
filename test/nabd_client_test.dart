import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/nabd_engage.dart';
import 'package:nabd_engage/src/backend/firestore_backend.dart';
import 'package:nabd_engage/src/backend/nabd_backend.dart';
import 'package:nabd_engage/src/core/nabd_client.dart';
import 'package:nabd_engage/src/core/record.dart';
import 'package:nabd_engage/src/core/storage.dart';

class FakeBackend implements NabdBackend {
  final records = <NabdRecord>[];

  @override
  void send(NabdRecord record) => records.add(record);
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

  NabdClient newClient() => NabdClient(backend: backend, storage: storage);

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

    test('a login also links the anonymous ID to the user', () {
      client.onUserLogin({'Identity': 'a/b'});

      expect(writes().map((w) => w.path), [
        'events/${backend.records.single.id}',
        'profiles/u_a%2Fb',
        'identities/u_a%2Fb',
        'anon/${client.anonId}',
      ]);
      expect(writes()[1].data, isNot(contains('properties')));
    });
  });
}
