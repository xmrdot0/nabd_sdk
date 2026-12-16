/// Numbers worked out in the browser from the loaded events. Days are the days
/// of whoever is looking at the dashboard.
library;

import 'dart:convert';

import 'models.dart';

DateTime dayOf(DateTime time) {
  final local = time.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// Calendar arithmetic, so that a clock change doesn't shift a day.
DateTime addDays(DateTime day, int count) =>
    DateTime(day.year, day.month, day.day + count);

int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

class UserEvent {
  const UserEvent(this.user, this.time, this.event);

  /// Who did it, the same before and after they logged in.
  final Object user;
  final DateTime time;
  final EventItem event;

  String get name => event.title;
}

class AnalyticsData {
  const AnalyticsData._({
    required this.events,
    required this.start,
    required this.now,
    required this.truncated,
  });

  /// [loaded] are the newest events since [since]. When there were [limit] or
  /// more, the oldest day is only partly there, so it is left out.
  factory AnalyticsData.from(
    List<EventItem> loaded, {
    required DateTime since,
    required DateTime now,
    required int limit,
  }) {
    final truncated = loaded.length >= limit;
    var start = dayOf(since);
    // A phone with a wrong clock can report a time in the future.
    final latest = now.add(const Duration(days: 1));
    final timed = [
      for (final event in loaded)
        if (event.ts != null && !event.ts!.isAfter(latest)) event,
    ]..sort((a, b) => a.ts!.compareTo(b.ts!));

    if (truncated && timed.isNotEmpty) {
      final next = addDays(dayOf(timed.first.ts!), 1);
      final today = dayOf(now);
      start = next.isAfter(today) ? today : next;
    }

    // An anonymous ID belongs to at most one user: the SDK makes a new one on
    // logout and when the account changes.
    final known = <(String?, String), String>{
      for (final event in timed)
        if (event.identity != null && event.anonId.isNotEmpty)
          (event.accountId, event.anonId): event.identity!,
    };

    return AnalyticsData._(
      events: [
        for (final event in timed)
          if (!dayOf(event.ts!).isBefore(start))
            UserEvent(_userOf(event, known), event.ts!.toLocal(), event),
      ],
      start: start,
      now: now,
      truncated: truncated,
    );
  }

  static Object _userOf(EventItem event, Map<(String?, String), String> known) {
    final identity = event.identity ?? known[(event.accountId, event.anonId)];
    return identity != null
        ? (event.accountId, true, identity)
        : (event.accountId, false, event.anonId);
  }

  /// Oldest first.
  final List<UserEvent> events;

  /// First day covered.
  final DateTime start;
  final DateTime now;

  /// There were more events than were loaded.
  final bool truncated;

  DateTime get today => dayOf(now);

  /// Most frequent first.
  List<String> get eventNames {
    final counts = <String, int>{};
    for (final e in events) {
      counts[e.name] = (counts[e.name] ?? 0) + 1;
    }
    return counts.keys.toList()..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  }

  /// All of them when [name] is null.
  Iterable<UserEvent> named(String? name) =>
      name == null ? events : events.where((e) => e.name == name);

  int users(String? name) => {for (final e in named(name)) e.user}.length;
}

enum Measure { users, events }

class DayValue {
  const DayValue(this.day, this.value);

  final DateTime day;
  final int value;
}

/// One value per day from the start to today, zeros included.
List<DayValue> dailySeries(
  AnalyticsData data, {
  String? event,
  Measure measure = Measure.users,
}) {
  final counts = <DateTime, int>{};
  final users = <DateTime, Set<Object>>{};
  for (final e in data.named(event)) {
    final day = dayOf(e.time);
    counts[day] = (counts[day] ?? 0) + 1;
    (users[day] ??= {}).add(e.user);
  }
  return [
    for (var day = data.start; !day.isAfter(data.today); day = addDays(day, 1))
      DayValue(
        day,
        measure == Measure.events ? counts[day] ?? 0 : users[day]?.length ?? 0,
      ),
  ];
}

/// How many users reached each step, in order. [within] is counted from the
/// first step; null allows any time in the loaded period.
List<int> funnel(AnalyticsData data, List<String> steps, {Duration? within}) {
  final reached = List<int>.filled(steps.length, 0);
  if (steps.isEmpty) return reached;

  final byUser = <Object, List<UserEvent>>{};
  for (final e in data.events) {
    (byUser[e.user] ??= []).add(e);
  }

  for (final events in byUser.values) {
    // startOf[i]: the latest start of a chain that has done steps 0..i.
    final startOf = List<DateTime?>.filled(steps.length, null);
    var deepest = -1;
    for (final e in events) {
      // Backwards, so that one event can't count for two steps.
      for (var i = steps.length - 1; i > 0; i--) {
        final start = startOf[i - 1];
        if (e.name != steps[i] || start == null) continue;
        if (within != null && e.time.difference(start) > within) continue;
        final best = startOf[i];
        if (best == null || start.isAfter(best)) startOf[i] = start;
        if (i > deepest) deepest = i;
      }
      if (e.name == steps.first) {
        startOf[0] = e.time;
        if (deepest < 0) deepest = 0;
      }
    }
    for (var i = 0; i <= deepest; i++) {
      reached[i]++;
    }
  }
  return reached;
}

class Cohort {
  const Cohort(this.start, this.size, this.returned);

  /// The day, or the Monday of the week, they were first active.
  final DateTime start;
  final int size;

  /// For each offset, how many came back. Null: that period isn't over.
  final List<int?> returned;
}

/// Groups users by when they were first active in the loaded period, and counts
/// who was active again that many days (or weeks) later.
List<Cohort> retention(
  AnalyticsData data, {
  required List<int> offsets,
  bool weekly = false,
}) {
  DateTime periodOf(DateTime time) {
    final day = dayOf(time);
    return weekly ? addDays(day, 1 - day.weekday) : day;
  }

  final length = weekly ? 7 : 1;
  final origin = periodOf(data.start);
  final active = <Object, Set<int>>{};
  for (final e in data.events) {
    (active[e.user] ??= {}).add(
      daysBetween(origin, periodOf(e.time)) ~/ length,
    );
  }

  final cohorts = <int, List<Set<int>>>{};
  for (final periods in active.values) {
    final first = periods.reduce((a, b) => a < b ? a : b);
    (cohorts[first] ??= []).add(periods);
  }

  return [
    for (final first in cohorts.keys.toList()..sort())
      Cohort(addDays(origin, first * length), cohorts[first]!.length, [
        for (final offset in offsets)
          addDays(origin, (first + offset + 1) * length).isAfter(data.today)
              ? null
              : cohorts[first]!
                    .where((periods) => periods.contains(first + offset))
                    .length,
      ]),
  ];
}

/// What [breakdown] can split by, besides event properties.
const deviceDimensions = <String, String? Function(DeviceDetails)>{
  'OS': _os,
  'OS version': _osVersion,
  'Device model': _model,
  'App version': _appVersion,
  'Language': _language,
};

String? _os(DeviceDetails d) => d.os;
String? _osVersion(DeviceDetails d) => d.osLabel;
String? _model(DeviceDetails d) => d.modelLabel;
String? _appVersion(DeviceDetails d) => d.appVersion;
String? _language(DeviceDetails d) => d.language;

const notSet = '(not set)';
const otherValues = 'Other';

List<String> propertyKeys(AnalyticsData data, String? event) =>
    {for (final e in data.named(event)) ...e.event.props.keys}.toList()..sort();

/// The biggest [top] values, then everything else together. A user who had
/// several values is counted under each.
List<({String label, int value})> breakdown(
  AnalyticsData data, {
  String? dimension,
  String? property,
  String? event,
  Measure measure = Measure.users,
  int top = 10,
}) {
  assert((dimension == null) != (property == null));
  final read = deviceDimensions[dimension];
  final groups = <String, List<Object>>{};
  for (final e in data.named(event)) {
    final raw = property != null
        ? e.event.props[property]
        : read?.call(e.event.device);
    final label = raw == null || '$raw'.isEmpty ? notSet : '$raw';
    (groups[label] ??= []).add(e.user);
  }

  int size(List<Object> users) =>
      measure == Measure.events ? users.length : users.toSet().length;

  final sorted =
      [
        for (final MapEntry(:key, :value) in groups.entries)
          (label: key, value: size(value), users: value),
      ]..sort((a, b) {
        final byValue = b.value.compareTo(a.value);
        return byValue != 0 ? byValue : a.label.compareTo(b.label);
      });

  final rest = sorted.skip(top).toList();
  return [
    for (final g in sorted.take(top)) (label: g.label, value: g.value),
    if (rest.isNotEmpty)
      (label: otherValues, value: size([for (final g in rest) ...g.users])),
  ];
}

/// One row per event, for a spreadsheet.
String eventsCsv(AnalyticsData data) {
  const header = [
    'time (UTC)',
    'event',
    'identity',
    'anonymous id',
    'account',
    'os',
    'os version',
    'device',
    'app version',
    'language',
    'properties',
    'items',
  ];
  String json(Object? value) => jsonEncode(
    value,
    toEncodable: (o) => o is DateTime ? o.toUtc().toIso8601String() : '$o',
  );

  final rows = [
    header,
    for (final UserEvent(:event, :time) in data.events)
      [
        time.toUtc().toIso8601String(),
        event.title,
        event.identity ?? '',
        event.anonId,
        event.accountId ?? '',
        event.device.os ?? '',
        event.device.osVersion ?? '',
        event.device.modelLabel ?? '',
        event.device.appVersion ?? '',
        event.device.language ?? '',
        event.props.isEmpty ? '' : json(event.props),
        event.items.isEmpty ? '' : json(event.items),
      ],
  ];
  return rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
}

/// Anyone with the SDK's key can send text, and a spreadsheet runs a cell that
/// starts like a formula. The quote mark makes it plain text.
String _csvCell(String value) {
  final safe = value.startsWith(RegExp('[=+\\-@\t\r]')) ? "'$value" : value;
  return '"${safe.replaceAll('"', '""')}"';
}
