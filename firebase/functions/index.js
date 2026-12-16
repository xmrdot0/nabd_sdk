'use strict';
// The Cloud Functions. They need the Blaze plan. Without it, run worker.js.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { processJob, isDue } = require('./lib/push');
const { createMessagingFor } = require('./lib/messaging');

initializeApp();
const db = getFirestore();
const messagingFor = createMessagingFor(db);

exports.sendPush = onDocumentCreated(
  { document: 'pushJobs/{jobId}', region: 'me-central2', timeoutSeconds: 540, memory: '512MiB' },
  (event) => processJob({ db, jobId: event.params.jobId, messagingFor }),
);

exports.sendScheduledPushes = onSchedule(
  { schedule: 'every 1 minutes', region: 'me-central2', timeoutSeconds: 540, memory: '512MiB' },
  async () => {
    const snapshot = await db.collection('pushJobs').where('status', '==', 'scheduled').get();
    for (const doc of snapshot.docs.filter((d) => isDue(d.data(), Date.now()))) {
      await processJob({ db, jobId: doc.id, messagingFor, maxAgeMs: 60 * 60000 });
    }
  },
);
