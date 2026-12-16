# Task: upgrade `nabd_engage` in this Flutter app to 0.2.0 and use what is new

This app already uses `nabd_engage` (<https://pub.dev/packages/nabd_engage>),
probably 0.1.x. You will move it to **0.2.0** and apply the new features that
make sense for this app. Follow this guide exactly and don't invent APIs.

No code has to change: `Nabd.init`, `onUserLogin`, `logEvent` and `logout`
work as before. The one new limit is that `accountId` may only hold letters,
digits, `-`, `_` and `.` (at most 64); if this app's holds anything else, stop
and tell the owner. The rest is optional and is done step by step below,
**asking the owner before the optional steps**.

## Rules

1. **No real user data.** The backend is a test backend that accepts writes
   without sign-in. Keep the SDK off in release builds, as the existing wrapper
   does. Change that only if the owner says so.
2. Never send passwords, tokens, payment card data, national IDs, emails or
   phone numbers, in events or in profile properties. Screen names must be
   route **patterns** (`/orders/:id`), never real paths with IDs in them.
3. Don't add a `google-services.json` or `GoogleService-Info.plist` for Nabd,
   and don't change the app's own Firebase setup. The SDK carries its own.
4. Don't change the app's `accountId`. Ever. It identifies the app.
   Don't change what is passed as `Identity` either. If the app adds a prefix
   such as `myapp:` to it, keep the prefix: without it, every user would be
   recorded again as a new person.
5. Don't upgrade or downgrade other packages without asking the owner.
6. Don't commit or push unless the owner asks.

## 1. Find out where things stand

1. In `pubspec.lock`, read the `nabd_engage` version. If it is already 0.2.0,
   skip to step 3.
2. Find the app's wrapper around `Nabd` (usually a class such as
   `NabdAnalytics` implementing `Analytics`). All new calls go through it. If
   the app calls `Nabd` directly, create the wrapper described in
   `INTEGRATE_NABD.md` section 3 first and move the calls into it.
3. Note which of these the app already has, because they decide which optional
   steps apply: `firebase_messaging`, a `MaterialApp` or `MaterialApp.router`
   with a `builder`, a router (`go_router`, `auto_route`, `Navigator` named
   routes), a purchase or checkout flow, a privacy or consent setting.

## 2. Upgrade the package

Check compatibility first. Stop and report if any fails.

| Check | Required |
|---|---|
| `flutter --version` | Dart 3.12.2 or later |
| `device_info_plus`, if used | 10 to 13 |
| `package_info_plus`, if used | 4 to 10 |
| `firebase_core`, if used | 4.x or 5.x |
| `cloud_firestore`, if used | 6.x or 7.x |
| Android `minSdk` / iOS target | 24 / 15.0 |

0.1.1 added two dependencies, `device_info_plus` and `package_info_plus`. If the
app has older ones, the resolver may refuse. Report the conflict to the owner
and don't force it.

```sh
flutter pub add nabd_engage:^0.2.0
flutter pub get
flutter analyze
```

If pub cannot find 0.2.0, don't work around it: ask the owner whether it has
been published yet.

iOS: run `cd ios && pod install --repo-update` if the build asks for it. The
next iOS build can take 15 minutes. Allow for that before deciding it hung.

## 3. What changes without any code

Tell the owner about these. No action needed.

* Every event now also carries the phone model, OS and version, language, time
  zone, app version and build, and a random install ID. Profiles list their
  devices. None of it identifies a person. The dashboard shows it.
* The SDK records an `App Launched` event by itself when a visit starts. A visit
  ends after 20 minutes without activity. Events carry a session ID.
* On logout, if a push token was set, the SDK tells the server at once that the
  phone now belongs to the new anonymous profile.

## 4. Extend the wrapper

Add these to the app's `Analytics` interface and implementation. Keep the
existing methods as they are.

```dart
abstract interface class Analytics {
  // ...identify, track, reset stay as they are.

  /// A purchase. [details] describe the order, [items] what was in it.
  void purchase(Map<String, Object?> details, List<Map<String, Object?>> items);

  /// Call when a screen opens. Use the route pattern, never one with IDs.
  void screen(String name);

  /// Changes the current user's profile, signed in or not.
  void setProfile(Map<String, Object?> properties);

  /// Stops all recording, for example from a privacy setting.
  void setTrackingAllowed(bool allowed);
}

// In NabdAnalytics:
@override
void purchase(Map<String, Object?> details, List<Map<String, Object?>> items) =>
    Nabd.recordChargedEvent(details, items);

@override
void screen(String name) => Nabd.recordScreenView(name);

@override
void setProfile(Map<String, Object?> properties) => Nabd.profileSet(properties);

@override
void setTrackingAllowed(bool allowed) => Nabd.setOptOut(!allowed);
```

Other profile calls exist if the app needs them: `profileIncrementValue`,
`profileDecrementValue`, `profileAddMultiValue(s)`, `profileRemoveMultiValue(s)`,
`profileSetMultiValues`, `profileRemoveValueForKey` and `profileGetProperty`.
Add wrapper methods only for what the app really uses.

Also update any fake or mock of `Analytics` in the tests so they still compile.

## 5. Use them where they belong

Only where the app has the flow. Skip the rest.

**Screens.** One `NavigatorObserver` records them all. Add it to the router's
observers. For `go_router` that is `GoRouter(observers: [...])`.

