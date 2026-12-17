# Replacing the backend (not published to pub.dev)

Firebase is the MVP's backend and will be replaced. This is what the
replacement has to do. **Keep it up to date: when a feature starts relying on
something Firestore does for free, write it here.**

## What to change

| Part | Implement | Then point to it in | Firebase lives in |
|---|---|---|---|
| SDK | `NabdBackend`, `NabdContentSource` | `lib/src/backend/connect.dart` | `lib/src/backend/firebase/` |
| Dashboard | `AdminAuth`, `AdminRepository` | `dashboard/lib/data/connect.dart` | `dashboard/lib/data/firebase/` |
| Sender and rules | Rewritten as part of the server | | `firebase/` |

The SDK's public API doesn't change: `init` already takes `token` and `region`,
and both reach the connector. A test in the SDK and in the dashboard fails if
Firebase is imported anywhere else.

## SDK

### What the sender of records owes the SDK (`NabdBackend`)

Firestore does all of this today, so **the new SDK code must build it**:

* `send` returns at once and never throws.
* Unsent records are kept on disk, survive the app closing, and are retried.
* They are sent in order.
* A record sent twice is stored once, by its `id`.
* `setOffline(true)` holds records until it is set back.

`connectBackend` must also work with no network, or nothing gets recorded until
there is one.

### A record (`lib/src/core/record.dart`)

| Field | Meaning |
|---|---|
| `id` | 32 hex characters, unique |
| `type` | `event`, `login` or `profile` |
| `ts` | When it happened, on the phone's clock (UTC) |
| `anonId` | `a-` and 32 hex. New after logout or a change of user |
| `deviceId` | Lasts until uninstall |
| `device` | OS, model, brand, language, time zone, app version, build and ID |
| `identity` | The app's own user ID, when signed in |
| `name` | Event name |
| `props` | Event properties, or profile fields on a login |
| `profileOps` | `remove`, `replaceList`, `addToList`, `removeFromList`, `increment` |
| `items` | What was bought, on `Charged` |
| `session` | Current visit |
| `location` | Only when the app calls `setLocation` |
| `pushToken` | Kept on the profile, never on events |

The account ID comes from `init`. Limits are in
`lib/src/core/validation.dart`.

### What the server does with a record

| Type | Effect |
|---|---|
| `event` | Store the event, update the profile |
| `profile` | Update the profile only |
| `login` | Store the event, update the profile, link `anonId` to the user |

* A **profile** belongs to one anonymous ID, or to one user. A user is an
  account and an identity together: two apps can both have user `42`.
* Updating a profile **merges**: properties not mentioned stay. It holds
  properties, linked anonymous IDs, the location, the last-seen time, and one
  entry per `deviceId` with the device details, push token and last-seen time.
* An anonymous ID links to **one user only**, forever. That is how activity
  before login is counted for the user.
* Logout sends a `profile` record, so the phone and its push token move to the
  new anonymous profile.
* Refuse events older than 90 days or more than 2 days ahead. Add the time
  received. Each event carries an expiry date 90 days out (`expireAt`), but
  **nothing deletes it yet**: Firestore's automatic deletion isn't switched on.

### What the app downloads (`NabdContentSource`)

Times are milliseconds since 1970.

* **Campaigns:** this account's live ones, at most 100. `id`, `name`, `type`
  (`inapp`, `inbox`, `display`), `content` {`title`, `body`, `imageUrl`,
  `layout`, `buttons` [{`label`, `url`}], `data`}, `trigger` {`event`}, `where`,
  `startAt`, `endAt`, `maxViews`, `priority`, `createdAt`.
* **Settings:** `values` {name: value} and `experiments` {name: {`variants`:
  [{`name`, `weight`, `values`}]}}, or null.

An app must never be able to download anything else.

## Dashboard

The two interfaces in `dashboard/lib/data/` say what is needed.

* The server enforces who sees what: the owner sees every account, a company
  admin only their own.
* A push key can be saved and never read back.
* Analytics and push test results are worked out in the browser from raw
  events. That works at MVP size only; computing them on the server means
  changing those interface methods.

## Push sender (`firebase/functions/lib/`)

* A job is `queued` or `scheduled`, then `sending`, then `done` or `failed`.
  Only a scheduled one can be cancelled. It is claimed once, and not sent when
  it is far too late.
* One push per token: the profile seen last with that phone wins.
* Test groups are saved before sending, so the dashboard can compare them.
* Dead tokens are removed. The message carries `nabdCampaignId`.
* **FCM stays.** Each app's own Firebase project delivers its pushes, whatever
  stores Nabd's data.

Audience rules are evaluated in three places that must agree:
`lib/src/engage/rules.dart`, `dashboard/lib/data/rules.dart` and
`firebase/functions/lib/rules.js`.

## Don't copy these from the MVP

* Anyone with the app's key can write as any user. The server has to check the
  app and the user (`SECURITY_PLAN.md`).
* The `u_<account>:<identity>` IDs, and accepting the older `u_<identity>`.

## The day of the switch

* Installed apps keep using Firebase until they ship the new SDK, so **both
  run side by side**.
* Move the stored data: profiles, anonymous ID links, events, campaigns,
  settings, admins, push keys and jobs. Profile properties are only sent at
  login or when changed, so a server that starts empty won't have them.
* The phone's own IDs, sign-in and push token carry over by themselves.
* **Events still unsent** in Firestore's offline queue are lost if the new SDK
  drops Firestore. Decide whether that matters, or keep it for one version.
