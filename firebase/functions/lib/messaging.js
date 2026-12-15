'use strict';
const { initializeApp, cert } = require('firebase-admin/app');
const { getMessaging } = require('firebase-admin/messaging');

/**
 * Gives the FCM client of an app's own Firebase project. Its service account
 * is in `secrets/{accountId}`, which no client can read, only code running
 * with admin rights, like this.
 *
 * A key is kept until the process restarts, so after replacing one the first
 * push may still use the old one.
 */
function createMessagingFor(db) {
  const apps = new Map();
  return async function messagingFor(accountId) {
    if (apps.has(accountId)) return getMessaging(apps.get(accountId));
    const snap = await db.doc(`secrets/${accountId}`).get();
    const raw = snap.exists ? snap.get('serviceAccount') : null;
    if (typeof raw !== 'string') return null;
    let key;
    try {
      key = JSON.parse(raw);
    } catch {
      // Never echo the parser's message: it can quote part of the key.
      throw new Error('The saved service account is not valid JSON.');
    }
    const app = initializeApp({ credential: cert(key) }, `fcm-${accountId}`);
    apps.set(accountId, app);
    return getMessaging(app);
  };
}

module.exports = { createMessagingFor };
