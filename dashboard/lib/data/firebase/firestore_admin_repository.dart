import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../admin_repository.dart';
import '../experiment.dart';
import '../models.dart';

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
  Future<Access?> access(String uid) async {
    final doc = await _db.doc('admins/$uid').get();
    return accessFrom(doc.data());
  }

  @override
  Future<List<Project>> projects(Access access) async {
    // A company admin may not list apps, only look up their own by ID.
    if (access.accounts case final accounts?) {
      final docs = await Future.wait([
        for (final id in accounts) _db.doc('projects/$id').get(),
      ]);
      return mergeProjects({
        for (final doc in docs) doc.id: asText(doc.data()?['name']),
      }, const []);
    }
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
  Future<List<EventItem>> eventsSince(
    DateTime since, {
    String? accountId,
    required int limit,
  }) async {
    final snapshot = await _inProject(_events, accountId)
        .where('ts', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
        .orderBy('ts', descending: true)
        .limit(limit)
        .get();
    return [
      for (final doc in snapshot.docs)
        EventItem.fromMap(doc.id, _plain(doc.data())),
    ];
  }

  @override
  Stream<List<EventItem>> watchUserEvents(
    List<String> profileIds, {
    String? accountId,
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
      _inProject(_events, accountId)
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

  // ---- Published to the SDK

  @override
  Stream<List<CampaignItem>> watchCampaigns(String accountId) {
    // Sorted here, so that no extra index is needed.
    return _db
        .collection('campaigns')
        .where('accountId', isEqualTo: accountId)
        .snapshots()
        .map((snapshot) {
          final all = [
            for (final doc in snapshot.docs)
              CampaignItem.fromMap(doc.id, _plain(doc.data())),
          ];
          final epoch = DateTime.fromMillisecondsSinceEpoch(0);
          all.sort(
            (a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch),
          );
          return all;
        });
  }

  @override
  Future<void> saveCampaign(CampaignItem campaign) async {
    final data = <String, Object?>{
      ...campaign.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
      if (campaign.startAt != null)
        'startAt': Timestamp.fromDate(campaign.startAt!),
      if (campaign.endAt != null) 'endAt': Timestamp.fromDate(campaign.endAt!),
    };
    final collection = _db.collection('campaigns');
    final id = campaign.id;
    if (id == null) {
      await collection.add({...data, 'createdAt': Timestamp.now()});
    } else {
      // Replaces the document, so that cleared options are really removed.
      await collection.doc(id).set({
        ...data,
        'createdAt': Timestamp.fromDate(campaign.createdAt!),
      });
    }
  }

  @override
  Future<void> setCampaignStatus(String id, String status) => _db
      .doc('campaigns/$id')
      .update({'status': status, 'updatedAt': FieldValue.serverTimestamp()});

  @override
  Future<void> deleteCampaign(String id) => _db.doc('campaigns/$id').delete();

  @override
  Future<CampaignStats> campaignStats(
    String accountId,
    String campaignId,
  ) async {
    Future<int> count(String event) async {
      final snapshot = await _events
          .where('accountId', isEqualTo: accountId)
          .where('name', isEqualTo: event)
          .orderBy('ts', descending: true)
          .limit(500)
          .get();
      return snapshot.docs
          .where((d) => asMap(d.data()['props'])['campaignId'] == campaignId)
          .length;
    }

    final [viewed, clicked, dismissed] = await Future.wait([
      count('Notification Viewed'),
      count('Notification Clicked'),
      count('Notification Dismissed'),
    ]);
    return CampaignStats(
      viewed: viewed,
      clicked: clicked,
      dismissed: dismissed,
    );
  }

  @override
  Future<ConfigItem> loadConfig(String accountId) async {
    final doc = await _db.doc('config/$accountId').get();
    final data = doc.data();
    return data == null ? const ConfigItem() : ConfigItem.fromMap(_plain(data));
  }

  @override
  Future<void> saveConfig(String accountId, ConfigItem config) =>
      _db.doc('config/$accountId').set({
        'accountId': accountId,
        'values': config.values,
        'experiments': config.experiments,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  // ---- Push

  @override
  Future<PushSettings?> pushSettings(String accountId) async {
    final data = (await _db.doc('pushSettings/$accountId').get()).data();
    if (data == null) return null;
    final project = asText(data['projectId']);
    final email = asText(data['clientEmail']);
    return project == null || email == null
        ? null
        : PushSettings(projectId: project, clientEmail: email);
  }

  @override
  Future<PushSettings> savePushCredentials(
    String accountId,
    String json,
  ) async {
    final parsed = parseServiceAccount(json);
    final batch = _db.batch();
    batch.set(_db.doc('secrets/$accountId'), {
      'accountId': accountId,
      'serviceAccount': json,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_db.doc('pushSettings/$accountId'), {
      'accountId': accountId,
      'projectId': parsed.projectId,
      'clientEmail': parsed.clientEmail,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return PushSettings(
      projectId: parsed.projectId,
      clientEmail: parsed.clientEmail,
    );
  }

  @override
  Future<void> queuePush(PushDraft draft) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Not signed in.');
    await _db.collection('pushJobs').add({
      'accountId': draft.accountId,
      'title': draft.title,
      'body': draft.body,
      if (draft.imageUrl.isNotEmpty) 'imageUrl': draft.imageUrl,
      if (draft.data.isNotEmpty) 'data': draft.data,
      if (!draft.rules.isEmpty) 'where': draft.rules.toMap(),
      if (draft.titleB.isNotEmpty) ...{
        'titleB': draft.titleB,
        'bodyB': draft.bodyB,
      },
      if (draft.holdout > 0) 'holdout': draft.holdout,
      if (draft.goal.isNotEmpty) ...{
        'goal': draft.goal,
        'goalHours': draft.goalHours,
      },
      if (draft.sendAt == null)
        'status': 'queued'
      else ...{
        'status': 'scheduled',
        'sendAt': Timestamp.fromDate(draft.sendAt!),
      },
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': uid,
    });
  }

  @override
  Future<void> cancelPush(String id) =>
      _db.doc('pushJobs/$id').update({'status': 'cancelled'});

  @override
  Stream<List<PushJobItem>> watchPushJobs(String accountId) {
    return _db
        .collection('pushJobs')
        .where('accountId', isEqualTo: accountId)
        .snapshots()
        .map((snapshot) {
          final all = [
            for (final doc in snapshot.docs)
              PushJobItem.fromMap(doc.id, _plain(doc.data())),
          ];
          final epoch = DateTime.fromMillisecondsSinceEpoch(0);
          all.sort(
            (a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch),
          );
          return all;
        });
  }

  @override
  Future<PushData> pushData(String accountId, PushJobItem job) async {
    final sent = job.startedAt ?? job.createdAt ?? DateTime.now();
    Future<List<EventItem>> events(String name, DateTime? until) async {
      var query = _events
          .where('accountId', isEqualTo: accountId)
          .where('name', isEqualTo: name)
          .where(
            'ts',
            isGreaterThanOrEqualTo: Timestamp.fromDate(
              sent.subtract(clockSlack),
            ),
          );
      if (until != null) {
        query = query.where(
          'ts',
          isLessThanOrEqualTo: Timestamp.fromDate(until),
        );
      }
      final snapshot = await query
          .orderBy('ts', descending: true)
          .limit(pushEventLimit)
          .get();
      return [
        for (final doc in snapshot.docs)
          EventItem.fromMap(doc.id, _plain(doc.data())),
      ];
    }

    final goal = job.goal;
    final (audience, opens, goals) = await (
      _db.collection('pushJobs/${job.id}/audience').get(),
      events('Notification Clicked', null),
      goal == null
          ? Future.value(<EventItem>[])
          : events(goal, sent.add(Duration(hours: job.goalHours))),
    ).wait;
    return PushData(
      audience: audienceFrom([for (final doc in audience.docs) doc.data()]),
      opens: opens,
      goals: goals,
    );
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
