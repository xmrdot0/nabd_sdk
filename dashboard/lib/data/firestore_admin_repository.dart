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
  Future<List<Project>> projects() async {
    final (named, recent) = await (
      _db.collection('projects').get(),
      _profiles.orderBy('lastSeen', descending: true).limit(500).get(),
    ).wait;
    return mergeProjects(
      {for (final doc in named.docs) doc.id: asText(doc.data()['name'])},
      [for (final doc in recent.docs) asText(doc.data()['accountId'])],
    );
  }

  /// Filtering by project needs the indexes in
  /// `firebase/firestore.indexes.json`.
  Query<Map<String, dynamic>> _inProject(
    Query<Map<String, dynamic>> query,
    String? accountId,
  ) => accountId == null
      ? query
      : query.where('accountId', isEqualTo: accountId);

  @override
  Future<Stats> stats({String? accountId}) async {
    final yesterday = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    final events = _inProject(_events, accountId);
    final profiles = _inProject(_profiles, accountId);
    final counts = await Future.wait([
      events.count().get(),
      // Ordered so that the same index serves this and the event list.
      events
          .where('ts', isGreaterThan: yesterday)
          .orderBy('ts', descending: true)
          .count()
          .get(),
      profiles.count().get(),
      profiles.where('identity', isNull: false).count().get(),
    ]);
    final [all, lastDay, allProfiles, identified] = [
      for (final snapshot in counts) snapshot.count ?? 0,
    ];
    return Stats(
      events: all,
      eventsLastDay: lastDay,
      profiles: allProfiles,
      identifiedProfiles: identified,
    );
  }

  @override
  Stream<List<EventItem>> watchEvents({
    String? accountId,
    String? name,
    int limit = 100,
  }) {
    var query = _inProject(_events, accountId);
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
  Stream<List<ProfileItem>> watchProfiles({
    String? accountId,
    int limit = 200,
  }) {
    return _inProject(_profiles, accountId)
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
