/// Where campaigns and settings come from. Firestore in phase 0.
abstract interface class NabdContentSource {
  /// Live campaigns of this app, as maps with an `id`. Times are milliseconds.
  Future<List<Map<String, Object?>>> fetchCampaigns();

  /// The published settings of this app, or null when there are none.
  Future<Map<String, Object?>?> fetchConfig();
}
