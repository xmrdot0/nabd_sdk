/// What the dashboard shows. Anyone holding the SDK's API key can write data,
/// so nothing here assumes a field exists or has the right type.
library;

import 'dart:convert';

import 'rules.dart';

/// A phone, as the SDK reported it. Every field can be missing: events from
/// SDK 0.1.0 only carry [os].
class DeviceDetails {
  const DeviceDetails({
    this.id,
    this.os,
    this.osVersion,
    this.model,
    this.brand,
    this.isPhysical,
    this.language,
    this.timezone,
    this.timezoneOffsetMinutes,
    this.appVersion,
    this.appBuild,
    this.appId,
    this.pushToken,
    this.lastSeen,
  });

  factory DeviceDetails.fromMap(Map<String, dynamic> device, [Object? app]) {
    final appMap = asMap(app ?? device['app']);
    final offset = device['tzOffset'];
    final physical = device['physical'];
    return DeviceDetails(
      id: asText(device['id']),
      os: asText(device['os']),
      osVersion: asText(device['osv']),
      model: asText(device['model']),
      brand: asText(device['brand']),
      isPhysical: physical is bool ? physical : null,
      language: asText(device['lang']),
      timezone: asText(device['tz']),
      timezoneOffsetMinutes: offset is int ? offset : null,
      appVersion: asText(appMap['v']),
      appBuild: asText(appMap['build']),
      appId: asText(appMap['id']),
      pushToken: asText(device['pushToken']),
      lastSeen: asDate(device['lastSeen']),
    );
  }

  final String? id;
  final String? os;
  final String? osVersion;
  final String? model;
  final String? brand;
  final bool? isPhysical;
  final String? language;
  final String? timezone;
  final int? timezoneOffsetMinutes;
  final String? appVersion;
  final String? appBuild;
  final String? appId;

  /// Never shown. Used to count phones once, however many profiles have them.
  final String? pushToken;
  final DateTime? lastSeen;

  bool get hasPushToken => pushToken != null && pushToken!.isNotEmpty;

  /// "Android 15", or just "iOS" when the version is unknown.
  String? get osLabel {
    final name = os;
    if (name == null) return null;
    final version = osVersion;
    return version == null ? name : '$name $version';
  }

  /// "samsung SM-S921B", without repeating the brand when the model has it.
  String? get modelLabel {
    final m = model;
    final b = brand;
    if (m == null) return b;
    if (b == null || m.toLowerCase().contains(b.toLowerCase())) return m;
    return '$b $m';
  }

  /// "2.4.0 (240)".
  String? get appLabel {
    final v = appVersion;
    if (v == null) return null;
    final build = appBuild;
    return build == null ? v : '$v ($build)';
  }

  /// "UTC+03:00", computed from the offset the phone reported.
  String? get utcOffsetLabel {
    final minutes = timezoneOffsetMinutes;
    if (minutes == null) return null;
    final abs = minutes.abs();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'UTC${minutes < 0 ? '-' : '+'}${two(abs ~/ 60)}:${two(abs % 60)}';
  }

  /// Label and value rows for display. Missing details are left out.
  Map<String, Object?> get rows => {
    if (modelLabel != null) 'device': modelLabel,
    if (osLabel != null) 'os': osLabel,
    if (isPhysical != null)
      'physical': isPhysical! ? 'real device' : 'emulator',
    if (appLabel != null) 'app version': appLabel,
    if (appId != null) 'app id': appId,
    if (language != null) 'language': language,
    if (utcOffsetLabel != null)
      'time zone': timezone == null
          ? utcOffsetLabel
          : '$utcOffsetLabel ($timezone)',
    if (id != null) 'device id': id,
  };

  /// Profile devices only: events never carry the token.
  Map<String, Object?> get profileRows => {
    ...rows,
    'push': hasPushToken ? 'registered' : 'no token',
  };

  /// One line for a list subtitle: "Pixel 8 · Android 15".
  String get summary => [?modelLabel, ?osLabel].isEmpty
      ? '?'
      : [?modelLabel, ?osLabel].join(' · ');
}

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
    this.device = const DeviceDetails(),
    this.items = const [],
    this.session,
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
      device: DeviceDetails.fromMap(device, data['app']),
      items: [
        for (final item
            in data['items'] is List ? data['items'] as List : const [])
          if (item is Map) asMap(item),
      ],
      session: asText(data['session']),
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
  final DeviceDetails device;

  /// What was bought, for "Charged" events.
  final List<Map<String, dynamic>> items;
  final String? session;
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

