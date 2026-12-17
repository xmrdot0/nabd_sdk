import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_dashboard/data/admin_repository.dart';
import 'package:nabd_dashboard/data/auth.dart';
import 'package:nabd_dashboard/data/experiment.dart';
import 'package:nabd_dashboard/data/models.dart';
import 'package:nabd_dashboard/data/rules.dart';
import 'package:nabd_dashboard/screens/auth_gate.dart';

class FakeRepository implements AdminRepository {
  FakeRepository({this.admin = true, this.accounts});

  final bool admin;

  /// Null makes this the owner.
  final List<String>? accounts;
  final askedUserAccounts = <String?>[];
  final askedFor = <List<String>>[];
  final askedProjects = <String?>[];

  static const profile = ProfileItem(
    id: 'u_user_1',
    accountId: 'ACC-SHOP',
    identity: 'user_1',
    properties: {'Name': 'Ahmed'},
    anonIds: ['a-1'],
    devices: [
      DeviceDetails(
        id: 'd-1',
        os: 'android',
        osVersion: '15',
        model: 'SM-S921B',
        brand: 'samsung',
        appVersion: '2.4.0',
        appBuild: '240',
      ),
    ],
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
    device: DeviceDetails(
      os: 'android',
      osVersion: '15',
      model: 'SM-S921B',
      brand: 'samsung',
      timezoneOffsetMinutes: 180,
    ),
  );

  @override
  Future<Access?> access(String uid) async {
    if (!admin) return null;
    final only = accounts;
    return only == null ? const Access.owner() : Access.company(only);
  }

  @override
  Future<List<Project>> projects(Access access) async => [
    for (final project in const [
      Project(id: 'ACC-SHOP', name: 'Shop app'),
      Project(id: 'ACC-FOOD', name: 'Food app'),
    ])
      if (access.accounts?.contains(project.id) ?? true) project,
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

  /// What analytics reads; each test can set its own.
  List<EventItem> history = [];
  int historyReads = 0;

  @override
  Future<List<EventItem>> eventsSince(
    DateTime since, {
    String? accountId,
    required int limit,
  }) async {
    historyReads++;
    return [
      for (final e in history)
        if (accountId == null || e.accountId == accountId) e,
    ];
  }

  @override
  Stream<List<EventItem>> watchUserEvents(
    List<String> profileIds, {
    String? accountId,
    int limit = 200,
  }) {
    askedFor.add(profileIds);
    askedUserAccounts.add(accountId);
    return Stream.value([event]);
  }

  @override
  Stream<List<ProfileItem>> watchProfiles({
    String? accountId,
    int limit = 200,
  }) => Stream.value([profile]);

  @override
  Stream<ProfileItem?> watchProfile(String id) => Stream.value(profile);

  final campaigns = <CampaignItem>[
    CampaignItem(
      id: 'c1',
      accountId: 'ACC-SHOP',
      name: 'Welcome offer',
      status: 'draft',
      title: '10% off',
      body: 'Your first order',
      triggerEvent: 'Checkout Started',
    ),
  ];
  final saved = <CampaignItem>[];
  final statuses = <String, String>{};
  ConfigItem? savedConfig;

  @override
  Stream<List<CampaignItem>> watchCampaigns(String accountId) =>
      Stream.value(campaigns);

  @override
  Future<void> saveCampaign(CampaignItem campaign) async => saved.add(campaign);

  @override
  Future<void> setCampaignStatus(String id, String status) async =>
      statuses[id] = status;

  @override
  Future<void> deleteCampaign(String id) async {}

  @override
  Future<CampaignStats> campaignStats(String accountId, String id) async =>
      const CampaignStats(viewed: 40, clicked: 10, dismissed: 5);

  @override
  Future<ConfigItem> loadConfig(String accountId) async =>
      const ConfigItem(values: {'Banner': 'on', 'Limit': 3});

  @override
  Future<void> saveConfig(String accountId, ConfigItem config) async =>
      savedConfig = config;

  PushSettings? settings;
  final queued = <PushDraft>[];

  @override
  Future<PushSettings?> pushSettings(String accountId) async => settings;

  @override
  Future<PushSettings> savePushCredentials(
    String accountId,
    String json,
  ) async {
    final parsed = parseServiceAccount(json);
    return settings = PushSettings(
      projectId: parsed.projectId,
      clientEmail: parsed.clientEmail,
    );
  }

  @override
  Future<void> queuePush(PushDraft draft) async => queued.add(draft);

  final cancelled = <String>[];

  @override
  Future<PushData> pushData(String accountId, PushJobItem job) async =>
      PushData(
        audience: {
          'a': {for (var i = 0; i < 100; i++) 'a$i'},
          'control': {for (var i = 0; i < 100; i++) 'c$i'},
        },
        goals: [
          for (final (prefix, count) in [('a', 30), ('c', 5)])
            for (var i = 0; i < count; i++)
              EventItem(
                id: 'g$prefix$i',
                type: 'event',
                name: 'Order Placed',
                profileId: '$prefix$i',
                anonId: '$prefix$i',
                ts: DateTime(2026, 1, 1, 13),
              ),
        ],
      );

  @override
  Future<void> cancelPush(String id) async => cancelled.add(id);

  @override
  Stream<List<PushJobItem>> watchPushJobs(String accountId) => Stream.value([
    PushJobItem(
      id: 'j3',
      title: 'Test offer',
      body: 'Body',
      status: 'done',
      targeted: 100,
      sent: 100,
      holdout: 50,
      heldOut: 100,
      goal: 'Order Placed',
      startedAt: DateTime(2026, 1, 1, 12),
    ),
    PushJobItem(
      id: 'j2',
      title: 'Weekend offer',
      body: 'Body',
      status: 'scheduled',
      sendAt: DateTime(2030, 1, 4, 9, 30),
    ),
    const PushJobItem(
      id: 'j1',
      title: 'Eid offer',
      body: 'Body',
      status: 'done',
      targeted: 10,
      sent: 9,
      failed: 1,
      removed: 1,
    ),
  ]);
}

class FakeAuth implements AdminAuth {
  final _changes = StreamController<String?>.broadcast();
  String? _current;

