import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/nabd_engage.dart';
import 'package:nabd_engage/src/backend/nabd_backend.dart';
import 'package:nabd_engage/src/core/record.dart';
import 'package:nabd_engage/src/engage/content_source.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class OtherBackend implements NabdBackend {
  final records = <NabdRecord>[];
  bool offline = false;

  @override
  void send(NabdRecord record) => records.add(record);

  @override
  void setOffline(bool value) => offline = value;
}

class OtherContent implements NabdContentSource {
  @override
  Future<List<Map<String, Object?>>> fetchCampaigns() async => [];

  @override
  Future<Map<String, Object?>?> fetchConfig() async => {
    'values': {'Flag': true},
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the public API runs on any backend, without Firebase', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final backend = OtherBackend();
    String? askedFor;
    Nabd.clientForTesting = null;
    Nabd.connectorForTesting =
        ({required accountId, required token, required region}) async {
          askedFor = '$accountId $token ${region.name}';
          return NabdConnection(backend: backend, content: OtherContent());
        };
    addTearDown(() {
      Nabd.connectorForTesting = null;
      Nabd.clientForTesting = null;
    });

    await Nabd.init(accountId: 'ACC', token: 't', region: NabdRegion.eu);
    await Nabd.onUserLogin({'Identity': '42'});
    await Nabd.logEvent('Bought');
    await Nabd.setOffline(true);

    expect(askedFor, 'ACC t eu');
    expect(backend.records.map((r) => r.name), [
      'App Launched',
      null,
      'Bought',
    ]);
    expect(backend.records.last.identity, '42');
    expect(backend.offline, isTrue);
    expect(await Nabd.fetchVariables(), isTrue);
    expect(await Nabd.getFeatureFlag('Flag', false), isTrue);
  });
}