/// What a signed-in admin may see. The security rules enforce the same.
class Access {
  /// Every app.
  const Access.owner() : accounts = null;

  /// Only these apps.
  const Access.company(List<String> this.accounts);

  /// Null for the owner.
  final List<String>? accounts;

  bool get isOwner => accounts == null;
}

/// Reads an `admins` record. Null means this account is not an admin.
Access? accessFrom(Map<String, dynamic>? record) {
  if (record == null) return null;
  if (record['owner'] == true) return const Access.owner();
  final accounts = record['accounts'];
  return Access.company([
    if (accounts is List)
      for (final id in accounts)
        if (id is String && id.isNotEmpty) id,
  ]);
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
    this.devices = const [],
    this.location,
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
      devices: _devicesOf(data['devices']),
      location: _locationOf(data['location']),
      lastSeen: asDate(data['lastSeen']),
    );
  }

  static ({double lat, double lng})? _locationOf(Object? value) {
    final map = asMap(value);
    final lat = map['lat'];
    final lng = map['lng'];
    return lat is num && lng is num
        ? (lat: lat.toDouble(), lng: lng.toDouble())
        : null;
  }

  /// Newest first. Entries of the wrong shape are skipped.
  static List<DeviceDetails> _devicesOf(Object? value) {
    final all = [
      for (final entry in asMap(value).entries)
        if (entry.value is Map)
          DeviceDetails.fromMap({'id': entry.key, ...asMap(entry.value)}),
    ];
    all.sort(
      (a, b) => (b.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return all;
  }

  final String id;
  final String? accountId;
  final String? identity;
  final Map<String, dynamic> properties;
  final List<String> anonIds;
  final List<DeviceDetails> devices;

  /// Where the app said the user is.
  final ({double lat, double lng})? location;
  final DateTime? lastSeen;

  /// What a segment rule can ask about this user. Counters kept only on the
  /// phone (visits, event counts) are unknown here.
  Object? lookup(String field) =>
      lookupFor(field, devices.isEmpty ? null : devices.first);

  /// Like [lookup], about one of the user's phones.
  Object? lookupFor(String field, DeviceDetails? device) {
    return switch (field) {
      'loggedIn' => identity != null,
      'device.os' => device?.os,
      'device.osVersion' => device?.osVersion,
      'device.model' => device?.model,
      'device.brand' => device?.brand,
      'device.language' => device?.language,
      'device.physical' => device?.isPhysical,
      'app.version' => device?.appVersion,
      'app.build' => device?.appBuild,
      _ when field.startsWith('profile.') =>
        properties[field.substring('profile.'.length)],
      _ => null,
    };
  }

  String get title => identity ?? id;
  String? get displayName => asText(properties['Name']);

  /// Events before login were saved under the anonymous IDs, so a user's
  /// history is spread over all of these.
  ///
  /// SDK 0.1.x left the account out of a user's ID (`u_42`, now
  /// `u_ACC:42`), so events from before an upgrade are under the old form.
  List<String> get eventProfileIds {
    final colon = id.startsWith('u_') ? id.indexOf(':') : -1;
    return {
      id,
      // Before the anonymous IDs' end: a long list is cut from the front.
      ...anonIds,
      if (colon > 0) 'u_${id.substring(colon + 1)}',
    }.toList();
  }
}

/// A message published from the dashboard. The SDK decides on the phone
/// whether to show it.
class CampaignItem {
  const CampaignItem({
    this.id,
    required this.accountId,
    this.name = '',
    this.type = 'inapp',
    this.status = 'draft',
    this.title = '',
    this.body = '',
    this.imageUrl = '',
    this.layout = 'modal',
    this.buttons = const [],
    this.triggerEvent = '',
    this.rules = const RuleSet(),
    this.startAt,
    this.endAt,
    this.maxViews = 1,
    this.priority = 0,
    this.data = const {},
    this.createdAt,
  });

  factory CampaignItem.fromMap(String id, Map<String, dynamic> data) {
    final content = asMap(data['content']);
    final buttons = content['buttons'];
    final extra = asMap(content['data']);
    final views = data['maxViews'];
    final priority = data['priority'];
    return CampaignItem(
      id: id,
      accountId: asText(data['accountId']) ?? '',
      name: asText(data['name']) ?? id,
      type: asText(data['type']) ?? 'inapp',
      status: asText(data['status']) ?? 'draft',
      title: asText(content['title']) ?? '',
      body: asText(content['body']) ?? '',
      imageUrl: asText(content['imageUrl']) ?? '',
      layout: asText(content['layout']) ?? 'modal',
      buttons: [
        if (buttons is List)
          for (final b in buttons)
            if (b is Map && b['label'] is String)
              (label: b['label'] as String, url: asText(b['url']) ?? ''),
      ],
      triggerEvent: asText(asMap(data['trigger'])['event']) ?? '',
      rules: RuleSet.fromMap(data['where']),
      startAt: asDate(data['startAt']),
      endAt: asDate(data['endAt']),
      maxViews: views is int ? views : 1,
      priority: priority is int ? priority : 0,
      data: {
        for (final MapEntry(:key, :value) in extra.entries)
          if (value is String) key: value,
      },
      createdAt: asDate(data['createdAt']),
    );
  }

  final String? id;
  final String accountId;
  final String name;
  final String type; // inapp, inbox or display
  final String status; // draft, live, paused or ended
  final String title;
  final String body;
  final String imageUrl;
  final String layout;
  final List<({String label, String url})> buttons;

  /// Empty: when the app opens.
  final String triggerEvent;
  final RuleSet rules;
  final DateTime? startAt;
  final DateTime? endAt;
  final int maxViews;
  final int priority;
  final Map<String, String> data;
  final DateTime? createdAt;

  /// What is written to Firestore, apart from the times, which the
  /// repository sets.
  Map<String, Object?> toMap() => {
    'accountId': accountId,
    'name': name,
    'type': type,
    'status': status,
    'content': {
      if (title.isNotEmpty) 'title': title,
      if (body.isNotEmpty) 'body': body,
      if (imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      'layout': layout,
      if (buttons.isNotEmpty)
        'buttons': [
          for (final b in buttons)
            {'label': b.label, if (b.url.isNotEmpty) 'url': b.url},
        ],
      if (data.isNotEmpty) 'data': data,
    },
    if (triggerEvent.isNotEmpty) 'trigger': {'event': triggerEvent},
    if (!rules.isEmpty) 'where': rules.toMap(),
    'maxViews': maxViews,
    'priority': priority,
  };

  CampaignItem copyWith({
    String? name,
    String? type,
    String? status,
    String? title,
    String? body,
    String? imageUrl,
    String? layout,
    List<({String label, String url})>? buttons,
    String? triggerEvent,
    RuleSet? rules,
    DateTime? Function()? startAt,
    DateTime? Function()? endAt,
    int? maxViews,
    int? priority,
    Map<String, String>? data,
  }) => CampaignItem(
    id: id,
    accountId: accountId,
    name: name ?? this.name,
    type: type ?? this.type,
    status: status ?? this.status,
    title: title ?? this.title,
    body: body ?? this.body,
    imageUrl: imageUrl ?? this.imageUrl,
    layout: layout ?? this.layout,
    buttons: buttons ?? this.buttons,
    triggerEvent: triggerEvent ?? this.triggerEvent,
    rules: rules ?? this.rules,
    startAt: startAt != null ? startAt() : this.startAt,
    endAt: endAt != null ? endAt() : this.endAt,
    maxViews: maxViews ?? this.maxViews,
    priority: priority ?? this.priority,
    data: data ?? this.data,
    createdAt: createdAt,
  );
}

/// How a campaign did, counted from the latest events.
class CampaignStats {
  const CampaignStats({this.viewed = 0, this.clicked = 0, this.dismissed = 0});

  final int viewed;
  final int clicked;
  final int dismissed;

  /// Share of views that ended in a tap.
  double get clickRate => viewed == 0 ? 0 : clicked / viewed;
}

/// Settings the SDK downloads: values, and experiments as JSON text.
class ConfigItem {
  const ConfigItem({this.values = const {}, this.experiments = const {}});

  factory ConfigItem.fromMap(Map<String, dynamic> data) => ConfigItem(
    values: asMap(data['values']),
    experiments: asMap(data['experiments']),
  );

  final Map<String, dynamic> values;
  final Map<String, dynamic> experiments;
}

/// Which Firebase project sends an app's push. Never includes the key.
class PushSettings {
  const PushSettings({required this.projectId, required this.clientEmail});

  final String projectId;
  final String clientEmail;
}

/// Reads a Firebase service account file. The error messages never quote it.
({String projectId, String clientEmail}) parseServiceAccount(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const FormatException('That is not valid JSON.');
  }
  if (decoded is! Map || decoded['type'] != 'service_account') {
    throw const FormatException(
      'This is not a service account file. In the Firebase console of the app: '
      'Project settings, Service accounts, Generate new private key.',
    );
  }
  final project = decoded['project_id'];
  final email = decoded['client_email'];
  final key = decoded['private_key'];
  if (project is! String ||
      project.isEmpty ||
      email is! String ||
      email.isEmpty ||
      key is! String ||
      !key.startsWith('-----BEGIN')) {
    throw const FormatException('The file is missing its project or key.');
  }
  return (projectId: project, clientEmail: email);
}

/// A push to send. Phones are chosen by [rules] when it goes out.
class PushDraft {
  const PushDraft({
    required this.accountId,
    required this.title,
    required this.body,
    this.imageUrl = '',
    this.data = const {},
    this.rules = const RuleSet(),
    this.sendAt,
    this.titleB = '',
    this.bodyB = '',
    this.holdout = 0,
    this.goal = '',
    this.goalHours = 24,
  });

  /// A second message to compare with. Empty: no comparison.
  final String titleB;
  final String bodyB;

  /// Percent of the audience that gets nothing, to compare with.
  final int holdout;

  /// The event that counts as success, within [goalHours] of the push.
  final String goal;
  final int goalHours;

  /// Null sends it now.
  final DateTime? sendAt;
  final String accountId;
  final String title;
  final String body;
  final String imageUrl;
  final Map<String, String> data;
  final RuleSet rules;
}

class PushJobItem {
  const PushJobItem({
    required this.id,
    required this.title,
    required this.body,
    required this.status,
    this.targeted = 0,
    this.sent = 0,
    this.failed = 0,
    this.removed = 0,
    this.error,
    this.createdAt,
    this.sendAt,
    this.startedAt,
    this.titleB,
    this.bodyB,
    this.holdout = 0,
    this.heldOut = 0,
    this.goal,
    this.goalHours = 24,
  });

  factory PushJobItem.fromMap(String id, Map<String, dynamic> data) {
    final result = asMap(data['result']);
    int count(String key) => result[key] is int ? result[key] as int : 0;
    return PushJobItem(
      id: id,
      title: asText(data['title']) ?? '',
      body: asText(data['body']) ?? '',
      status: asText(data['status']) ?? 'queued',
      targeted: count('targeted'),
      sent: count('sent'),
      failed: count('failed'),
      removed: count('removed'),
      error: asText(data['error']),
      createdAt: asDate(data['createdAt']),
      sendAt: asDate(data['sendAt']),
      startedAt: asDate(data['startedAt']),
      titleB: asText(data['titleB']),
      bodyB: asText(data['bodyB']),
      holdout: data['holdout'] is int ? data['holdout'] as int : 0,
      heldOut: count('heldOut'),
      goal: asText(data['goal']),
      goalHours: data['goalHours'] is int ? data['goalHours'] as int : 24,
    );
  }

  final String id;
  final String title;
  final String body;
  final String status; // scheduled, cancelled, queued, sending, done or failed
  final DateTime? sendAt;

  /// When the sender began. The goal is counted from here.
  final DateTime? startedAt;
  final String? titleB;
  final String? bodyB;
  final int holdout;
  final int heldOut;
  final String? goal;
  final int goalHours;

  /// Whether the sender recorded who got what.
  bool get isTest => titleB != null || holdout > 0 || goal != null;
  final int targeted;
  final int sent;
  final int failed;
  final int removed;
  final String? error;
  final DateTime? createdAt;
}

/// How many phones a rule would reach, counted from the profiles loaded. One
/// per push token, from the profile the phone was used with last, like the
/// server does it.
int estimatePushReach(List<ProfileItem> profiles, RuleSet rules) {
  final latest =
      <String, ({DateTime? seen, ProfileItem profile, DeviceDetails device})>{};
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  for (final profile in profiles) {
    for (final device in profile.devices) {
      final token = device.pushToken;
      if (token == null || token.isEmpty) continue;
      final known = latest[token];
      if (known == null ||
          (device.lastSeen ?? epoch).isAfter(known.seen ?? epoch)) {
        latest[token] = (
          seen: device.lastSeen,
          profile: profile,
          device: device,
        );
      }
    }
  }
  return latest.values
      .where(
        (t) => rules.matches((field) => t.profile.lookupFor(field, t.device)),
      )
      .length;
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
