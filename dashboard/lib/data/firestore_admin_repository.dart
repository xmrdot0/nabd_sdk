import 'package:cloud_firestore/cloud_firestore.dart';

import 'admin_repository.dart';
import 'models.dart';

/// Firestore accepts at most this many values in a `whereIn` filter.
const maxIdsPerQuery = 30;

class FirestoreAdminRepository implements AdminRepository {
  FirestoreAdminRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _events =>
      _db.collection('events');
  CollectionReference<Map<String, dynamic>> get _profiles =>
      _db.collection('profiles');

  @override
  Future<bool> isAdmin(String uid) async {
    final doc = await _db.doc('admins/$uid').get();
    return doc.exists;
  }

  @override
  Future<Stats> stats() async {
    final yesterday = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    final counts = await Future.wait([
      _events.count().get(),
      _events.where('ts', isGreaterThan: yesterday).count().get(),
      _profiles.count().get(),
      _profiles.where('identity', isNull: false).count().get(),
    ]);
    final [events, lastDay, profiles, identified] = [
      for (final snapshot in counts) snapshot.count ?? 0,
    ];
    return Stats(
      events: events,
      eventsLastDay: lastDay,
      profiles: profiles,
      identifiedProfiles: identified,
    );
  }

  @override
  Stream<List<EventItem>> watchEvents({String? name, int limit = 100}) {
    Query<Map<String, dynamic>> query = _events;
    if (name != null) query = query.where('name', isEqualTo: name);
    return _asEvents(query.orderBy('ts', descending: true).limit(limit));
  }

  @override
  Stream<List<EventItem>> watchUserEvents(
    List<String> profileIds, {
    int limit = 200,
  }) {
    // The user's own ID comes first, then the most recently linked ones.
    final ids = profileIds.length <= maxIdsPerQuery
        ? profileIds
        : [
            profileIds.first,
            ...profileIds.sublist(profileIds.length - maxIdsPerQuery + 1),
          ];
    return _asEvents(
      _events
          .where('profileId', whereIn: ids)
          .orderBy('ts', descending: true)
          .limit(limit),
    );
  }

  @override
  Stream<List<ProfileItem>> watchProfiles({int limit = 200}) {
    return _profiles
        .orderBy('lastSeen', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => [
            for (final doc in snapshot.docs)
              ProfileItem.fromMap(doc.id, _plain(doc.data())),
          ],
        );
  }

  @override
  Stream<ProfileItem?> watchProfile(String id) {
    return _profiles.doc(id).snapshots().map((doc) {
      final data = doc.data();
      return data == null ? null : ProfileItem.fromMap(doc.id, _plain(data));
    });
  }

  Stream<List<EventItem>> _asEvents(Query<Map<String, dynamic>> query) {
    return query.snapshots().map(
      (snapshot) => [
        for (final doc in snapshot.docs)
          EventItem.fromMap(doc.id, _plain(doc.data())),
      ],
    );
  }

  /// Replaces Firestore timestamps with [DateTime], so that the models and
  /// screens don't depend on Firestore.
  Map<String, dynamic> _plain(Map<String, dynamic> data) =>
      data.map((key, value) => MapEntry(key, _plainValue(value)));

  dynamic _plainValue(dynamic value) => switch (value) {
    Timestamp t => t.toDate(),
    Map<String, dynamic> m => _plain(m),
    List<dynamic> l => l.map(_plainValue).toList(),
    _ => value,
  };
}
