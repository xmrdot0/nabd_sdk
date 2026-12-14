import 'package:firebase_core/firebase_core.dart';

/// Web app config of the Nabd project. Not secret: access is controlled by
/// ../firebase/firestore.rules.
const nabdOptions = FirebaseOptions(
  apiKey: 'AIzaSyBs-imxVB0Ae1yN0RMaG8drQNyHjxjox1s',
  appId: '1:477992648397:web:ca7affdc104969fdbdf384',
  projectId: 'nabd-phase0',
  messagingSenderId: '477992648397',
  authDomain: 'nabd-phase0.firebaseapp.com',
);

/// Config for the local emulators (`--dart-define=USE_EMULATOR=true`).
const emulatorOptions = FirebaseOptions(
  apiKey: 'demo-key',
  appId: '1:1:web:1',
  projectId: 'demo-nabd',
  messagingSenderId: '1',
);
