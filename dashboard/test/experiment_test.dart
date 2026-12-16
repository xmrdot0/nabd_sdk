import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_dashboard/data/experiment.dart';
import 'package:nabd_dashboard/data/models.dart';

final sent = DateTime(2026, 3, 1, 12);

EventItem event(
  String user, {
  Duration after = const Duration(hours: 1),
  String? anon,
  Map<String, dynamic> props = const {},
}) => EventItem(
  id: '$user$after',
  type: 'event',
  name: 'Buy',
  profileId: user,
  anonId: anon ?? user,
  ts: sent.add(after),
  props: props,
);

GroupResult group(String name, int converted, int users) =>
    GroupResult(name, users: users, opened: 0, converted: converted);

void main() {
  test('chunks of one group are joined, and bad ones skipped', () {
    final groups = audienceFrom([
      {
        'group': 'a',
        'ids': ['1', '2'],
      },
      {
        'group': 'a',
        'ids': ['3', 4],
      },
      {'group': 'b'},
      {
        'ids': ['5'],
      },
    ]);
    expect(groups, {
      'a': {'1', '2', '3'},
    });
  });

  test('each user counts once, in their group, within the window', () {
    final job = PushJobItem(
      id: 'j',
      title: 't',
      body: 'b',
      status: 'done',
      startedAt: sent,
      goal: 'Buy',
    );
    final results = compareGroups(
      PushData(
        audience: {
          'a': {'u1', 'u2', 'u3', 'a-4'},
          'control': {'c1', 'c2'},
        },
        goals: [
          // Twice is once.
          event('u1'),
          event('u1', after: const Duration(hours: 2)),
          // Too late, and before the push.
          event('u2', after: const Duration(hours: 25)),
          event('u3', after: const Duration(hours: -1)),
          // Chosen while anonymous, bought after logging in.
          event('u_sam', anon: 'a-4'),
          event('c1'),
          // Not in the audience at all.
          event('other'),
        ],
        opens: [
          event('u1', props: {'campaignId': 'j'}),
          // Another push's open.
          event('u2', props: {'campaignId': 'x'}),
        ],
      ),
      job,
    );

    expect(
      [for (final r in results) (r.group, r.users, r.opened, r.converted)],
      [('a', 4, 1, 2), ('control', 2, 0, 1)],
    );
  });

  test('a winner is named only when luck is unlikely to explain it', () {
    expect(judge(group('a', 9, 20), group('b', 1, 20)), Verdict.tooFew);
    expect(judge(group('a', 2, 100), group('b', 0, 100)), Verdict.tooFew);
    expect(judge(group('a', 14, 100), group('b', 10, 100)), Verdict.unclear);
    expect(judge(group('a', 30, 100), group('b', 5, 100)), Verdict.real);
    expect(
      conclusions([group('a', 5, 100), group('b', 30, 100)]).single,
      startsWith('B did better'),
    );
  });
}
