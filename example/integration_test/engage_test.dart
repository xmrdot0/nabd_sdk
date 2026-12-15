import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nabd_engage/nabd_engage.dart';

/// Reads what was published to the live project and shows it, so this checks
/// the security rules from the phone's side too.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('campaigns and settings reach the phone', (tester) async {
    final logs = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      logs.add(message ?? '');
      print(message, wrapWidth: wrapWidth);
    };
    addTearDown(() => debugPrint = print);

    await Nabd.init(accountId: 'ACC-PILOT', token: 'sdk_test_example');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Nabd.inAppHost(child!),
        home: const Scaffold(body: Text('home')),
      ),
    );

    expect(await Nabd.fetchInApps(), isTrue);
    expect(await Nabd.fetchVariables(), isTrue);
    expect(await Nabd.getFeatureFlag('SmokeFlag', false), isTrue);
    expect(await Nabd.getProductConfigLong('SmokeNumber'), 42);
    expect(await Nabd.getVariable('SmokeText'), 'from-variant');
    expect(await Nabd.getVariants(), {'SmokeExp': 'only'});

    final inbox = await Nabd.getAllInboxMessages();
    expect(inbox.map((m) => m.title), ['Smoke title']);
    expect(await Nabd.getInboxMessageUnreadCount(), 1);
    await Nabd.markReadInboxMessageForId(inbox.single.id);
    expect(await Nabd.getInboxMessageUnreadCount(), 0);

    final units = await Nabd.getAllDisplayUnits();
    expect(units.single.content.data, {'route': '/smoke'});
    await Nabd.pushDisplayUnitViewedEvent(units.single.id);

    final action = Nabd.inAppActions.first.timeout(const Duration(seconds: 15));
    await Nabd.recordEvent('Smoke Trigger');
    for (
      var i = 0;
      i < 30 && find.text('Smoke title').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Smoke title'), findsOneWidget);

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect((await action).url, 'https://example.com/smoke');
    expect(find.text('Smoke title'), findsNothing);

    final firestore = FirebaseFirestore.instanceFor(app: Firebase.app('nabd'));
    await firestore.waitForPendingWrites().timeout(const Duration(seconds: 60));
    expect(logs.where((line) => line.contains('[Nabd]')), isEmpty);
  });
}
