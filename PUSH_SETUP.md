# Turning push on

Everything is built and tested locally. Sending needs three things only you can do.

## 1. Blaze plan (once)

Cloud Functions need billing. In the Firebase console of `nabd-phase0`:
**Upgrade → Blaze**. The free monthly quota is the same as the free plan, and you
pay only above it. Add a budget alert while you are there.

Then deploy the function and the rules:

```sh
cd firebase/functions && npm install && cd ..
firebase deploy --only functions,firestore:rules
```

The function is `sendPush`, in `me-central2`. It runs when the dashboard queues
a push and sends it through the app's own Firebase project.

## 2. Each app: its service account

In the **app's own** Firebase console (the one its `firebase_messaging` uses):
Project settings → Service accounts → Generate new private key.
In the dashboard: pick the project → **Push → Connect** → paste the file.

It is saved where no browser can read it back. To replace it, paste a new one.
It is stored in Firestore for now, readable only by the function. Moving it to
Secret Manager is the next hardening step.

## 3. iOS: APNs key (each app)

In the app's Firebase console: Project settings → Cloud Messaging → Apple app
configuration → upload an APNs authentication key (.p8) from your Apple
Developer account. Android needs nothing extra.

## Limits of this version

* Reads at most 5,000 profiles per push. Big audiences need batching.
* The function keeps an app's key in memory until it restarts, so after
  replacing a key the first push may use the old one. Redeploy, or wait.
* A push shows as "viewed" only if the app reports it. When the app is in the
  background iOS and Android show it without running your code.
* Scheduled pushes and recurring campaigns are not built yet.
