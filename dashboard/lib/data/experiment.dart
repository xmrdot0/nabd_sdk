/// Comparing the groups of a test push.
library;

import 'dart:math';

import 'models.dart';

/// A phone's clock can be a little behind the sender's.
const clockSlack = Duration(minutes: 2);

/// The most events of one name read to judge a push.
const pushEventLimit = 5000;

/// Group names, as the sender writes them.
const controlGroup = 'control';
const groupLabels = {'a': 'A', 'b': 'B', controlGroup: 'No push (control)'};

/// Everything read about one push.
class PushData {
  const PushData({
    required this.audience,
    this.opens = const [],
    this.goals = const [],
  });

  /// Profile IDs in each group.
  final Map<String, Set<String>> audience;
  final List<EventItem> opens;
  final List<EventItem> goals;

  bool get truncated =>
      opens.length >= pushEventLimit || goals.length >= pushEventLimit;
}

/// Puts the audience documents, which are chunks, back together.
Map<String, Set<String>> audienceFrom(List<Map<String, dynamic>> docs) {
  final groups = <String, Set<String>>{};
  for (final doc in docs) {
    final group = asText(doc['group']);
    final ids = doc['ids'];
    if (group == null || ids is! List) continue;
    (groups[group] ??= {}).addAll(ids.whereType<String>());
  }
  return groups;
}

class GroupResult {
  const GroupResult(
    this.group, {
    required this.users,
    required this.opened,
    required this.converted,
  });

  final String group;
  final int users;
  final int opened;

  /// Users who did the goal in time.
  final int converted;

  String get label => groupLabels[group] ?? group;
  double get rate => users == 0 ? 0 : converted / users;
}

/// Everyone chosen counts, whether or not the push reached them: the control
/// group can't be filtered that way, so the others aren't either.
List<GroupResult> compareGroups(PushData data, PushJobItem job) {
  final groupOf = <String, String>{
    for (final MapEntry(:key, :value) in data.audience.entries)
      for (final id in value) id: key,
  };
  final sent = job.startedAt ?? job.createdAt ?? DateTime(0);
  final from = sent.subtract(clockSlack);
  final until = sent.add(Duration(hours: job.goalHours));

  // Someone chosen before logging in is found by the anonymous ID.
  String? chosen(EventItem e) => groupOf.containsKey(e.profileId)
      ? e.profileId
      : groupOf.containsKey(e.anonId)
      ? e.anonId
      : null;

  Set<String> users(Iterable<EventItem> events) => {
    for (final e in events) ?chosen(e),
  };

  bool inTime(EventItem e) =>
      e.ts != null && !e.ts!.isBefore(from) && !e.ts!.isAfter(until);

  final opened = users(
    data.opens.where((e) => e.props['campaignId'] == job.id),
  );
  final converted = users(data.goals.where(inTime));

  return [
    for (final group in groupLabels.keys)
      if (data.audience[group] case final ids?)
        GroupResult(
          group,
          users: ids.length,
          opened: ids.where(opened.contains).length,
          converted: ids.where(converted.contains).length,
        ),
  ];
}

enum Verdict { tooFew, unclear, real }

/// A two-proportion z-test at 95%. With small groups or very few successes the
/// test means nothing, so it says so.
Verdict judge(GroupResult x, GroupResult y) {
  if (x.users < 30 || y.users < 30) return Verdict.tooFew;
  final pooled = (x.converted + y.converted) / (x.users + y.users);
  final smaller = min(x.users, y.users);
  if (pooled * smaller < 5 || (1 - pooled) * smaller < 5) {
    return Verdict.tooFew;
  }
  final error = sqrt(pooled * (1 - pooled) * (1 / x.users + 1 / y.users));
  return (x.rate - y.rate).abs() / error >= 1.96
      ? Verdict.real
      : Verdict.unclear;
}

/// One sentence for each pair worth comparing.
List<String> conclusions(List<GroupResult> groups) {
  String percent(GroupResult g) => '${(g.rate * 100).toStringAsFixed(1)}%';
  return [
    for (var i = 0; i < groups.length; i++)
      for (var j = i + 1; j < groups.length; j++)
        switch (judge(groups[i], groups[j])) {
          Verdict.tooFew =>
            '${groups[i].label} and ${groups[j].label}: too few users to '
                'judge yet.',
          Verdict.unclear =>
            '${groups[i].label} ${percent(groups[i])} and ${groups[j].label} '
                '${percent(groups[j])}: the difference could be chance.',
          Verdict.real =>
            '${groups[i].rate > groups[j].rate ? groups[i].label : groups[j].label} '
                'did better (${percent(groups[i])} and ${percent(groups[j])}): '
                'unlikely to be chance.',
        },
  ];
}
