import 'package:flutter/material.dart';
import 'package:nabd_engage/nabd_engage.dart';

import 'shop.dart';

/// The app's ID in Nabd. Keep it the same for an installed app: a phone that
/// has sent data under one ID cannot switch to another.
const demoAccountId = 'ACC-DEMO';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Nabd.init(accountId: demoAccountId, token: 'sdk_test_example');
  runApp(const DemoShopApp());
}
