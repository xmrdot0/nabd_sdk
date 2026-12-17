# Development notes (not published to pub.dev)

## Layout

| Path | What it holds |
|---|---|
| `lib/src/nabd.dart` | Public API |
| `lib/src/core/` | Identity and validation rules, no Firebase |
| `lib/src/backend/` | What the SDK needs from a server, and which one it uses |
| `lib/src/backend/firebase/` | The only SDK code that knows Firebase |
| `firebase/` | Security rules and indexes |
| `dashboard/` | Admin dashboard (Flutter web) |
| `example/` | Small app for trying the SDK |

Firebase is temporary. Add a feature to an interface first, then to the
Firebase version, and note in [BACKEND.md](BACKEND.md) what the next server
must do for it.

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

Live at <https://nabd-phase0.web.app>. Access is given by hand in the Firebase
console: in the `admins` collection, add a document named after the account's
Firebase Auth ID (the dashboard shows it to anyone without access), with one of:

| Field | Type | Gives |
|---|---|---|
| `owner` | boolean `true` | Every app |
| `accounts` | array of account IDs | Those apps only |

A record with neither gives nothing. For a company, create their user under
Authentication → Users and list their account IDs exactly as their app passes
them to `Nabd.init`. The security rules enforce this, not only the dashboard.
It limits what a signed-in admin sees and changes; it does not stop someone
with the public API key from writing fake data (see `SECURITY_PLAN.md`).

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