```dart
class NabdScreenObserver extends NavigatorObserver {
  NabdScreenObserver(this._analytics);
  final Analytics _analytics;

  void _record(Route<dynamic> route) {
    final name = route.settings.name;
    if (name != null && name.isNotEmpty && name != '/') _analytics.screen(name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previous) => _record(route);

  @override
  void didPopNext(Route<dynamic> route) => _record(route);
}
```

If route names contain IDs, name the routes with patterns instead
(`settings: RouteSettings(name: '/orders/:id')`), or skip screens and report why.

**Purchases.** Where an order is confirmed by the backend, never before:

```dart
analytics.purchase(
  {'Amount': order.total, 'Currency': 'SAR', 'Payment': order.method},
  [for (final i in order.items) {'name': i.name, 'qty': i.quantity, 'price': i.price}],
);
```

Item maps may contain strings, numbers and booleans only. No lists inside.

**Privacy setting.** If the app has an analytics consent switch, connect it to
`setTrackingAllowed`, and apply the saved choice at startup. If it has none,
don't invent one: mention it to the owner.

## 6. Optional features: ask the owner first

Ask: "Do you want in-app messages, an inbox, feature flags, or push
notifications from the dashboard?" Do only the ones they say yes to.
Campaigns and settings are readable by anyone with the app: never put secrets
in them.

### In-app messages, inbox, display units

Show in-app messages over every screen. If `MaterialApp` already has a
`builder`, wrap what it returns:

```dart
MaterialApp(
  builder: (context, child) =>
      Nabd.inAppHost(existingBuilder?.call(context, child) ?? child!),
)
```

Route the buttons of messages. The dashboard's button link is whatever the app
understands, such as `/orders/12`:

```dart
// Once, at startup. Keep the subscription for the app's lifetime.
Nabd.inAppActions.listen((action) {
  final url = action.url;
  if (url != null && url.startsWith('/')) router.go(url); // Only the app's own routes.
});
```

Only follow links that are the app's own routes. For `https://` links use the
app's existing way of opening a web page, if it has one.

An inbox screen: `Nabd.showInbox(context)` opens a ready-made one. The unread
count for a badge is `await Nabd.getInboxMessageUnreadCount()`.

Display units are content the app draws itself, such as a home banner:
`Nabd.getAllDisplayUnits()`, then `Nabd.pushDisplayUnitViewedEvent(id)` when it
is shown and `Nabd.pushDisplayUnitClickedEvent(id)` when tapped.

### Feature flags, values and A/B experiments

After `init`:

```dart
await Nabd.setDefaultsMap({'ShowBanner': false, 'MaxItems': 10});
await Nabd.fetchAndActivate(); // At most every 12 hours by itself.
```

Read with `Nabd.getFeatureFlag('ShowBanner', false)`,
`Nabd.getProductConfigLong('MaxItems')`, `Nabd.getProductConfigString`,
`Nabd.getProductConfigBoolean`, and `Nabd.getVariants()` for experiments.
Always give a default that is the safe behavior, because the first launch has
nothing downloaded.

### Push notifications

Only if the app already uses `firebase_messaging`. Don't add Firebase to an app
that has none.

```dart
final messaging = FirebaseMessaging.instance;
final token = await messaging.getToken(); // After permission was granted.
if (token != null) Nabd.setPushToken(token);
messaging.onTokenRefresh.listen(Nabd.setPushToken);

FirebaseMessaging.onMessage.listen(
  (m) => Nabd.pushNotificationViewedEvent(m.data),
);
FirebaseMessaging.onMessageOpenedApp.listen(
  (m) => Nabd.pushNotificationClickedEvent(m.data),
);
final first = await messaging.getInitialMessage(); // Opened from a closed app.
if (first != null) Nabd.pushNotificationClickedEvent(first.data);
```

Put it where the app already handles its push setup. Pushes that did not come
from the dashboard are ignored by these calls, so call them for every push.
Route `message.data['url']` the same way as in-app message buttons.

Then tell the owner what only they can do: in the **app's own** Firebase
console generate a service account key and paste it in the dashboard (Push →
Connect), and for iOS upload an APNs key there. Never ask for or handle that
key yourself.

## 7. Verify

1. `flutter analyze` and the existing tests pass.
2. Run a **debug** build on Android and iOS. Log in with a test account, open a
   few screens, trigger a purchase if there is one, log out.
3. No console line starts with `[Nabd]`. Success is silent; problems are printed
   with that prefix.
4. Ask the owner to look at <https://nabd-phase0.web.app> (admin sign-in
   needed): events show the phone and app version, `App Launched` appears,
   screens and `Charged` events show up, and the user page lists the devices.

## Troubleshooting

| Symptom | Cause |
|---|---|
| Version solving fails | `device_info_plus` or `package_info_plus` out of range: see step 2 |
| `[Nabd] Call Nabd.init() first` | `start()` didn't run, or this is a release build |
| `[Nabd] Write rejected` | Often a changed `accountId`, or a device clock far off |
| A red error box where an in-app message should be | Wrapped with `inAppHost` somewhere other than `MaterialApp.builder` |
| In-app message never shows | Campaign is not live, the rule does not match, or it was already shown (max views). Check in the dashboard |
| Push never arrives | No service account connected for this app, or the sender is not running (`PUSH_SETUP.md`) |

## Report back

Give the owner: the version before and after, the files you changed, which
optional steps you did and which you skipped and why, any screen names or event
properties you decided against for privacy, and anything that needs them: the
Firebase service account, the APNs key, the consent setting.
