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

## Limits

| Item | Limit |
|---|---|
| Event name | 120 characters, no `.` or `:`, not starting with `$` |
| Event properties | 50: strings (1,024 characters), numbers, booleans, dates |
| Profile properties | 256, also lists of strings |
| `Identity` | 200 characters |
