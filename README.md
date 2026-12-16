# nabd_engage

Customer engagement SDK for Flutter: identify your users and record what they
do in your app.

> **Early test version.** It sends data to a test backend. Don't send real
> customer data. The package is proprietary: see the license.

Supports Android (minSdk 24) and iOS (15.0+).

## Install

```sh
flutter pub add nabd_engage
```

## Usage

```dart
import 'package:nabd_engage/nabd_engage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Nabd.init(accountId: 'ACC-123', token: 'sdk_test_...');
  runApp(const MyApp());
}
```

```dart
// On login or sign-up. "Identity" is your own ID for the user.
Nabd.onUserLogin({'Identity': 'user_123', 'Name': 'Ahmed'});

Nabd.logEvent('Product Viewed', {'id': 'SKU-88'});

// On logout.
Nabd.logout();
```

Events recorded while offline are sent when the device is back online. The SDK
never throws into your app. Problems are printed in debug builds.

### Purchases and screens

```dart
Nabd.recordChargedEvent(
  {'Amount': 50.5, 'Currency': 'SAR'},
  [
    {'name': 'Shirt', 'qty': 2},
    {'name': 'Cap', 'qty': 1},
  ],
);

Nabd.recordScreenView('Cart');
```

### Profile

These change the current user, signed in or not.

```dart
Nabd.profileSet({'Plan': 'free'});
Nabd.profileIncrementValue('Points', 5);
Nabd.profileDecrementValue('Points', 2);
Nabd.profileAddMultiValue('Tags', 'vip');
Nabd.profileRemoveMultiValue('Tags', 'trial');
Nabd.profileSetMultiValues('Favorites', ['a', 'b']);
Nabd.profileRemoveValueForKey('Plan');
final plan = await Nabd.profileGetProperty('Plan'); // As this app set it.
```

### Settings

```dart
Nabd.setOptOut(true);          // Stop recording. Remembered between launches.
Nabd.setOffline(true);         // Keep everything on the device for now.
Nabd.setDebugLevel(NabdLogLevel.debug); // Debug builds only.
Nabd.setLocation(24.71, 46.67); // The SDK never reads the GPS itself.
Nabd.setPushToken(token);      // For example from firebase_messaging.
Nabd.pushInstallReferrer(source: 'ads', medium: 'cpc', campaign: 'eid');
```

### What this device knows

```dart
await Nabd.getEventCount('Product Viewed');
await Nabd.getEventLastTime('Product Viewed');
await Nabd.getAppLaunchCount();
await Nabd.getTotalVisits();
await Nabd.getSessionElapsed();
```

The SDK records an `App Launched` event by itself when a visit starts. A visit
ends after 20 minutes without activity.

## Messages and settings from the dashboard

Campaigns are written in the dashboard. Every phone downloads the live ones
and decides for itself whether to show each, from what it knows about the
user. Nothing about a user is ever read from the server.

```dart
MaterialApp(
  // Shows in-app messages over every screen.
  builder: (context, child) => Nabd.inAppHost(child!),
  ...
);

// Buttons of in-app messages. Your app decides what a link means.
Nabd.inAppActions.listen((action) => router.go(action.url ?? '/'));

// The inbox: a ready-made screen, or build your own from the messages.
Nabd.showInbox(context);
final unread = await Nabd.getInboxMessageUnreadCount();

// Display units: content you draw yourself, such as a home banner.
final banners = await Nabd.getAllDisplayUnits();
Nabd.pushDisplayUnitViewedEvent(banners.first.id);
```

Feature flags, values and A/B experiments:

```dart
await Nabd.setDefaultsMap({'ShowBanner': false, 'MaxItems': 10});
await Nabd.fetchAndActivate(); // At most every 12 hours.

final show = await Nabd.getFeatureFlag('ShowBanner', false);
final max = await Nabd.getProductConfigLong('MaxItems');
final variants = await Nabd.getVariants(); // {'Checkout Button': 'B'}
```

Campaigns and settings can be read by anyone who has your app, so never put
anything private in them.

## Push notifications

Pushes are sent from the dashboard, through the app's own Firebase project. The
SDK needs only the device token and what the user opened. It does not depend on
`firebase_messaging`, so your versions stay yours.

```dart
final messaging = FirebaseMessaging.instance;
await messaging.requestPermission();

final token = await messaging.getToken();
if (token != null) Nabd.setPushToken(token);
messaging.onTokenRefresh.listen(Nabd.setPushToken);

// Count what the user does with a push. Pushes from elsewhere are ignored.
FirebaseMessaging.onMessage.listen(
  (m) => Nabd.pushNotificationViewedEvent(m.data),
);
FirebaseMessaging.onMessageOpenedApp.listen(
  (m) => Nabd.pushNotificationClickedEvent(m.data),
);
final first = await messaging.getInitialMessage(); // Opened from a closed app.
if (first != null) Nabd.pushNotificationClickedEvent(first.data);
```

The dashboard puts the link you typed in `data['url']`.

## What is collected

Every event carries the phone model, OS and version, language, time zone, app
version and build, and a random install ID. None of it identifies a person.
The SDK never asks for the location, contacts, advertising ID or any other
permission. `setOptOut(true)` stops all of it.

## Limits

| Item | Limit |
|---|---|
| Event name | 120 characters, no `.` or `:`, not starting with `$` |
| Event properties | 50: strings (1,024 characters), numbers, booleans, dates |
| Profile properties | 256, also lists of strings |
| `Identity` | 200 characters |
| `accountId` | 1 to 64 letters, digits, `-`, `_` or `.` |
