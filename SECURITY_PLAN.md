# Securing Nabd: the plan

Written 2026-12-16. Stage 1 is done and live. Nothing else is built yet.

## Where we are

Reading is locked: without an admin sign-in nobody can read profiles, events or
push keys. **Writing is open.** The keys that allow it ship inside the public
pub.dev package, so nobody even has to take an app apart.

Tried against a local copy of the rules before stage 1, with no sign-in. All
succeeded:

| What an attacker can do | Why it matters |
|---|---|
| Add their own phone to another user's profile | They receive that user's pushes |
| Change another user's profile | Wrong names, plans and segments |
| Wipe another user's profile | Data gone, and they stop getting push |
| Invent events for any app | Analytics and A/B results can't be trusted |
| Store 900 KB in one value | Fills the database, slows the dashboard |

The first three need the victim's user ID. IDs look like
`smart_wash_driver:<id>`, so if `<id>` is a number it can be guessed. The first
also needs the attacker to have the app, to get a push token of their own.

Nothing real is at risk today: Smart Wash Driver keeps Nabd off in release
builds. **Don't turn it on before stage 2.**

## Stage 0: do today (you, free, no code)

1. **Limit the push keys.** The key pasted under Push → Connect is stored in our
   database. A normal "Generate new private key" file can control much of that
   app's Firebase project. Make a separate service account instead, in Google
   Cloud console → IAM → Service accounts, with only the role **Firebase Cloud
   Messaging API Admin**, and paste its key. If you already pasted a full key,
   delete that key in the console.
2. **Limit the sender's key** (`~/nabd-key.json`) to **Cloud Datastore User**.
3. **Turn off sign-up** in `nabd-phase0` → Authentication → Settings. Admins are
   added by hand anyway.

## Stage 1: tighter rules (done, live since 2026-12-16)

The rules now refuse:

* wiping a profile, or removing its phones or a section, in one write;
* changing more than one phone, or removing more than one property, per write;
* shrinking or stuffing the list of anonymous IDs;
* pointing an anonymous ID at another user;
* events older than 90 days, more than 2 days ahead, or that never expire.

No app changes were needed: the real SDK ran against these rules with every
write accepted.

**Still possible**, tried again after the change: adding a phone to someone's
profile, changing their values or removing them one at a time, inventing events
and storing oversized values. Rules can't stop these, because they can't tell a
real app from a script.

## Stage 2: real protection (free plan)

Two separate proofs, and both are needed.

**A. "This is our app": Firebase App Check.** Google (Play Integrity) and Apple
(App Attest) vouch that a request comes from the real app on a real device.
Scripts are turned away.

**B. "This is that user": a signature from your backend.** At login your server
returns `sha256(secret + userId + secret)`. The app passes it to Nabd, and the
rules check it. The secret never leaves your server and the database.

Tested on the emulator: a right signature is accepted and a wrong one refused.
Also tested: keeping the signature as an ordinary field is **not** safe, because
a merged write inherits the stored one. It has to be part of the profile's
document name, which every write has to state.

Do it in a **new production project** (`nabd-prod`). Old SDK versions keep
working against `nabd-phase0` for testing, and nothing has to be switched off.

| Who | Work |
|---|---|
| Me | New project and rules, SDK 0.2.0, dashboard and sender pointed at it |
| You | Create each app in the project: Android package and SHA-256, Apple Team ID; link Play Integrity in Play Console |
| Each app's backend | Return the signature at login |
| Each app | Upgrade the SDK and pass the signature |

Costs and limits:

* No paid plan needed. Play Integrity allows 10,000 requests a day by default.
* Each signed write costs one extra database read from the free quota.
* One Android app can be linked to five Cloud projects for Play Integrity, so
  this doesn't clash with an app's own Firebase.
* The dashboard needs App Check too (reCAPTCHA), or it locks itself out.

Tried on the iOS simulator, 2026-12-16: App Check starts on the SDK's second
Firebase app, even in a host with no Firebase of its own, and asks for a token
for Nabd's app. Writes keep working while it fails and isn't enforced. No token
was issued, because the App Check API is off in `nabd-phase0`. Still to prove:
a token issued and accepted, Android, and a real phone.

**Still open after stage 2:** database rules can't see *which* app is calling,
so one genuine app could write anonymous data into another app's account. A
modified genuine app could also flood your quota.

## Stage 3: a server in front (Blaze, pay per use)

The SDK sends to our own function, which checks App Check, ties each app to its
account, limits sizes and request rates, and writes to the database. Clients
get no write access at all.

It closes what stage 2 leaves open. It is also the biggest job: the SDK needs
its own offline queue, which Firestore gives us for free today. Do it when
other companies use Nabd, or when traffic outgrows the free plan anyway.

## Decided 2026-12-16: not all the apps are ours

Other companies will use Nabd, so **stage 3 is the target**, and the rules-only
signature design in stage 2 is not worth building first: a server would replace
it. That adds work the stages above don't cover:

1. **Dashboard access per company.** Done, live since 2026-12-16: an
   `admins` record is the owner or lists its accounts, and the rules refuse
   everything else.
2. **A server in front (stage 3).** It ties each app to its account and checks
   the user signature from that company's backend, with one secret per account.
3. **App Check is optional per company.** Linking Play Integrity needs an Owner
   of the Nabd Cloud project, so a company would have to let us into their Play
   Console. The signature needs none of that.
4. **Their push keys are our responsibility.** Accept only send-only keys.
5. **User IDs must be unique per company.** A profile is stored as
   `u_<identity>` whatever the account, so once one company has user `42`,
   every write for another company's user `42` is refused. Until the SDK puts
   the account in the key, each company must prefix its IDs, as Smart Wash
   Driver does.

### Still to decide

* Is the Blaze plan acceptable? Stage 3 needs it.
* Will the other companies sign in to the dashboard themselves?

## Sources

* <https://developer.android.com/google/play/integrity/setup>
* <https://firebase.google.com/docs/app-check>
* <https://firebase.google.com/docs/app-check/android/play-integrity-provider>
* <https://pub.dev/documentation/firebase_app_check/latest/firebase_app_check/FirebaseAppCheck-class.html>
