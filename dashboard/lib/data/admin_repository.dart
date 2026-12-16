import 'experiment.dart';
import 'models.dart';

/// The collected data, and what is published back to the apps.
abstract interface class AdminRepository {
  /// What this signed-in account may see. Null if it is not an admin.
  Future<Access?> access(String uid);

  /// The apps to choose between.
  Future<List<Project>> projects(Access access);

  /// A null [accountId] means all projects, here and below. Only the owner may
  /// leave it out: the security rules refuse it from a company admin.
  Future<Stats> stats({String? accountId});

  /// Newest first, updating live. [name] filters by exact event name.
  Stream<List<EventItem>> watchEvents({
    String? accountId,
    String? name,
    int limit = 100,
  });

  /// The newest [limit] events from [since] on, read once, for analytics.
  Future<List<EventItem>> eventsSince(
    DateTime since, {
    String? accountId,
    required int limit,
  });

  /// Newest first, updating live, across all of a user's IDs.
  Stream<List<EventItem>> watchUserEvents(
    List<String> profileIds, {
    String? accountId,
    int limit = 200,
  });

  /// Most recently seen first.
  Stream<List<ProfileItem>> watchProfiles({String? accountId, int limit = 200});

  Stream<ProfileItem?> watchProfile(String id);

  // ---- Published to the SDK

  /// All campaigns of one app, newest first.
  Stream<List<CampaignItem>> watchCampaigns(String accountId);

  /// Creates the campaign, or replaces it when it has an ID.
  Future<void> saveCampaign(CampaignItem campaign);

  Future<void> setCampaignStatus(String id, String status);

  Future<void> deleteCampaign(String id);

  /// Counted from the latest 500 events of each kind.
  Future<CampaignStats> campaignStats(String accountId, String campaignId);

  Future<ConfigItem> loadConfig(String accountId);

  Future<void> saveConfig(String accountId, ConfigItem config);

  // ---- Push

  /// Null until a service account has been saved for the app.
  Future<PushSettings?> pushSettings(String accountId);

  /// Throws a [FormatException] for a file that is not a service account.
  /// The key can be written but never read back.
  Future<PushSettings> savePushCredentials(String accountId, String json);

  /// Queues the push. The server sends it within seconds, or at its `sendAt`.
  Future<void> queuePush(PushDraft draft);

  /// Works only while the push is still scheduled.
  Future<void> cancelPush(String id);

  Stream<List<PushJobItem>> watchPushJobs(String accountId);

  /// What is needed to compare the groups of a test push.
  Future<PushData> pushData(String accountId, PushJobItem job);
}
