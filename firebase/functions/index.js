'use strict';
// The Cloud Function. Needs the Blaze plan. Without it, run worker.js instead.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { processJob } = require('./lib/push');
const { createMessagingFor } = require('./lib/messaging');

initializeApp();
const db = getFirestore();
const messagingFor = createMessagingFor(db);

exports.sendPush = onDocumentCreated(
  { document: 'pushJobs/{jobId}', region: 'me-central2', timeoutSeconds: 540, memory: '512MiB' },
  (event) => processJob({ db, jobId: event.params.jobId, messagingFor }),
);
