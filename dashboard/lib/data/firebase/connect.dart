import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../admin_repository.dart';
import '../auth.dart';
import 'firebase_admin_auth.dart';
import 'firebase_options.dart';
import 'firestore_admin_repository.dart';

const _useEmulator = bool.fromEnvironment('USE_EMULATOR');

Future<({AdminAuth auth, AdminRepository repository})> connectFirebase() async {
  await Firebase.initializeApp(
    options: _useEmulator ? emulatorOptions : nabdOptions,
  );
  if (_useEmulator) {
    FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8089);
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
  }
  return (
    auth: FirebaseAdminAuth(FirebaseAuth.instance),
    repository: FirestoreAdminRepository(FirebaseFirestore.instance),
  );
}
