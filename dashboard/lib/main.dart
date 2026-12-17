import 'package:flutter/material.dart';

import 'data/connect.dart';
import 'screens/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (:auth, :repository) = await connectBackend();

  runApp(
    MaterialApp(
      title: 'Nabd Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFFFF5A36)),
      home: AuthGate(auth: auth, repository: repository),
    ),
  );
}
