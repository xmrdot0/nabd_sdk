import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_dashboard/data/admin_repository.dart';
import 'package:nabd_dashboard/data/models.dart';
import 'package:nabd_dashboard/screens/auth_gate.dart';

class FakeRepository implements AdminRepository {
  FakeRepository({this.admin = true});

  final bool admin;
  final askedFor = <List<String>>[];
  final askedProjects = <String?>[];

  static const profile = ProfileItem(
    id: 'u_user_1',
    identity: 'user_1',
    properties: {'Name': 'Ahmed'},
    anonIds: ['a-1'],
  );
  static const event = EventItem(
    id: 'e1',
    accountId: 'ACC-SHOP',
    type: 'event',
    name: 'Product Viewed',
    identity: 'user_1',
    profileId: 'u_user_1',
    anonId: 'a-1',
    props: {'id': 'SKU-88'},
  );

  @override
  Future<bool> isAdmin(String uid) async => admin;

  @override
  Future<List<Project>> projects() async => const [
    Project(id: 'ACC-SHOP', name: 'Shop app'),
    Project(id: 'ACC-FOOD', name: 'Food app'),
  ];

  @override
  Future<Stats> stats({String? accountId}) async => Stats(
    events: accountId == null ? 12 : 7,
    eventsLastDay: 5,
    profiles: 3,
    identifiedProfiles: 1,
  );

  @override
  Stream<List<EventItem>> watchEvents({
    String? accountId,
    String? name,
    int limit = 100,
  }) {
    askedProjects.add(accountId);
    return Stream.value([
      if ((name == null || name == event.name) &&
          (accountId == null || accountId == event.accountId))
        event,
    ]);
  }

  @override
  Stream<List<EventItem>> watchUserEvents(
    List<String> profileIds, {
    int limit = 200,
  }) {
    askedFor.add(profileIds);
    return Stream.value([event]);
  }

  @override
  Stream<List<ProfileItem>> watchProfiles({
    String? accountId,
    int limit = 200,
  }) => Stream.value([profile]);

  @override
  Stream<ProfileItem?> watchProfile(String id) => Stream.value(profile);
}

void main() {
  Future<void> open(WidgetTester tester, FakeRepository repository) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AdminGate(
          uid: 'uid-123',
          repository: repository,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a non-admin sees their ID and no data', (tester) async {
    await open(tester, FakeRepository(admin: false));

    expect(find.text('uid-123'), findsOneWidget);
    expect(find.text('All events'), findsNothing);
  });

  testWidgets('an admin sees totals, then events and their details', (
    tester,
  ) async {
    await open(tester, FakeRepository());
    expect(find.text('12'), findsOneWidget);

    await tester.tap(find.text('Events'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Product Viewed'));
    await tester.pumpAndSettle();
    expect(find.text('SKU-88'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Exact event name, then Enter'),
      'Nothing',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('No events found.'), findsOneWidget);
  });

  testWidgets('a user page includes activity from before login', (
    tester,
  ) async {
    final repository = FakeRepository();
    await open(tester, repository);

    await tester.tap(find.text('Users'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('user_1'));
    await tester.pumpAndSettle();

    expect(find.text('Ahmed'), findsOneWidget);
    expect(repository.askedFor.single, ['u_user_1', 'a-1']);
  });

  testWidgets('choosing a project filters totals and events', (tester) async {
    final repository = FakeRepository();
    await open(tester, repository);
    expect(find.textContaining('Shop app · user_1'), findsOneWidget);

    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food app').last);
    await tester.pumpAndSettle();

    expect(repository.askedProjects.last, 'ACC-FOOD');
    expect(find.text('7'), findsOneWidget);
    expect(find.text('No events yet.'), findsOneWidget);
  });

  test('unnamed account IDs from the data are still listed', () {
    final projects = mergeProjects(
      {'ACC-A': 'Zeta', 'ACC-B': null},
      ['ACC-A', 'ACC-C', 'ACC-C', null, ''],
    );

    expect(projects.map((p) => p.name), ['ACC-B', 'ACC-C', 'Zeta']);
  });

  test('badly typed data does not crash the models', () {
    final event = EventItem.fromMap('x', {
      'name': 5,
      'props': 'no',
      'ts': 'no',
    });
    final profile = ProfileItem.fromMap('p', {'anonIds': 'no', 'identity': 1});

    expect(event.name, isNull);
    expect(event.props, isEmpty);
    expect(profile.anonIds, isEmpty);
    expect(profile.title, 'p');
  });
}
