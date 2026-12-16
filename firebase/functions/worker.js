#!/usr/bin/env node
'use strict';
/**
 * Sends the pushes queued in the dashboard, from your own computer. For when
 * the Cloud Function is not deployed (it needs the Blaze plan). Same code, no
 * cost. Pushes go out only while this is running.
 *
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/nabd-key.json node worker.js
 *
 * Options:
 *   --key <file>     Service account key of the Nabd Firebase project.
 *   --once           Send what is due now, then exit (for cron jobs).
 *   --max-age <min>  Do not send pushes more than this late. Default 60.
 */
const { initializeApp, applicationDefault, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const fs = require('node:fs');
const { processJob, isDue } = require('./lib/push');
const { createMessagingFor } = require('./lib/messaging');

function parseArgs(argv) {
  const opts = { once: false, maxAgeMin: 60, key: process.env.GOOGLE_APPLICATION_CREDENTIALS || null };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--once') opts.once = true;
    else if (argv[i] === '--key') opts.key = argv[++i];
    else if (argv[i] === '--max-age') opts.maxAgeMin = Number(argv[++i]);
    else throw new Error(`Unknown option ${argv[i]}`);
  }
  if (!Number.isFinite(opts.maxAgeMin) || opts.maxAgeMin <= 0) throw new Error('--max-age must be a number of minutes.');
  return opts;
}

const log = (...a) => console.log(new Date().toISOString(), ...a);

function connect(opts) {
  if (process.env.FIRESTORE_EMULATOR_HOST) {
    initializeApp({ projectId: process.env.GCLOUD_PROJECT || 'demo-nabd' });
  } else if (opts.key) {
    initializeApp({ credential: cert(JSON.parse(fs.readFileSync(opts.key, 'utf8'))) });
  } else {
    initializeApp({ credential: applicationDefault() });
  }
  return getFirestore();
}

/**
 * Sends queued pushes, and scheduled ones when their time comes. With [once],
 * returns after sending what is due. Otherwise keeps listening, checks the
 * schedule every [tickMs], and returns a function that stops it.
 */
async function startWorker({ db, messagingFor, maxAgeMs, once = false, log = () => {}, tickMs = 10000 }) {
  // One at a time, in the order they arrive.
  let chain = Promise.resolve();
  const seen = new Set();
  const handle = (id) => {
    if (seen.has(id)) return chain;
    seen.add(id);
    chain = chain.then(async () => {
      const result = await processJob({ db, jobId: id, messagingFor, maxAgeMs }).catch((e) => {
        log(`job ${id} crashed: ${e.message}`);
        return null;
      });
      if (!result) return log(`job ${id}: skipped (already handled)`);
      const saved = (await db.doc(`pushJobs/${id}`).get()).data() || {};
      if (saved.status === 'failed') log(`job ${id} FAILED: ${saved.error}`);
      else log(`job ${id}: targeted ${result.targeted}, sent ${result.sent}, failed ${result.failed}, dead tokens removed ${result.removed}`);
    });
    return chain;
  };

  const jobs = (status) => db.collection('pushJobs').where('status', '==', status);

  if (once) {
    const [queued, scheduled] = await Promise.all([jobs('queued').get(), jobs('scheduled').get()]);
    const due = scheduled.docs.filter((d) => isDue(d.data(), Date.now()));
    log(`${queued.size} queued, ${due.length} of ${scheduled.size} scheduled are due`);
    for (const doc of [...queued.docs, ...due]) await handle(doc.id);
    await chain;
    return async () => {};
  }

  let stopped = false;
  const unsubscribes = new Map();
  const listen = (status, onChange) => {
    unsubscribes.set(status, jobs(status).onSnapshot(
      (snapshot) => snapshot.docChanges().forEach(onChange),
      (error) => {
        if (stopped) return;
        log(`Lost the connection: ${error.message} - retrying in 5 seconds`);
        setTimeout(() => listen(status, onChange), 5000);
      },
    ));
  };

  // Scheduled jobs that are waiting. A cancelled one drops out of the query.
  const waiting = new Map();
  const sendDue = () => {
    for (const [id, job] of waiting) {
      if (!isDue(job, Date.now())) continue;
      waiting.delete(id);
      handle(id);
    }
  };
  listen('queued', (change) => {
    if (change.type === 'added') handle(change.doc.id);
  });
  listen('scheduled', (change) => {
    const { id } = change.doc;
    if (change.type === 'removed') return waiting.delete(id);
    const job = change.doc.data();
    waiting.set(id, job);
    if (!isDue(job, Date.now()) && job.sendAt) log(`job ${id}: scheduled for ${job.sendAt.toDate().toISOString()}`);
    sendDue();
  });
  const timer = setInterval(sendDue, tickMs);

  return async () => {
    stopped = true;
    clearInterval(timer);
    for (const unsubscribe of unsubscribes.values()) unsubscribe();
    await chain;
  };
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const db = connect(opts);
  const stop = await startWorker({
    db,
    messagingFor: createMessagingFor(db),
    maxAgeMs: opts.maxAgeMin * 60000,
    once: opts.once,
    log,
  });
  if (opts.once) return;
  log('Waiting for pushes. Press Ctrl+C to stop.');
  process.on('SIGINT', async () => {
    log('Stopping after the current push.');
    await stop();
    process.exit(0);
  });
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
}

module.exports = { parseArgs, startWorker };
