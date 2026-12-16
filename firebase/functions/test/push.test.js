'use strict';
// Needs the Firestore emulator: firebase emulators:exec --only firestore "npm test"
const test = require('node:test');
const assert = require('node:assert');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { processJob, buildMessage, safeError } = require('../lib/push');
const { groupFor } = require('../lib/groups');

const emulator = process.env.FIRESTORE_EMULATOR_HOST;
const skip = emulator ? false : 'needs the Firestore emulator';
let db;
test.before(() => {
  if (!emulator) return;
  initializeApp({ projectId: 'demo-nabd' });
  db = getFirestore();
});

let counter = 0;
async function setup({ job = {}, profiles = {} } = {}) {
  const account = `ACC-${Date.now()}-${counter++}`;
  for (const [id, data] of Object.entries(profiles)) {
    await db.doc(`profiles/${account}-${id}`).set({ accountId: account, ...data });
  }
  const jobId = `job-${account}`;
  await db.doc(`pushJobs/${jobId}`).set({
    accountId: account, title: 'Hi', body: 'There', status: 'queued', ...job,
  });
  return { account, jobId };
}

function fakeMessaging({ failWith = {} } = {}) {
  const sent = [];
  return {
    sent,
    async sendEach(messages) {
      sent.push(...messages);
      return { responses: messages.map((m) => (failWith[m.token]
        ? { success: false, error: { code: failWith[m.token] } }
        : { success: true, messageId: 'm' })) };
    },
  };
}

const device = (token, ms, extra = {}) => ({ pushToken: token, lastSeen: Timestamp.fromMillis(ms), ...extra });

test('sends to every phone with a token, once, and reports it', { skip }, async () => {
  const { jobId } = await setup({ profiles: {
    a: { devices: { d1: device('T1', 1) } },
    b: { identity: 'b', devices: { d2: device('T2', 1) } },
    c: { devices: { d3: { os: 'android' } } }, // no token
  }, job: { data: { url: '/offers', n: 5 } } });
  const messaging = fakeMessaging();
  const result = await processJob({ db, jobId, messagingFor: async () => messaging });

  assert.deepStrictEqual(result, { targeted: 2, sent: 2, failed: 0, removed: 0, truncated: false });
  assert.deepStrictEqual(messaging.sent.map((m) => m.token).sort(), ['T1', 'T2']);
  const m = messaging.sent[0];
  assert.strictEqual(m.notification.title, 'Hi');
  assert.deepStrictEqual(m.data, { url: '/offers', nabdCampaignId: jobId }); // n was not a string
  const saved = (await db.doc(`pushJobs/${jobId}`).get()).data();
  assert.strictEqual(saved.status, 'done');
  assert.strictEqual(saved.result.sent, 2);

  // A repeated trigger sends nothing.
  assert.strictEqual(await processJob({ db, jobId, messagingFor: async () => messaging }), null);
  assert.strictEqual(messaging.sent.length, 2);
});

test('only the audience of the rule', { skip }, async () => {
  const { jobId } = await setup({ profiles: {
    a: { properties: { Plan: 'pro' }, devices: { d1: device('PRO', 1) } },
    b: { properties: { Plan: 'free' }, devices: { d2: device('FREE', 1) } },
  }, job: { where: { match: 'all', conditions: [{ field: 'profile.Plan', op: 'eq', value: 'pro' }] } } });
  const messaging = fakeMessaging();
  await processJob({ db, jobId, messagingFor: async () => messaging });
  assert.deepStrictEqual(messaging.sent.map((m) => m.token), ['PRO']);
});

test('never sends to another app\'s users', { skip }, async () => {
  const mine = await setup({ profiles: { a: { devices: { d: device('MINE', 1) } } } });
  await db.doc('profiles/other').set({ accountId: 'OTHER', devices: { d: device('THEIRS', 1) } });
  const messaging = fakeMessaging();
  await processJob({ db, jobId: mine.jobId, messagingFor: async () => messaging });
  assert.deepStrictEqual(messaging.sent.map((m) => m.token), ['MINE']);
});

test('tokens FCM says are dead are removed from the profile', { skip }, async () => {
  const { account, jobId } = await setup({ profiles: {
    a: { devices: { d1: device('DEAD', 1, { os: 'iOS' }), d2: device('FINE', 1) } },
  } });
  const messaging = fakeMessaging({ failWith: { DEAD: 'messaging/registration-token-not-registered' } });
  const result = await processJob({ db, jobId, messagingFor: async () => messaging });

  assert.strictEqual(result.sent, 1);
  assert.strictEqual(result.failed, 1);
  assert.strictEqual(result.removed, 1);
  const profile = (await db.doc(`profiles/${account}-a`).get()).data();
  assert.strictEqual(profile.devices.d1.pushToken, undefined);
  assert.strictEqual(profile.devices.d1.os, 'iOS'); // The rest of the device stays.
  assert.strictEqual(profile.devices.d2.pushToken, 'FINE');
});

