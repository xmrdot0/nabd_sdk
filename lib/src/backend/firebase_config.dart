import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

// Phase 0 is hard-coded on purpose. These values identify the Nabd Firebase
// project (not the host app's). They are not secrets: access is controlled by
// firebase/firestore.rules.
const _projectId = 'nabd-phase0';
const _messagingSenderId = '477992648397';
const _androidApiKey = 'AIzaSyC7bQWNa3LApocrOYQmXGWSVKut8qkVHys';
const _androidAppId = '1:477992648397:android:dffac9315b59c032bdf384';
const _iosApiKey = 'AIzaSyD263z8zjuaqY4WZN02QVVMHfUhtertEXg';
const _iosAppId = '1:477992648397:ios:c15b7da5a0032949bdf384';

/// Null on platforms other than Android and iOS.
FirebaseOptions? nabdFirebaseOptions() {
  if (kIsWeb || _projectId.isEmpty) return null;
  final (apiKey, appId) = switch (defaultTargetPlatform) {
    TargetPlatform.android => (_androidApiKey, _androidAppId),
    TargetPlatform.iOS => (_iosApiKey, _iosAppId),
    _ => ('', ''),
  };
  if (apiKey.isEmpty || appId.isEmpty) return null;
  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    projectId: _projectId,
    messagingSenderId: _messagingSenderId,
  );
}
