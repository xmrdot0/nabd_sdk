import 'package:cloud_firestore/cloud_firestore.dart';

import '../../engage/content_source.dart';

/// Reads what the dashboard publishes. These collections hold marketing
/// content only, which the rules let anyone with the app's key read.
class FirestoreContentSource implements NabdContentSource {
  FirestoreContentSource(this._firestore, {required this.accountId});

  final FirebaseFirestore _firestore;
  final String accountId;

  static const _timeout = Duration(seconds: 15);

  @override
  Future<List<Map<String, Object?>>> fetchCampaigns() async {
    final snapshot = await _firestore
        .collection('campaigns')
        .where('accountId', isEqualTo: accountId)
        .where('status', isEqualTo: 'live')
        .limit(100)
        .get()
        .timeout(_timeout);
    return [
      for (final doc in snapshot.docs) {..._plain(doc.data()), 'id': doc.id},
    ];
  }

  @override
  Future<Map<String, Object?>?> fetchConfig() async {
    final doc = await _firestore
        .doc('config/$accountId')
        .get()
        .timeout(_timeout);
    final data = doc.data();
    return data == null ? null : _plain(data);
  }

  /// Timestamps become milliseconds, so everything can be saved as JSON.
  static Map<String, Object?> _plain(Map<String, Object?> data) => {
    for (final MapEntry(:key, :value) in data.entries) key: _value(value),
  };

  static Object? _value(Object? value) => switch (value) {
    Timestamp t => t.millisecondsSinceEpoch,
    Map<dynamic, dynamic> m => {
      for (final MapEntry(:key, :value) in m.entries) '$key': _value(value),
    },
    List<dynamic> l => [for (final e in l) _value(e)],
    _ => value,
  };
}
