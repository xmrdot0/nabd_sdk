## 0.2.1

* Internal: the server the SDK talks to is chosen in one place. Nothing changes
  for your app.
* The example is now a small demo shop: sign-in, events, orders, in-app
  messages, an inbox, a home banner and a flag.

## 0.2.0

* A user's stored ID now includes the account ID, so two apps can use the same
  `Identity` (both can have a user `42`). Before, the second app's writes for
  that user were refused. Keep passing the same `Identity` values as before.
* `accountId` must be 1 to 64 letters, digits, `-`, `_` or `.`. With anything
  else, nothing is recorded and the reason is printed.

## 0.1.2

* Push notifications from the dashboard. The app keeps using its own
  `firebase_messaging`; the SDK is only told the token (`setPushToken`) and what
  the user opened (`pushNotificationClickedEvent`,
  `pushNotificationViewedEvent`), so campaigns report opens.
* Signing out now tells the server right away that the phone belongs to the new
  anonymous profile, so a push meant for the user who left is not delivered to
  the next person.

## 0.1.1

* Device and app details on every event, and a list of devices on each profile:
  model, OS and version, language, time zone, app version and build. A random
  install ID tells phones apart. Nothing here identifies a person.
* `recordEvent` (same as `logEvent`), `recordChargedEvent` and
  `recordScreenView`.
* Profile changes without signing in: `profileSet`, `profileRemoveValueForKey`,
  `profileIncrementValue`, `profileDecrementValue`, `profileSetMultiValues`,
  `profileAddMultiValue(s)`, `profileRemoveMultiValue(s)`, and
  `profileGetProperty`.
* `setOptOut`, `setOffline`, `setDebugLevel`, `setLocation`, `setPushToken` and
  `pushInstallReferrer`.
* The SDK now records `App Launched` itself, at the start of each visit (a
  visit ends after 20 minutes without activity).
* Questions about this device: `getEventCount`, `getEventFirstTime`,
  `getEventLastTime`, `getEventLog`, `getEventHistory`, `getAppLaunchCount`,
  `getTotalVisits`, `getLastVisitTime`, `getPreviousVisitTime`,
  `getScreenCount`, `getSessionElapsed`, `getUtmDetails`, `getNabdId` and
  `getDeviceId`.
* Campaigns from the dashboard, decided on the phone from what the phone
  knows (profile, event counts, visits, device, app version):
  * In-app messages: `Nabd.inAppHost` in `MaterialApp.builder`, `inAppActions`,
    `suspendInAppNotifications`, `discardInAppNotifications`,
    `resumeInAppNotifications`, `fetchInApps`, `clearInAppResources`.
  * Inbox: `getAllInboxMessages`, unread counts, mark read, delete, view and
    click events, and a ready-made `showInbox`.
  * Display units: `getAllDisplayUnits`, `getDisplayUnitForId` and their view
    and click events.
* Settings from the dashboard: feature flags, values and variables
  (`fetchAndActivate`, `getFeatureFlag`, `getProductConfig*`,
  `defineVariables`, `getVariable`, `onVariablesChanged`) and A/B experiments
  (`getVariants`).
* New dependencies: `device_info_plus` and `package_info_plus`.

## 0.1.0

* First test version (phase 0): `init`, `onUserLogin`, `logEvent` and `logout`.
* Android (minSdk 24) and iOS (15.0+). Sends data to a test Firebase project.
