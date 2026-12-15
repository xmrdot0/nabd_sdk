'use strict';
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { processJob } = require('./lib/push');

initializeApp();
const db = getFirestore();
const apps = new Map();

/**
 * The FCM client of the app's own Firebase project. Its service account is in
 * `secrets/{accountId}`, which no client can read, only this code.
 */
async function messagingFor(accountId) {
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
}

exports.sendPush = onDocumentCreated(
  { document: 'pushJobs/{jobId}', region: 'me-central2', timeoutSeconds: 540, memory: '512MiB' },
  (event) => processJob({ db, jobId: event.params.jobId, messagingFor }),
);
