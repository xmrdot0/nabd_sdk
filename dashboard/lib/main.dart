import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'data/firestore_admin_repository.dart';
import 'firebase_options.dart';
import 'screens/auth_gate.dart';

const _useEmulator = bool.fromEnvironment('USE_EMULATOR');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: _useEmulator ? emulatorOptions : nabdOptions,
  );
  if (_useEmulator) {
    FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8089);
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
  }

  runApp(
    MaterialApp(
      title: 'Nabd Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFFFF5A36)),
      home: AuthGate(
        auth: FirebaseAuth.instance,
        repository: FirestoreAdminRepository(FirebaseFirestore.instance),
      ),
    ),
  );
}