  @override
  Stream<String?> get userId async* {
    yield _current;
    yield* _changes.stream;
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (password != 'right') throw const AuthFailure('Wrong password.');
    _changes.add(_current = 'uid-123');
  }

  @override
  Future<void> createAccount(String email, String password) =>
      signIn(email, password);

  @override
  Future<void> signOut() async => _changes.add(_current = null);
}

void main() {
  testWidgets('sign in, see the dashboard, sign out', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(auth: FakeAuth(), repository: FakeRepository()),
      ),
    );
    await tester.pumpAndSettle();

    final password = find.widgetWithText(TextField, 'Password');
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.enterText(password, 'wrong');
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Wrong password.'), findsOneWidget);

    await tester.enterText(password, 'right');
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(signIn, findsOneWidget);
    expect(find.text('12'), findsNothing);
  });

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
    expect(find.text('samsung SM-S921B'), findsOneWidget);
    expect(find.text('android 15'), findsWidgets);
    expect(find.text('UTC+03:00'), findsOneWidget);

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
    expect(find.text('Devices'), findsOneWidget);
    expect(find.text('2.4.0 (240)'), findsOneWidget);
    expect(repository.askedFor.single, ['u_user_1', 'a-1']);
    expect(repository.askedUserAccounts.single, 'ACC-SHOP');
  });

  testWidgets('a company admin only ever asks for their own app', (
    tester,
  ) async {
    final repository = FakeRepository(accounts: ['ACC-SHOP']);
    await open(tester, repository);

    expect(find.widgetWithText(TextField, 'Shop app'), findsOneWidget);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    expect(find.text('All projects'), findsNothing);
    expect(find.text('Food app'), findsNothing);
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();

    for (final page in ['Events', 'Users', 'Campaigns', 'Overview']) {
      await tester.tap(find.text(page));
      await tester.pumpAndSettle();
    }
    expect(repository.askedProjects, isNotEmpty);
    expect(repository.askedProjects.toSet(), {'ACC-SHOP'});
  });

  testWidgets('an admin with no apps sees no data', (tester) async {
    await open(tester, FakeRepository(accounts: []));

    expect(find.text('This account has no apps yet.'), findsOneWidget);
    expect(find.text('uid-123'), findsOneWidget);
    expect(find.text('All events'), findsNothing);
  });

  test('a user\'s events from before the SDK upgrade are asked for too', () {
    const upgraded = ProfileItem(id: 'u_ACC:user_1', anonIds: ['a-1']);
    const old = ProfileItem(id: 'u_user_1', anonIds: ['a-1']);
    const anonymous = ProfileItem(id: 'a-1');

    expect(upgraded.eventProfileIds, ['u_ACC:user_1', 'a-1', 'u_user_1']);
    expect(old.eventProfileIds, ['u_user_1', 'a-1']);
    expect(anonymous.eventProfileIds, ['a-1']);
  });

  test('an admin record with neither field gives no app', () {
    expect(accessFrom(null), isNull);
    expect(accessFrom({'owner': true})!.isOwner, isTrue);
    expect(accessFrom({'email': 'x'})!.accounts, isEmpty);
    expect(accessFrom({'owner': 'true'})!.accounts, isEmpty);
    expect(accessFrom({'accounts': 'ACC'})!.accounts, isEmpty);
    expect(
      accessFrom({
        'accounts': ['ACC', '', 3],
      })!.accounts,
      ['ACC'],
    );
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

  testWidgets('campaigns list with stats, and go live', (tester) async {
    final repository = FakeRepository();
    await open(tester, repository);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Campaigns'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome offer'), findsOneWidget);
    expect(find.textContaining('on "Checkout Started"'), findsOneWidget);

    await tester.tap(find.text('Welcome offer'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Viewed 40 · clicked 10 (25.0%)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Go live'));
    expect(repository.statuses, {'c1': 'live'});
  });

  testWidgets('campaigns ask for a project first', (tester) async {
    await open(tester, FakeRepository());
    await tester.tap(find.text('Campaigns'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pick a project'), findsOneWidget);
  });

  testWidgets('a new campaign is validated and saved as a draft', (
    tester,
  ) async {
    final repository = FakeRepository();
    await open(tester, repository);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Campaigns'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New campaign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Give the campaign a name.'), findsOneWidget);
    expect(repository.saved, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, 'Name (only you see it)'),
      'Promo',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Hello');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final campaign = repository.saved.single;
    expect(campaign.name, 'Promo');
    expect(campaign.status, 'draft');
    expect(campaign.accountId, 'ACC-SHOP');
    expect(campaign.maxViews, 1);
  });

  testWidgets('settings are saved with typed values', (tester) async {
    final repository = FakeRepository();
    await open(tester, repository);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Banner'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Save and publish'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Save and publish'));
    await tester.pumpAndSettle();
    expect(repository.savedConfig!.values, {'Banner': 'on', 'Limit': 3});
  });

  testWidgets('a segment counts the users who match', (tester) async {
    await open(tester, FakeRepository());
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Segments'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 1 users match'), findsOneWidget);

    await tester.tap(find.text('Add condition'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Field'),
      'profile.Name',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Value'), 'Sara');
    await tester.pumpAndSettle();
    expect(find.text('0 of 1 users match'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Value'), 'Ahmed');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1 users match'), findsOneWidget);
  });

  testWidgets('push: not connected, then send with a confirmation', (
    tester,
  ) async {
    final repository = FakeRepository();
    await open(tester, repository);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Push'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Not connected'), findsOneWidget);

    Future<void> reach(Finder finder) async {
      // A focused field scrolls itself back into view.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }

    await reach(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Write a title.'), findsOneWidget);
    expect(repository.queued, isEmpty);
    // The message covers the button until it goes away.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await reach(find.widgetWithText(TextField, 'Title'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Hello');
    await tester.enterText(find.widgetWithText(TextField, 'Message'), 'World');
    await tester.enterText(
      find.widgetWithText(TextField, 'Where it opens (your app decides)'),
      '/offers',
    );
    await reach(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A push cannot be taken back'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Send').last);
    await tester.pumpAndSettle();

    final push = repository.queued.single;
    expect(push.accountId, 'ACC-SHOP');
    expect(push.title, 'Hello');
    expect(push.data, {'url': '/offers'});
  });

  testWidgets('push: schedule one, and cancel a scheduled one', (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = FakeRepository();
    await open(tester, repository);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Push'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Hello');
    await tester.enterText(find.widgetWithText(TextField, 'Message'), 'World');
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schedule'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Who gets it is decided'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Schedule').last);
    await tester.pumpAndSettle();

    // The default is tomorrow at ten.
    final at = repository.queued.single.sendAt!;
    expect((at.hour, at.minute), (10, 0));
    expect(at.isAfter(DateTime.now()), isTrue);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('scheduled for 2030-01-04 09:30'),
      findsOneWidget,
    );
    await tester.tap(find.text('Weekend offer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel this push'));
    expect(repository.cancelled, ['j2']);
  });

  testWidgets('push: an A/B test with a control group, and its results', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = FakeRepository();
    await open(tester, repository);
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop app').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Push'));
    await tester.pumpAndSettle();

    Future<void> write(String label, String text) =>
        tester.enterText(find.widgetWithText(TextField, label), text);
    Future<void> send() async {
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
    }

    await write('Title', 'Hello');
    await write('Message', 'World');
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20%').last);
    await tester.pumpAndSettle();
    await send();
    expect(find.textContaining('Name a goal event'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await write('Goal event (optional)', 'Order Placed');
    await tester.tap(find.text('Test a second message (A/B)'));
    await tester.pumpAndSettle();
    await write('Title B', 'Hi');
    await write('Message B', 'There');
    await send();
    expect(
      find.textContaining('About 20% of them get nothing'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Send').last);
    await tester.pumpAndSettle();

    final push = repository.queued.single;
    expect((push.titleB, push.bodyB), ('Hi', 'There'));
    expect((push.holdout, push.goal, push.goalHours), (20, 'Order Placed', 24));

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test offer'));
    await tester.pumpAndSettle();
    expect(find.text('No push (control)'), findsOneWidget);
    expect(find.text('30.0%'), findsOneWidget);
    expect(find.text('5.0%'), findsOneWidget);
    expect(find.textContaining('A did better'), findsOneWidget);
  });

  test('a service account file is checked, and never quoted back', () {
    const good =
        r'{"type":"service_account","project_id":"my-app",'
        r'"client_email":"a@b.iam.gserviceaccount.com",'
        r'"private_key":"-----BEGIN PRIVATE KEY-----\nSECRET\n-----END PRIVATE KEY-----\n"}';
    expect(parseServiceAccount(good), (
      projectId: 'my-app',
      clientEmail: 'a@b.iam.gserviceaccount.com',
    ));

    for (final bad in [
      'nope SECRET',
      '[]',
      '{"type":"authorized_user","private_key":"SECRET"}',
      '{"type":"service_account","project_id":"p","client_email":"e","private_key":"SECRET"}',
    ]) {
      expect(
        () => parseServiceAccount(bad),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            isNot(contains('SECRET')),
          ),
        ),
      );
    }
  });

  test('push reach counts each phone once, from its latest profile', () {
    DeviceDetails phone(String token, int day) => DeviceDetails(
      os: 'android',
      pushToken: token,
      lastSeen: DateTime(2026, 1, day),
    );
    final profiles = [
      ProfileItem(id: 'a-1', devices: [phone('T', 1)]),
      ProfileItem(
        id: 'u_ann',
        identity: 'ann',
        properties: const {'Plan': 'pro'},
        devices: [phone('T', 2)],
      ),
      // Ann signed out: the phone was last used anonymously.
      ProfileItem(id: 'a-2', devices: [phone('T', 3)]),
      ProfileItem(id: 'u_bo', identity: 'bo', devices: [phone('U', 1)]),
      ProfileItem(
        id: 'a-3',
        devices: [const DeviceDetails(os: 'iOS')],
      ),
    ];

    expect(estimatePushReach(profiles, const RuleSet()), 2);
    expect(
      estimatePushReach(
        profiles,
        RuleSet(
          conditions: [
            RuleCondition(field: 'profile.Plan', op: 'eq', value: 'pro'),
          ],
        ),
      ),
      0,
    );
    expect(
      estimatePushReach(
        profiles,
        RuleSet(
          conditions: [RuleCondition(field: 'loggedIn', op: 'eq', value: true)],
        ),
      ),
      1,
    );
  });

  test('rules behave like the SDK', () {
    Object? lookup(String f) => {'profile.Plan': 'free', 'profile.N': 12}[f];
    bool run(String field, String op, [Object? value]) => RuleSet(
      conditions: [RuleCondition(field: field, op: op, value: value)],
    ).matches(lookup);

    expect(const RuleSet().matches(lookup), isTrue);
    expect(run('profile.Plan', 'eq', 'free'), isTrue);
    expect(run('profile.N', 'gt', 10), isTrue);
    expect(run('profile.N', 'eq', '12'), isTrue);
    expect(run('profile.Plan', 'in', ['pro', 'free']), isTrue);
    expect(run('profile.X', 'notExists'), isTrue);
    expect(run('profile.Plan', 'bogus', 1), isFalse);
    expect(run('', 'eq', 1), isFalse);
    expect(parseRuleValue('a, 2, true', 'in'), ['a', 2, true]);
  });

  test('a campaign survives being saved and loaded', () {
    final original = CampaignItem(
      accountId: 'A',
      name: 'N',
      type: 'inapp',
      status: 'live',
      title: 'T',
      body: 'B',
      imageUrl: 'https://x.com/a.png',
      layout: 'banner',
      buttons: [(label: 'Go', url: 'https://x.com')],
      triggerEvent: 'Buy',
      rules: RuleSet(
        matchAny: true,
        conditions: [RuleCondition(field: 'visits', op: 'gt', value: 2)],
      ),
      maxViews: 0,
      priority: 3,
      data: {'k': 'v'},
    );
    final loaded = CampaignItem.fromMap('id1', original.toMap());

    expect(loaded.toMap(), original.toMap());
    expect(loaded.rules.matchAny, isTrue);
    expect(loaded.buttons.single.label, 'Go');
  });

  test('a broken campaign document does not crash the dashboard', () {
    final c = CampaignItem.fromMap('x', {
      'name': 5,
      'content': 'x',
      'where': 'x',
      'maxViews': 'many',
      'trigger': 3,
    });
    expect(c.name, 'x');
    expect(c.rules.isEmpty, isTrue);
    expect(c.maxViews, 1);
  });

  test('unnamed account IDs from the data are still listed', () {
    final projects = mergeProjects(
      {'ACC-A': 'Zeta', 'ACC-B': null},
      ['ACC-A', 'ACC-C', 'ACC-C', null, ''],
    );

    expect(projects.map((p) => p.name), ['ACC-B', 'ACC-C', 'Zeta']);
  });

  test('device details are read from the event and its app map', () {
    final event = EventItem.fromMap('x', {
      'device': {
        'id': 'd-1',
        'os': 'iOS',
        'osv': '18.2',
        'model': 'iPhone17,1',
        'brand': 'Apple',
        'physical': false,
        'lang': 'ar-EG',
        'tz': 'EET',
        'tzOffset': -90,
      },
      'app': {'v': '1.0.0', 'build': '7', 'id': 'com.example'},
    });

    expect(event.device.osLabel, 'iOS 18.2');
    expect(event.device.modelLabel, 'Apple iPhone17,1');
    expect(event.device.appLabel, '1.0.0 (7)');
    expect(event.device.utcOffsetLabel, 'UTC-01:30');
    expect(event.device.rows['physical'], 'emulator');
  });

  test('charged events show their items, profiles their push state', () {
    final event = EventItem.fromMap('x', {
      'items': [
        {'name': 'Shirt', 'qty': 2},
        'junk',
      ],
      'session': 's-1',
    });
    final profile = ProfileItem.fromMap('p', {
      'location': {'lat': 24.7, 'lng': 46.7},
      'devices': {
        'd-1': {'os': 'iOS', 'pushToken': 'tok'},
        'd-2': {'os': 'android'},
      },
    });

    expect(event.items, [
      {'name': 'Shirt', 'qty': 2},
    ]);
    expect(event.session, 's-1');
    expect(profile.location, (lat: 24.7, lng: 46.7));
    final rows = {for (final d in profile.devices) d.id: d.profileRows['push']};
    expect(rows, {'d-1': 'registered', 'd-2': 'no token'});
    expect(event.device.rows, isNot(contains('push')));
  });

  test('events from SDK 0.1.0 only know the OS', () {
    final event = EventItem.fromMap('x', {
      'device': {'os': 'iOS'},
    });

    expect(event.device.summary, 'iOS');
    expect(event.device.rows, {'os': 'iOS'});
  });

  test('a profile lists its devices, newest first, skipping bad entries', () {
    final profile = ProfileItem.fromMap('p', {
      'devices': {
        'old': {'os': 'android', 'lastSeen': DateTime(2026, 1, 1)},
        'new': {'os': 'iOS', 'lastSeen': DateTime(2026, 6, 1)},
        'bad': 'x',
      },
    });

    expect(profile.devices.map((d) => d.id), ['new', 'old']);
  });

  test('badly typed data does not crash the models', () {
    final event = EventItem.fromMap('x', {
      'name': 5,
      'props': 'no',
      'ts': 'no',
    });
    final profile = ProfileItem.fromMap('p', {
      'anonIds': 'no',
      'identity': 1,
      'devices': [1],
      'location': 'x',
    });
    final odd = EventItem.fromMap('y', {
      'device': {'os': 5, 'model': [], 'physical': 'yes', 'tzOffset': '3'},
      'app': 'x',
    });

    expect(event.name, isNull);
    expect(event.props, isEmpty);
    expect(profile.anonIds, isEmpty);
    expect(profile.title, 'p');
    expect(profile.devices, isEmpty);
    expect(profile.location, isNull);
    expect(odd.device.rows, isEmpty);
    expect(odd.device.summary, '?');
  });

  testWidgets('analytics: trends, funnel, retention, breakdown, export', (
    tester,
  ) async {
    final today = DateTime.now();
    EventItem at(String name, int daysAgo, String user) => EventItem(
      id: '$name$daysAgo$user',
      accountId: 'ACC-SHOP',
      type: 'event',
      name: name,
      profileId: user,
      anonId: user,
      ts: DateTime(today.year, today.month, today.day - daysAgo, 0, daysAgo),
      device: const DeviceDetails(os: 'android'),
    );
    final repository = FakeRepository()
      ..history = [
        at('App Launched', 3, 'a'),
        at('App Launched', 2, 'a'),
        at('App Launched', 3, 'b'),
        at('Purchased', 2, 'a'),
      ];
    // A desktop window: the lists only build what fits.
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, repository);

    await tester.tap(find.text('Analytics'));
    await tester.pumpAndSettle();
    expect(find.textContaining('4 events from'), findsOneWidget);
    expect(find.text('Daily users'), findsOneWidget);

    await tester.tap(find.text('Funnels'));
    await tester.pumpAndSettle();
    expect(find.textContaining('50.0% went from the first'), findsOneWidget);

    await tester.tap(find.text('Retention'));
    await tester.pumpAndSettle();
    expect(find.text('Day 1'), findsOneWidget);
    expect(find.text('50%'), findsWidgets);

    await tester.tap(find.text('Breakdown'));
    await tester.pumpAndSettle();
    expect(find.text('android'), findsOneWidget);
    expect(find.text('2 users'), findsOneWidget);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.tap(find.text('Export CSV'));
    await tester.pumpAndSettle();
    expect(find.text('CSV copied.'), findsOneWidget);
    expect(copied!.split('\r\n'), hasLength(5));

    // Coming back to the page doesn't read the events again.
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analytics'));
    await tester.pumpAndSettle();
    expect(repository.historyReads, 1);
  });
}
