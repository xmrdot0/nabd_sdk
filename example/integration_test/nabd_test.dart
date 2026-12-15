import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nabd_engage/nabd_engage.dart';

/// Sends real data to the Firebase project and checks the server accepts it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the server accepts every write', (tester) async {
    final logs = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      logs.add(message ?? '');
      print(message, wrapWidth: wrapWidth);
    };
    addTearDown(() => debugPrint = print);

    await Nabd.init(accountId: 'ACC-PILOT', token: 'sdk_test_example');
    await Nabd.logEvent('Smoke Test Started');
    await Nabd.onUserLogin({'Identity': 'smoke_test_user', 'Name': 'Smoke'});
    await Nabd.logEvent('Product Viewed', {'id': 'SKU-88', 'price': 32.5});
    await Nabd.logout();
    await Nabd.logEvent('Smoke Test Finished');

    // Tier 1: everything below changes the profile or adds special events.
    await Nabd.onUserLogin({'Identity': 'tier1_smoke_user', 'Name': 'Tier1'});
    await Nabd.recordScreenView('Cart');
    await Nabd.recordChargedEvent(
      {'Amount': 50.5, 'Currency': 'SAR'},
      [
        {'name': 'Shirt', 'qty': 2},
        {'name': 'Cap', 'qty': 1},
      ],
    );
    await Nabd.profileSet({'Plan': 'free', 'Old': 'x'});
    await Nabd.profileRemoveValueForKey('Old');
    await Nabd.profileIncrementValue('Points', 5);
    await Nabd.profileIncrementValue('Points', 5);
    await Nabd.profileDecrementValue('Points', 3);
    await Nabd.profileAddMultiValues('Tags', ['a', 'b', 'c']);
    await Nabd.profileRemoveMultiValue('Tags', 'a');
    await Nabd.profileSetMultiValues('Fav', ['x', 'y']);
    await Nabd.setLocation(24.7136, 46.6753);
    await Nabd.setPushToken('smoke-test-token');
    await Nabd.pushInstallReferrer(
      source: 'smoke',
      medium: 'test',
      campaign: 'tier1',
    );
    await Nabd.setOffline(true);
    await Nabd.recordEvent('Recorded While Offline');
    await Nabd.setOffline(false);
    expect(await Nabd.getEventCount('Recorded While Offline'), 1);
    expect(await Nabd.getAppLaunchCount(), greaterThan(0));
    expect(await Nabd.profileGetProperty('Points'), 7);
    await Nabd.logout();

    // Completes once the server has answered every pending write.
    final firestore = FirebaseFirestore.instanceFor(app: Firebase.app('nabd'));
    await firestore.waitForPendingWrites().timeout(const Duration(seconds: 60));
    await Future<void>.delayed(const Duration(seconds: 2));

    expect(logs.where((line) => line.contains('[Nabd]')), isEmpty);
  });
}
