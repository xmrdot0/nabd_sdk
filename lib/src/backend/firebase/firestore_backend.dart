import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
// Not exported by the package, and needed for the workaround below.
// ignore: implementation_imports
import 'package:cloud_firestore_platform_interface/src/method_channel/method_channel_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../core/device_info.dart';
import '../../core/log.dart';
import '../../core/record.dart';
import '../../core/version.dart';
import '../nabd_backend.dart';

/// One document to write. Writes always merge into what is there.
typedef NabdWrite = ({String path, Map<String, Object?> data});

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

  /// For reading what the dashboard publishes. Records go through [send].
  FirebaseFirestore get firestore => _firestore;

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

  @override
  void setOffline(bool offline) {
    final result = offline
        ? _firestore.disableNetwork()
        : _firestore.enableNetwork();
    result.catchError((Object error) {
      nabdLog('Could not change offline mode: $error');
    });
  }

  static Map<String, Object> _deviceFields(NabdRecord record) {
    final device = record.device;
    return {
      'id': record.deviceId,
      'os': device.os,
      'osv': ?device.osVersion,
      'model': ?device.model,
      'brand': ?device.brand,
      'physical': ?device.isPhysical,
      'lang': ?device.language,
      'tz': ?device.timezoneName,
      'tzOffset': ?device.timezoneOffsetMinutes,
    };
  }

  static Map<String, Object> _appFields(NabdDeviceInfo device) => {
    'v': ?device.appVersion,
    'build': ?device.appBuild,
    'id': ?device.appId,
  };

  static Map<String, Object>? _locationField(NabdRecord record) {
    final location = record.location;
    return location == null ? null : {'lat': location.lat, 'lng': location.lng};
  }

  /// `properties` for the profile: plain values, and the operations that need
  /// Firestore to apply them to what is already stored.
  static Map<String, Object> _propertyChanges(NabdRecord record) {
    final changes = <String, Object>{...record.props};
    for (final NabdProfileOp(:kind, :key, :value) in record.profileOps) {
      changes[key] = switch (kind) {
        NabdProfileOpKind.remove => FieldValue.delete(),
        NabdProfileOpKind.replaceList => value! as List<String>,
        NabdProfileOpKind.addToList => FieldValue.arrayUnion(
          value! as List<String>,
        ),
        NabdProfileOpKind.removeFromList => FieldValue.arrayRemove(
          value! as List<String>,
        ),
        NabdProfileOpKind.increment => FieldValue.increment(value! as num),
      };
    }
    return changes.isEmpty ? const {} : {'properties': changes};
  }

  /// Turns a record into documents. Pure, so it can be tested on its own.
  @visibleForTesting
  static List<NabdWrite> writesFor(
    NabdRecord record, {
    required String accountId,
  }) {
    final identity = record.identity;
    // Holds the account, so that two apps can each have a user "42". The ID is
    // encoded because it may contain "/", which also keeps ":" out of it.
    final userKey = identity == null
        ? null
        : 'u_$accountId:${Uri.encodeComponent(identity)}';
    final profileId = userKey ?? record.anonId;
    final isLogin = record.type == NabdRecordType.login;
    final isProfileChange = record.type == NabdRecordType.profile;

    return [
      if (!isProfileChange)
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
            'device': _deviceFields(record),
            if (_appFields(record.device).isNotEmpty)
              'app': _appFields(record.device),
            'items': ?record.items,
            'session': ?record.session,
            'sdk': {'name': 'flutter', 'v': nabdSdkVersion},
          },
        ),
      (
        path: 'profiles/$profileId',
        data: {
          'accountId': accountId,
          'identity': ?identity,
          if (isLogin) 'anonIds': FieldValue.arrayUnion([record.anonId]),
          // Left out when empty: merging an empty map would erase the field.
          if (isLogin || isProfileChange) ..._propertyChanges(record),
          'location': ?_locationField(record),
          // One entry per phone, so a user on two phones keeps two.
          'devices': {
            record.deviceId: {
              ..._deviceFields(record),
              'app': _appFields(record.device),
              'pushToken': ?record.pushToken,
              'lastSeen': FieldValue.serverTimestamp(),
            },
          },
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
