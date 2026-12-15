'use strict';
// Needs the Firestore emulator: firebase emulators:exec --only firestore "npm test"
const test = require('node:test');
const assert = require('node:assert');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { parseArgs, startWorker } = require('../worker');

const skip = process.env.FIRESTORE_EMULATOR_HOST ? false : 'needs the Firestore emulator';
let db;
test.before(() => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) return;
  if (getApps().length === 0) initializeApp({ projectId: 'demo-nabd' });
  db = getFirestore();
});

let n = 0;
async function queue({ profiles = 1, createdAt = Timestamp.now() } = {}) {
  const account = `W-${Date.now()}-${n++}`;
  for (let i = 0; i < profiles; i++) {
    await db.doc(`profiles/${account}-${i}`).set({
      accountId: account, devices: { d: { pushToken: `${account}-T${i}`, lastSeen: Timestamp.now() } },
    });
  }
  const id = `job-${account}`;
  await db.doc(`pushJobs/${id}`).set({ accountId: account, title: 'Hi', body: 'There', status: 'queued', createdAt });
  return id;
}

const fake = () => {
  const sent = [];
  return { sent, messagingFor: async () => ({ async sendEach(m) { sent.push(...m); return { responses: m.map(() => ({ success: true })) }; } }) };
};
const status = async (id) => (await db.doc(`pushJobs/${id}`).get()).data();
async function until(check, ms = 8000) {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (await check()) return true; await new Promise((r) => setTimeout(r, 100)); }
  return false;
}

test('--once sends what is queued and returns', { skip }, async () => {
  const id = await queue({ profiles: 3 });
  const { sent, messagingFor } = fake();
  await startWorker({ db, messagingFor, maxAgeMs: 60000, once: true });
  assert.strictEqual(sent.length, 3);
  assert.strictEqual((await status(id)).status, 'done');
});

test('listening: sends a push queued while it runs, and stops', { skip }, async () => {
  const { sent, messagingFor } = fake();
  const stop = await startWorker({ db, messagingFor, maxAgeMs: 60000 });
  const id = await queue({ profiles: 2 });
  assert.ok(await until(async () => (await status(id)).status === 'done'), 'not sent in time');
  assert.strictEqual(sent.filter((m) => m.token.startsWith(id.replace('job-', ''))).length, 2);
  await stop();
});

test('a push queued long ago is not sent', { skip }, async () => {
  const id = await queue({ createdAt: Timestamp.fromMillis(Date.now() - 3 * 3600 * 1000) });
  const { sent, messagingFor } = fake();
  await startWorker({ db, messagingFor, maxAgeMs: 60 * 60000, once: true });
  const saved = await status(id);
  assert.strictEqual(saved.status, 'failed');
  assert.match(saved.error, /Expired/);
  assert.ok(!sent.some((m) => m.token.startsWith(id.replace('job-', ''))));
});

test('two workers never send the same push twice', { skip }, async () => {
  const id = await queue({ profiles: 4 });
  const a = fake(); const b = fake();
  await Promise.all([
    startWorker({ db, messagingFor: a.messagingFor, maxAgeMs: 60000, once: true }),
    startWorker({ db, messagingFor: b.messagingFor, maxAgeMs: 60000, once: true }),
  ]);
  const mine = (x) => x.sent.filter((m) => m.token.startsWith(id.replace('job-', ''))).length;
  assert.strictEqual(mine(a) + mine(b), 4);
});

test('options', () => {
  assert.deepStrictEqual(parseArgs(['--once', '--max-age', '5', '--key', 'k.json']),
    { once: true, maxAgeMin: 5, key: 'k.json' });
  assert.throws(() => parseArgs(['--nope']), /Unknown option/);
  assert.throws(() => parseArgs(['--max-age', 'x']), /number of minutes/);
});
