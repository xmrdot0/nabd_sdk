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
 *   --once           Send what is queued now, then exit (for cron jobs).
 *   --max-age <min>  Do not send pushes queued longer ago than this. Default 60.
 */
const { initializeApp, applicationDefault, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const fs = require('node:fs');
const { processJob } = require('./lib/push');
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
 * Sends queued pushes. With [once], returns after the queue is empty.
 * Otherwise keeps listening, and returns a function that stops it.
 */
async function startWorker({ db, messagingFor, maxAgeMs, once = false, log = () => {} }) {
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

  const query = db.collection('pushJobs').where('status', '==', 'queued');

  if (once) {
    const snapshot = await query.get();
    log(`${snapshot.size} queued`);
    for (const doc of snapshot.docs) await handle(doc.id);
    await chain;
    return async () => {};
  }

  let unsubscribe = () => {};
  let stopped = false;
  const listen = () => {
    unsubscribe = query.onSnapshot(
      (snapshot) => {
        for (const change of snapshot.docChanges()) {
          if (change.type === 'added') handle(change.doc.id);
        }
      },
      (error) => {
        if (stopped) return;
        log(`Lost the connection: ${error.message} - retrying in 5 seconds`);
        setTimeout(listen, 5000);
      },
    );
  };
  listen();
  return async () => {
    stopped = true;
    unsubscribe();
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
