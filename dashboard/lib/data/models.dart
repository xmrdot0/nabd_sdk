/// What the dashboard shows. Anyone holding the SDK's API key can write data,
/// so nothing here assumes a field exists or has the right type.
library;

class EventItem {
  const EventItem({
    required this.id,
    required this.type,
    required this.profileId,
    required this.anonId,
    this.name,
    this.identity,
    this.ts,
    this.props = const {},
    this.os,
    this.sdk,
    this.accountId,
  });

  factory EventItem.fromMap(String id, Map<String, dynamic> data) {
    final device = asMap(data['device']);
    final sdk = asMap(data['sdk']);
    return EventItem(
      id: id,
      type: asText(data['type']) ?? '?',
      name: asText(data['name']),
      profileId: asText(data['profileId']) ?? '',
      anonId: asText(data['anonId']) ?? '',
      identity: asText(data['identity']),
      ts: asDate(data['ts']),
      props: asMap(data['props']),
      os: asText(device['os']),
      sdk: sdk.isEmpty ? null : '${sdk['name']} ${sdk['v']}',
      accountId: asText(data['accountId']),
    );
  }

  final String id;
  final String type;
  final String? name;
  final String profileId;
  final String anonId;
  final String? identity;
  final DateTime? ts;
  final Map<String, dynamic> props;
  final String? os;
  final String? sdk;
  final String? accountId;

  String get title => name ?? (type == 'login' ? 'Login' : type);
}

/// One app. [id] is the account ID it passes to `Nabd.init`.
class Project {
  const Project({required this.id, required this.name});

  final String id;
  final String name;
}

/// Named projects, plus account IDs seen in the data that have no name yet.
List<Project> mergeProjects(
  Map<String, String?> named,
  Iterable<String?> seenIds,
) {
  final names = {
    for (final MapEntry(:key, :value) in named.entries) key: value ?? key,
  };
  for (final id in seenIds) {
    if (id != null && id.isNotEmpty) names.putIfAbsent(id, () => id);
  }
  return [
    for (final MapEntry(:key, :value) in names.entries)
      Project(id: key, name: value),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

class ProfileItem {
  const ProfileItem({
    required this.id,
    this.accountId,
    this.identity,
    this.properties = const {},
    this.anonIds = const [],
    this.lastSeen,
  });

  factory ProfileItem.fromMap(String id, Map<String, dynamic> data) {
    final anonIds = data['anonIds'];
    return ProfileItem(
      id: id,
      accountId: asText(data['accountId']),
      identity: asText(data['identity']),
      properties: asMap(data['properties']),
      anonIds: anonIds is List
          ? anonIds.whereType<String>().toList()
          : const [],
      lastSeen: asDate(data['lastSeen']),
    );
  }

  final String id;
  final String? accountId;
  final String? identity;
  final Map<String, dynamic> properties;
  final List<String> anonIds;
  final DateTime? lastSeen;

  String get title => identity ?? id;
  String? get displayName => asText(properties['Name']);

  /// Events before login were saved under the anonymous IDs, so a user's
  /// history is spread over all of these.
  List<String> get eventProfileIds => {id, ...anonIds}.toList();
}

class Stats {
  const Stats({
    required this.events,
    required this.eventsLastDay,
    required this.profiles,
    required this.identifiedProfiles,
  });

  final int events;
  final int eventsLastDay;
  final int profiles;
  final int identifiedProfiles;
}

String? asText(Object? value) => value is String ? value : null;

DateTime? asDate(Object? value) => value is DateTime ? value.toLocal() : null;

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry('$k', v)) : const {};
