# Task: add the `nabd_engage` SDK to this Flutter app

You are integrating `nabd_engage` 0.1.0 (<https://pub.dev/packages/nabd_engage>)
into the Flutter project you are working in. It identifies users and records
events, which appear in an admin dashboard.

It is an **early test version** with a test backend. Follow this guide exactly
and don't invent APIs.

## Rules

1. **No real user data.** The backend accepts writes without sign-in. Enable the
   SDK in debug and profile builds only (the code below does this). Change that
   only if the project owner says so.
2. Never send passwords, tokens, payment data, national IDs, emails or phone
   numbers. Use test accounts when trying it.
3. Don't add a `google-services.json` or `GoogleService-Info.plist` for Nabd, and
   don't change the app's own Firebase setup. The SDK carries its own config.
4. Don't upgrade or downgrade other packages without asking the owner.
5. Don't commit or push unless the owner asks.

## 1. Check compatibility first

Stop and report if any of these fails.

| Check | Required |
|---|---|
| `flutter --version` | Dart 3.12.2 or later |
| `firebase_core`, if used | 4.x or 5.x |
| `device_info_plus`, `package_info_plus`, if used | 10 to 13, and 4 to 10 |
| `cloud_firestore`, if used | 6.x or 7.x |
| Android `minSdk` | 24 or later |
| iOS deployment target | 15.0 or later |
| Platforms | Android and iOS only. Elsewhere the SDK does nothing |

Raising `minSdk` or the iOS target drops older devices, so ask before doing it.

## 2. Install

```sh
flutter pub add nabd_engage
```

For iOS, set `platform :ios, '15.0'` in `ios/Podfile` and
`IPHONEOS_DEPLOYMENT_TARGET = 15.0` in the Xcode project if they are lower.

The first iOS build compiles Firestore and can take 15 minutes or more. Allow
for that before deciding it has hung.

## 3. Add one wrapper

App code should depend on this interface, not on `Nabd` directly. Put it where
the project keeps its services, and register it with the project's existing
dependency injection.

Replace `myapp` and `ACC-MYAPP` with a short, permanent name for this app. No
two apps may share them: the dashboard tells apps apart by the account ID.

```dart
import 'package:flutter/foundation.dart';
import 'package:nabd_engage/nabd_engage.dart';

abstract interface class Analytics {
  void identify(String userId, {Map<String, Object?> profile});
  void track(String event, [Map<String, Object?> properties]);
  void reset();
}

class NabdAnalytics implements Analytics {
  static const _app = 'myapp';

  /// Call once at startup. Without it, every other call is ignored.
  static void start() {
    if (kReleaseMode) return; // Test backend: no real users.
    Nabd.init(accountId: 'ACC-MYAPP', token: 'sdk_test');
  }

  @override
  void identify(String userId, {Map<String, Object?> profile = const {}}) {
    // The prefix keeps apps apart: they share one database, so user "1" here
    // and user "1" in another app would otherwise become the same person.
    Nabd.onUserLogin({...profile, 'Identity': '$_app:$userId'});
  }

  @override
  void track(String event, [Map<String, Object?> properties = const {}]) {
    Nabd.logEvent(event, properties);
  }

  @override
  void reset() {
    Nabd.logout();
  }
}
```

Keep `accountId` the same forever. Changing it on a device that has already sent
data makes the server reject that device's writes.

## 4. Start it

In `main()` (check every entry point, including flavor files such as
`main_dev.dart`):

```dart
WidgetsFlutterBinding.ensureInitialized();
// The app's own Firebase.initializeApp(), if any, stays here, before Nabd.
NabdAnalytics.start();
```

There is no need to await it. Calls made while it is starting are kept in order.

## 5. Connect users

| Moment | Call |
|---|---|
| Successful login or sign-up | `identify(user.id, profile: {'Name': user.name})` |
| App start with a saved session, **once per install** | `identify(...)`, so users already logged in are known. Guard it with a saved flag |
| Every logout, including forced ones such as an expired token | `reset()` |

`userId` must be the backend's stable ID for the user, never an email or phone
number. With the prefix it must be 200 characters or fewer.

## 6. Add events

Read the app's main user journeys and pick **5 to 10** meaningful actions, for
example `Product Viewed`, `Added To Cart`, `Checkout Started`, `Order Placed`.

- Log after the action succeeds, in the bloc, cubit, controller or use case.
  Never inside `build()`.
- Name events in Title Case, the same way everywhere. Names are case-sensitive.
- The SDK records `App Launched` by itself. Everything else is explicit. Use
  `recordChargedEvent` for purchases and `recordScreenView` for screens.
  Push notifications are not in this version; `setPushToken` only stores the
  token.

| Item | Limit |
|---|---|
| Event name | 1 to 120 characters, no `.` or `:`, not starting with `$` |
| Event properties | At most 50 |
| Property values | String (1,024 characters), number, bool or `DateTime` |
| Not allowed in events | `null`, lists, maps |
| Profile fields | Same, plus lists of strings (100 items) |

Anything outside the limits is dropped, not thrown.

## Optional: messages from the dashboard

Only when the owner asks for in-app messages, an inbox or feature flags.

1. In `MaterialApp`, add `builder: (context, child) => Nabd.inAppHost(child!)`.
   With `go_router` or `MaterialApp.router`, the same `builder` parameter works.
2. Listen once to `Nabd.inAppActions` and route `action.url`: the dashboard's
   button links are whatever the app understands, such as `/orders/12`.
3. Flags: `await Nabd.setDefaultsMap({...})` after `init`, then
   `Nabd.fetchAndActivate()`. Read with `Nabd.getFeatureFlag(key, default)`.
4. Campaigns and settings are public to anyone with the app: no secrets.

## Optional: push notifications

Only when the owner asks, and only if the app already uses `firebase_messaging`.
Do not add Firebase to an app that has none.

1. After `Nabd.init`, and after notification permission is granted, call
   `Nabd.setPushToken(token)` with `FirebaseMessaging.instance.getToken()`, and
   again from `onTokenRefresh`.
2. Call `Nabd.pushNotificationClickedEvent(message.data)` from
   `onMessageOpenedApp` and for `getInitialMessage()`, and
   `Nabd.pushNotificationViewedEvent(message.data)` from `onMessage`. Pushes
   that did not come from the dashboard are ignored, so call them for every push.
3. Route `message.data['url']` the same way as in-app message buttons.
4. Ask the owner to connect this app's Firebase service account in the
   dashboard (Push → Connect). Never ask for or handle that file yourself.

## 7. Verify

1. `flutter analyze` and the existing tests pass. Tests need no mocking: calls
   are ignored when `start()` was never called.
2. Run a **debug** build on Android and on iOS. Log in with a test account,
   trigger the events, then log out.
3. No console line starts with `[Nabd]`. Success is silent; problems are printed
   with that prefix.
4. Ask the owner to check <https://nabd-phase0.web.app> (admin sign-in needed):
   the events appear under `myapp:<userId>`.

## Troubleshooting

| Symptom | Cause |
|---|---|
| `[Nabd] Call Nabd.init() first` | `start()` didn't run, or this is a release build |
| `[Nabd] Write rejected` | Often a changed `accountId`, or a device clock far off |
| `[Nabd] init failed` | Read the error after it. Often a platform version or native build problem |
| Version solving fails | Compare with the table in step 1 and report it |
| Events missing while offline | Expected. They are sent when the device reconnects and the app is running |

## Report back

- The files you changed, and any minimum platform version you raised.
- The account ID and app prefix you chose.
- The events you added, with where each one is logged.
- What you verified on a device or simulator, and what you didn't.
