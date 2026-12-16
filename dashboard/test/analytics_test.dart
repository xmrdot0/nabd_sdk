import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_dashboard/data/analytics.dart';
import 'package:nabd_dashboard/data/models.dart';
import 'package:nabd_dashboard/widgets/charts.dart';

final now = DateTime(2026, 3, 20, 15);

/// [day] and [hour] are in March 2026.
EventItem event(
  String name,
  int day, {
  int hour = 10,
  String anon = 'a1',
  String? identity,
  String account = 'ACC',
  Map<String, dynamic> props = const {},
  DeviceDetails device = const DeviceDetails(os: 'ios'),
}) => EventItem(
  id: '$name-$day-$hour-$anon',
  type: 'event',
  name: name,
  profileId: identity == null ? anon : 'u_$identity',
  anonId: anon,
  identity: identity,
  accountId: account,
  ts: DateTime(2026, 3, day, hour),
  props: props,
  device: device,
);

AnalyticsData load(List<EventItem> events, {int limit = 1000}) =>
    AnalyticsData.from(
      events,
      since: DateTime(2026, 3, 14),
      now: now,
      limit: limit,
    );

void main() {
  test('events before and after login are one user', () {
    final data = load([
      event('Open', 15),
      event('Login', 16, identity: 'sam'),
      event('Open', 17, anon: 'other-phone', identity: 'sam'),
      // After logout the SDK uses a new anonymous ID.
      event('Open', 18, anon: 'a2'),
      // The same ID in another app is somebody else.
      event('Open', 18, account: 'OTHER'),
    ]);
    expect(data.users(null), 3);
  });

  test('every day has a value, zeros included', () {
    final data = load([
      event('Open', 15),
      event('Open', 15, hour: 11),
      event('Buy', 17),
    ]);

    final users = dailySeries(data);
    expect(users.map((d) => d.day.day), [14, 15, 16, 17, 18, 19, 20]);
    expect(users.map((d) => d.value), [0, 1, 0, 1, 0, 0, 0]);
    expect(dailySeries(data, measure: Measure.events).map((d) => d.value), [
      0,
      2,
      0,
      1,
      0,
      0,
      0,
    ]);
    expect(dailySeries(data, event: 'Buy').map((d) => d.value).reduce(_add), 1);
  });

  test('a day that was only partly read is left out', () {
    final events = [event('Open', 16), event('Open', 17), event('Open', 18)];
    final data = load(events, limit: 3);
    expect(data.truncated, isTrue);
    expect(data.start, DateTime(2026, 3, 17));
    expect(data.events, hasLength(2));
  });

  test('events without a time, or from the future, are skipped', () {
    final data = load([
      event('Open', 25),
      const EventItem(id: 'x', type: 'event', profileId: 'p', anonId: 'p'),
    ]);
    expect(data.events, isEmpty);
  });

  test('a funnel counts steps done in order, in time', () {
    final data = load([
      // Does all three.
      event('View', 15, anon: 'all'),
      event('Cart', 15, hour: 11, anon: 'all'),
      event('Buy', 15, hour: 12, anon: 'all'),
      // Buys before looking, so only the first two steps count.
      event('Buy', 15, hour: 8, anon: 'early'),
      event('View', 15, anon: 'early'),
      event('Cart', 15, hour: 11, anon: 'early'),
      // Too slow the first time, quick the second.
      event('View', 15, anon: 'retry'),
      event('View', 18, anon: 'retry'),
      event('Cart', 18, hour: 11, anon: 'retry'),
      // Never looks.
      event('Cart', 15, anon: 'none'),
    ]);
    const steps = ['View', 'Cart', 'Buy'];

    expect(funnel(data, steps, within: const Duration(days: 1)), [3, 3, 1]);
    expect(funnel(data, steps, within: const Duration(minutes: 30)), [3, 0, 0]);
    expect(funnel(data, steps), [3, 3, 1]);
  });

  test('one event is not two steps', () {
    final data = load([event('Open', 15)]);
    expect(funnel(data, ['Open', 'Open']), [1, 0]);

    final twice = load([event('Open', 15), event('Open', 16)]);
    expect(funnel(twice, ['Open', 'Open']), [1, 1]);
  });

  test('retention leaves unfinished days empty', () {
    final data = load([
      event('Open', 14, anon: 'a'),
      event('Open', 15, anon: 'a'),
      event('Open', 14, anon: 'b'),
      event('Open', 19, anon: 'c'),
      event('Open', 20, anon: 'c'),
    ]);
    final cohorts = retention(data, offsets: [1, 2]);

    expect(cohorts.map((c) => (c.start.day, c.size)), [(14, 2), (19, 1)]);
    expect(cohorts.first.returned, [1, 0]);
    // The 20th is today, so nothing about it is known yet.
    expect(cohorts.last.returned, [null, null]);
  });

  test('weekly retention groups by the Monday', () {
    // 2026-03-09 and 2026-03-16 are Mondays.
    final data = AnalyticsData.from(
      [event('Open', 4), event('Open', 11), event('Open', 12, anon: 'b')],
      since: DateTime(2026, 3, 2),
      now: now,
      limit: 100,
    );
    final cohorts = retention(data, offsets: [1, 2], weekly: true);

    expect(cohorts.map((c) => (c.start.day, c.size)), [(2, 1), (9, 1)]);
    expect(cohorts.first.returned, [1, null]);
    expect(cohorts.last.returned, [null, null]);
  });

  test('a breakdown keeps the biggest groups and adds up the rest', () {
    final data = load([
      event('Buy', 15, anon: 'a', props: {'city': 'Cairo'}),
      event('Buy', 15, anon: 'b', props: {'city': 'Cairo'}),
      event('Buy', 16, anon: 'b', props: {'city': 'Cairo'}),
      event('Buy', 15, anon: 'c', props: {'city': 'Giza'}),
      event('Buy', 15, anon: 'd', props: {'city': 'Luxor'}),
      event('Buy', 16, anon: 'c'),
    ]);

    expect(propertyKeys(data, 'Buy'), ['city']);
    expect(breakdown(data, property: 'city', top: 1), [
      (label: 'Cairo', value: 2),
      // c is in two of the small groups and counted once.
      (label: otherValues, value: 2),
    ]);
    expect(breakdown(data, property: 'city', measure: Measure.events).first, (
      label: 'Cairo',
      value: 3,
    ));
    expect(breakdown(data, dimension: 'OS'), [(label: 'ios', value: 4)]);
  });

  test('the CSV defuses formulas and escapes quotes', () {
    final csv = eventsCsv(
      load([
        event(
          '=HYPERLINK("http://bad")',
          15,
          identity: '@sam',
          props: {'note': 'a "b", c', 'when': DateTime.utc(2026)},
        ),
      ]),
    );
    final row = csv.split('\r\n')[1];

    expect(row, contains('"\'=HYPERLINK(""http://bad"")"'));
    expect(row, contains('"\'@sam"'));
    expect(row, contains(r'a \""b\"", c'));
    expect(row, contains('2026-01-01T00:00:00.000Z'));
  });

  test('chart axes end on round numbers', () {
    expect([0, 3, 7, 11, 40, 101].map(niceCeiling), [2, 4, 10, 20, 40, 200]);
  });
}

int _add(int a, int b) => a + b;