test('other failures keep the token', { skip }, async () => {
  const { account, jobId } = await setup({ profiles: { a: { devices: { d: device('T', 1) } } } });
  const messaging = fakeMessaging({ failWith: { T: 'messaging/internal-error' } });
  const result = await processJob({ db, jobId, messagingFor: async () => messaging });
  assert.strictEqual(result.failed, 1);
  assert.strictEqual(result.removed, 0);
  assert.strictEqual((await db.doc(`profiles/${account}-a`).get()).data().devices.d.pushToken, 'T');
});

test('no credentials: the job fails with a clear reason', { skip }, async () => {
  const { jobId } = await setup({ profiles: { a: { devices: { d: device('T', 1) } } } });
  await processJob({ db, jobId, messagingFor: async () => null });
  const saved = (await db.doc(`pushJobs/${jobId}`).get()).data();
  assert.strictEqual(saved.status, 'failed');
  assert.match(saved.error, /service account/);
});

test('more than 500 phones are sent in batches', { skip }, async () => {
  const profiles = {};
  for (let i = 0; i < 520; i++) profiles[`p${i}`] = { devices: { d: device(`T${i}`, 1) } };
  const { jobId } = await setup({ profiles });
  const batches = [];
  const messaging = { async sendEach(m) { batches.push(m.length); return { responses: m.map(() => ({ success: true })) }; } };
  const result = await processJob({ db, jobId, messagingFor: async () => messaging });
  assert.deepStrictEqual(batches, [500, 20]);
  assert.strictEqual(result.sent, 520);
});

test('a job that is not queued is left alone', { skip }, async () => {
  const { jobId } = await setup({ job: { status: 'done' } });
  const messaging = fakeMessaging();
  assert.strictEqual(await processJob({ db, jobId, messagingFor: async () => messaging }), null);
});

test('messages only carry https images and string data', () => {
  const m = buildMessage({ title: 't', body: 'b', imageUrl: 'http://x.com/a.png', data: { a: '1', b: 2 } }, 'j', 'T');
  assert.strictEqual(m.notification.imageUrl, undefined);
  assert.deepStrictEqual(m.data, { a: '1', nabdCampaignId: 'j' });
  assert.strictEqual(buildMessage({ title: 't', body: 'b', imageUrl: 'https://x.com/a.png' }, 'j', 'T').notification.imageUrl, 'https://x.com/a.png');
});

test('errors never contain a key', () => {
  const text = safeError(new Error('bad -----BEGIN PRIVATE KEY-----\nMIIabc\n-----END PRIVATE KEY----- here'));
  assert.ok(!text.includes('MIIabc'));
});

test('groups: stable per user, and close to the shares asked for', () => {
  const count = { control: 0, a: 0, b: 0 };
  for (let i = 0; i < 4000; i++) {
    const options = { holdout: 20, hasB: true };
    const group = groupFor('job-1', `u_${i}`, options);
    assert.strictEqual(groupFor('job-1', `u_${i}`, options), group);
    count[group]++;
  }
  assert.ok(count.control > 700 && count.control < 900, `control ${count.control}`);
  assert.ok(count.a > 1450 && count.a < 1750, `a ${count.a}`);
  assert.ok(count.b > 1450 && count.b < 1750, `b ${count.b}`);
  assert.strictEqual(groupFor('job-1', 'u_1'), 'a');
});

const audienceOf = async (jobId) => {
  const groups = {};
  for (const doc of (await db.collection(`pushJobs/${jobId}/audience`).get()).docs) {
    (groups[doc.get('group')] ||= []).push(...doc.get('ids'));
  }
  return groups;
};

test('a test sends each group its own message, and none to control', { skip }, async () => {
  const profiles = {};
  for (let i = 0; i < 60; i++) profiles[`p${i}`] = { devices: { d: device(`TOK${i}`, 1) } };
  const { account, jobId } = await setup({
    profiles, job: { titleB: 'Yo', bodyB: 'Again', holdout: 30, goal: 'Buy', goalHours: 24 },
  });
  const messaging = fakeMessaging();
  const result = await processJob({ db, jobId, messagingFor: async () => messaging });
  const groups = await audienceOf(jobId);

  assert.ok(groups.control.length > 0 && groups.a.length > 0 && groups.b.length > 0);
  assert.strictEqual(groups.control.length + groups.a.length + groups.b.length, 60);
  assert.strictEqual(result.heldOut, groups.control.length);
  assert.strictEqual(result.targeted, groups.a.length + groups.b.length);
  assert.strictEqual(messaging.sent.length, result.targeted);

  const tokenOf = (id) => `TOK${id.slice(`${account}-p`.length)}`;
  const titles = new Map(messaging.sent.map((m) => [m.token, m.notification.title]));
  for (const id of groups.a) assert.strictEqual(titles.get(tokenOf(id)), 'Hi');
  for (const id of groups.b) assert.strictEqual(titles.get(tokenOf(id)), 'Yo');
  for (const id of groups.control) assert.strictEqual(titles.has(tokenOf(id)), false);
});

test('a plain push records no audience', { skip }, async () => {
  const { jobId } = await setup({ profiles: { a: { devices: { d: device('PLAIN', 1) } } } });
  await processJob({ db, jobId, messagingFor: async () => fakeMessaging() });
  assert.deepStrictEqual(await audienceOf(jobId), {});
});
