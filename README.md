# nabd_sdk

Nabd customer engagement SDK for Flutter. **Phase 0 (hard-coded):** writes
straight to Firestore. Android (minSdk 24) and iOS (15.0+) only.

## Install

From this private repository (your Git must be signed in to GitHub):

```yaml
dependencies:
  nabd_sdk:
    git:
      url: https://github.com/xmrdot0/nabd_sdk.git
      ref: v0.1.0
```

While changing the SDK and an app together, depend on the folder instead:
`path: ../nabd_sdk`.

## Usage

```dart
WidgetsFlutterBinding.ensureInitialized();
await Nabd.init(accountId: 'ACC-123', token: 'sdk_test_...');

Nabd.onUserLogin({'Identity': 'user_123', 'Name': 'Ahmed'});
Nabd.logEvent('Product Viewed', {'id': 'SKU-88'});
Nabd.logout();
```

## Layout

| Path | What it holds |
|---|---|
| `lib/src/nabd.dart` | Public API |
| `lib/src/core/` | Identity and validation rules, no Firebase |
| `lib/src/backend/` | Where records go. Fill in `firebase_config.dart` |
| `firebase/firestore.rules` | Prototype security rules |
| `dashboard/` | Admin dashboard (Flutter web) |
| `example/` | Small app for trying the SDK |

## Dashboard

Live at <https://nabd-phase0.web.app>. To become an admin, create an account
there, then add a document named after the ID it shows to the `admins`
collection in the Firebase console.

Publish a new version:

```sh
cd dashboard && flutter build web --output=../firebase/hosting
cd ../firebase && firebase deploy --only hosting
```

## Test

```sh
flutter test
```
