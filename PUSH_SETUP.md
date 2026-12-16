# Turning push on

Everything is built and tested locally. Sending needs a few things only you can do.
Pick **A** (free, runs on your computer) or **B** (Blaze, runs by itself).

## A. Free: the sender program on your computer

Pushes go out only while it is running.

1. **A key for the Nabd project (once).** Firebase console of `nabd-phase0` →
   Project settings → Service accounts → **Generate new private key**. Save the
   file somewhere outside this repository, for example `~/nabd-key.json`. It can
   read and write all the data: treat it like a password.
2. **Run it:**

   ```sh
   cd firebase/functions
   npm install
   GOOGLE_APPLICATION_CREDENTIALS=~/nabd-key.json npm run worker
   ```

   It prints a line for every push it sends, and keeps waiting for the next.
   Stop it with Ctrl+C. For a cron job use `npm run worker:once`, which sends
   what is queued and exits.
3. A push more than 60 minutes late is **not** sent, so that an old offer
   never goes out late. It is marked failed and says why. Change this with
   `--max-age <minutes>`.
4. **Scheduled pushes** (dashboard: Push → When → Later) go out only if the
   sender is running at that time, or within the 60 minutes after it. With
   `worker:once` in a cron job, run it every few minutes.

## Testing a message (A/B and control group)

In the dashboard, under **Push**:

* **Test a second message (A/B)** sends message A to half the audience and B to
  the other half.
* **Control group** holds a share of the audience back: they get nothing. It
  shows whether pushing is better than not pushing, and needs a goal event.
* **Goal event** is the event that means it worked, such as `Order Placed`,
  counted for the chosen time after sending.

Open the push in **History** to compare. A winner is named only when the
difference is unlikely to be chance, which needs at least 30 users per group
and a few who did the goal. One user is in one group on all their phones.
Restart the sender program after updating it: an older one ignores the control
group and sends message A to everyone.

## B. Blaze: runs without your computer

Cloud Functions need billing. In the Firebase console of `nabd-phase0`:
**Upgrade → Blaze**. The free monthly quota is the same as the free plan, and you
pay only above it. Add a budget alert while you are there. Then:

```sh
cd firebase/functions && npm install && cd ..
firebase deploy --only functions,firestore:rules
```

The functions are `sendPush` and `sendScheduledPushes` (checks every minute,
through Cloud Scheduler), in `me-central2`. Do not run it together with the
sender program for long: they cannot send the same push twice, but there is no
reason to run both.

## For both: each app

1. **Its service account.** In the **app's own** Firebase console (the one its
   `firebase_messaging` uses): Project settings → Service accounts → Generate
   new private key. In the dashboard: pick the project → **Push → Connect** →
   paste the file. It is saved where no browser can read it back. To replace it,
   paste a new one. It is kept in Firestore for now, readable only by the
   sender. Moving it to Secret Manager is the next hardening step.
2. **iOS only: an APNs key.** In the app's Firebase console: Project settings →
   Cloud Messaging → Apple app configuration → upload an APNs authentication key
   (.p8) from your Apple Developer account. Android needs nothing extra.
3. **The app** reports its token and what users open: see the README.

## Limits of this version

* Reads at most 5,000 profiles per push. Big audiences need batching.
* The sender keeps an app's key in memory until it restarts, so after replacing
  a key the first push may use the old one. Restart it.
* A push shows as "viewed" only if the app reports it. When the app is in the
  background, iOS and Android show it without running your code.
* Scheduled pushes and recurring campaigns are not built yet.
