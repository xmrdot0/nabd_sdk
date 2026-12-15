# Development notes (not published to pub.dev)

## Layout

| Path | What it holds |
|---|---|
| `lib/src/nabd.dart` | Public API |
| `lib/src/core/` | Identity and validation rules, no Firebase |
| `lib/src/backend/` | Where records go, and the Firebase config |
| `firebase/` | Security rules and indexes |
| `dashboard/` | Admin dashboard (Flutter web) |
| `example/` | Small app for trying the SDK |

## Install without pub.dev

```yaml
dependencies:
  nabd_engage:
    git:
      url: https://github.com/xmrdot0/nabd_sdk.git
      ref: main
```

Or, while changing the SDK and an app together: `path: ../nabd_sdk`.

## Dashboard

Live at <https://nabd-phase0.web.app>. To become an admin, create an account
there, then add a document named after the ID it shows to the `admins`
collection in the Firebase console.

Each app has its own account ID. The project list shows IDs found in the data.
To name one, add a document to the `projects` collection in the console: the
document ID is the account ID, with a `name` field.

```sh
cd dashboard && flutter build web --output=../firebase/hosting
cd ../firebase && firebase deploy --only hosting
```

## Test

```sh
flutter test
```
