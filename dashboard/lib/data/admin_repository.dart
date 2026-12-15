import 'models.dart';

/// The collected data, and what is published back to the apps.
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
}
