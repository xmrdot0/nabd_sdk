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

    // Completes once the server has answered every pending write.
    final firestore = FirebaseFirestore.instanceFor(app: Firebase.app('nabd'));
    await firestore.waitForPendingWrites().timeout(const Duration(seconds: 60));
    await Future<void>.delayed(const Duration(seconds: 2));

    expect(logs.where((line) => line.contains('[Nabd]')), isEmpty);
  });
}
