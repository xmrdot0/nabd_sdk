import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
// Not exported by the package, and needed for the workaround below.
// ignore: implementation_imports
import 'package:cloud_firestore_platform_interface/src/method_channel/method_channel_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../core/log.dart';
import '../core/record.dart';
import 'nabd_backend.dart';

/// One document to write. Writes always merge into what is there.
typedef NabdWrite = ({String path, Map<String, Object?> data});

const _sdkVersion = '0.1.0';
const _eventLifetime = Duration(days: 90);

/// Writes straight to Firestore. The SDK never reads: the security rules deny
/// it, so the public API key cannot be used to download anyone's data.
///
/// Firestore keeps unsent writes on disk and sends them when back online.
class FirestoreBackend implements NabdBackend {
  FirestoreBackend(this._firestore, {required this.accountId});

  /// A named app, so the host app's own Firebase project is left alone.
  static const appName = 'nabd';

  static Future<FirestoreBackend> connect(
    FirebaseOptions options, {
    required String accountId,
  }) async {
    FirebaseApp? app;
    for (final existing in Firebase.apps) {
      if (existing.name == appName) app = existing; // Survives hot restart.
    }
    app ??= await Firebase.initializeApp(name: appName, options: options);
    _supportHostWithoutFirebase(app);
    return FirestoreBackend(
      FirebaseFirestore.instanceFor(app: app),
      accountId: accountId,
    );
  }

  /// cloud_firestore creates its platform object from the host app's default
  /// Firebase app, and throws when there is none, even though we pass our own.
  /// Creating it from ours first avoids that. Without this, nothing is recorded
  /// in apps that don't use Firebase themselves.
  static void _supportHostWithoutFirebase(FirebaseApp app) {
    if (Firebase.apps.any((other) => other.name == defaultFirebaseAppName)) {
      return;
    }
    FirebaseFirestorePlatform.instance = MethodChannelFirebaseFirestore(
      app: app,
      databaseId: '(default)',
    );
  }

  final FirebaseFirestore _firestore;
  final String accountId;

  @override
  void send(NabdRecord record) {
    final batch = _firestore.batch();
    for (final write in writesFor(record, accountId: accountId)) {
      batch.set(
        _firestore.doc(write.path),
        write.data,
        SetOptions(merge: true),
      );
    }
    // Not awaited: the future completes only once the server has the write,
    // which can be days later on an offline device.
    batch.commit().catchError((Object error) {
      nabdLog('Write rejected: $error');
    });
  }

  /// Turns a record into documents. Pure, so it can be tested on its own.
  @visibleForTesting
  static List<NabdWrite> writesFor(
    NabdRecord record, {
    required String accountId,
  }) {
    final identity = record.identity;
    // Prefixed and encoded, because a customer's ID may contain "/".
    final userKey = identity == null
        ? null
        : 'u_${Uri.encodeComponent(identity)}';
    final profileId = userKey ?? record.anonId;
    final isLogin = record.type == NabdRecordType.login;

    return [
      (
        path: 'events/${record.id}',
        data: {
          'accountId': accountId,
          'type': record.type.name,
          if (record.name != null) 'name': record.name,
          'ts': Timestamp.fromDate(record.ts),
          'receivedAt': FieldValue.serverTimestamp(),
          'expireAt': Timestamp.fromDate(record.ts.add(_eventLifetime)),
          'anonId': record.anonId,
          'identity': ?identity,
          'profileId': profileId,
          'props': record.props,
          'device': {'os': kIsWeb ? 'web' : defaultTargetPlatform.name},
          'sdk': {'name': 'flutter', 'v': _sdkVersion},
        },
      ),
      (
        path: 'profiles/$profileId',
        data: {
          'accountId': accountId,
          'identity': ?identity,
          if (isLogin) 'anonIds': FieldValue.arrayUnion([record.anonId]),
          // Left out when empty: merging an empty map would erase the field.
          if (isLogin && record.props.isNotEmpty) 'properties': record.props,
          'lastSeen': FieldValue.serverTimestamp(),
        },
      ),
      if (isLogin) ...[
        (
          path: 'identities/$userKey',
          data: {
            'accountId': accountId,
            'identity': identity,
            'anonIds': FieldValue.arrayUnion([record.anonId]),
            'updatedAt': FieldValue.serverTimestamp(),
          },
        ),
        // Events sent before login keep their anonId. This link is how they
        // are attributed to the user when querying.
        (
          path: 'anon/${record.anonId}',
          data: {
            'accountId': accountId,
            'identity': identity,
            'profileId': profileId,
            'linkedAt': FieldValue.serverTimestamp(),
          },
        ),
      ],
    ];
  }
}
