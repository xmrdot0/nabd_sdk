import 'package:flutter/material.dart';
import 'package:nabd_engage/nabd_engage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Nabd.init(accountId: 'ACC-PILOT', token: 'sdk_test_example');
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // Shows in-app messages from the dashboard over every screen.
      builder: (context, child) => Nabd.inAppHost(child!),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nabd example')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            FilledButton(
              onPressed: () =>
                  Nabd.logEvent('Product Viewed', {'id': 'SKU-88'}),
              child: const Text('Log event'),
            ),
            FilledButton(
              onPressed: () => Nabd.onUserLogin({
                'Identity': 'user_123',
                'Name': 'Test User',
              }),
              child: const Text('Log in'),
            ),
            const OutlinedButton(
              onPressed: Nabd.logout,
              child: Text('Log out'),
            ),
            OutlinedButton(
              onPressed: () => Nabd.recordChargedEvent(
                {'Amount': 50.5, 'Currency': 'SAR'},
                [
                  {'name': 'Shirt', 'qty': 2},
                ],
              ),
              child: const Text('Charged event'),
            ),
            OutlinedButton(
              onPressed: () => Nabd.showInbox(context),
              child: const Text('Open inbox'),
            ),
          ],
        ),
      ),
    );
  }
}
