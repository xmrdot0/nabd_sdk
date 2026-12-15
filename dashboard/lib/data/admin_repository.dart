import 'models.dart';

/// Read-only access to the collected data.
abstract interface class AdminRepository {
  /// Whether this signed-in account may read the data.
  Future<bool> isAdmin(String uid);

  /// The apps to choose between.
  Future<List<Project>> projects();

  /// A null [accountId] means all projects, here and below.
  Future<Stats> stats({String? accountId});

  /// Newest first, updating live. [name] filters by exact event name.
  Stream<List<EventItem>> watchEvents({
    String? accountId,
    String? name,
    int limit = 100,
  });

  /// Newest first, updating live, across all of a user's IDs.
  Stream<List<EventItem>> watchUserEvents(
    List<String> profileIds, {
    int limit = 200,
  });

  /// Most recently seen first.
  Stream<List<ProfileItem>> watchProfiles({String? accountId, int limit = 200});

  Stream<ProfileItem?> watchProfile(String id);
}
