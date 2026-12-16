'use strict';
const { FieldPath, FieldValue } = require('firebase-admin/firestore');
const { collectTargets } = require('./audience');
const { groupFor } = require('./groups');

const MAX_PROFILES = 5000; // Read per job. Raise once campaigns are batched.
const BATCH = 500; // What FCM accepts in one sendEach call.
const IDS_PER_DOC = 500; // Keeps an audience document under Firestore's 1 MB.
const DEAD_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

/** FCM data values must be strings. */
function stringMap(data) {
  const out = {};
  for (const [k, v] of Object.entries(data && typeof data === 'object' ? data : {})) {
    if (typeof v === 'string') out[k] = v;
  }
  return out;
}

function buildMessage(job, jobId, token) {
  const notification = { title: job.title, body: job.body };
  if (typeof job.imageUrl === 'string' && /^https:\/\//.test(job.imageUrl)) {
    notification.imageUrl = job.imageUrl;
  }
  return {
    token,
    notification,
    // nabdCampaignId lets the app report opens against this campaign.
    data: { ...stringMap(job.data), nabdCampaignId: jobId },
    android: { priority: 'high' },
    apns: { payload: { aps: { sound: 'default' } } },
  };
}

/** Who was in which group, so that the dashboard can compare them later. */
async function saveAudience(ref, accountId, targets) {
  const groups = new Map();
  for (const { group, profileId } of targets) {
    if (!groups.has(group)) groups.set(group, new Set());
    groups.get(group).add(profileId);
  }
  for (const [group, set] of groups) {
    const ids = [...set];
    for (let i = 0; i < ids.length; i += IDS_PER_DOC) {
      await ref.collection('audience').doc(`${group}-${i / IDS_PER_DOC}`)
        .set({ accountId, group, ids: ids.slice(i, i + IDS_PER_DOC) });
    }
  }
}

/** Leaves out anything that could contain a key. */
function safeError(error) {
  const text = String((error && error.message) || error || 'unknown error');
  return text.replace(/-----BEGIN[\s\S]*?-----END[^-]*-----/g, '[key]').slice(0, 300);
}

const millis = (time) => (time && typeof time.toMillis === 'function' ? time.toMillis() : null);

/** Whether a job should be sent now. */
function isDue(job, now) {
  if (job.status === 'queued') return true;
  const sendAt = millis(job.sendAt);
  return job.status === 'scheduled' && sendAt !== null && sendAt <= now;
}

/**
 * Sends one push job that is queued, or scheduled and due. A job more than
 * [maxAgeMs] late is not sent: a push that went out days late is worse than one
 * that did not go out. [messagingFor] gives the FCM client of the app's own
 * Firebase project, so tokens made by the app's firebase_messaging work.
 */
async function processJob({ db, jobId, messagingFor, maxAgeMs = null, now = Date.now }) {
  const ref = db.doc(`pushJobs/${jobId}`);

  // Claim it, so that a repeated trigger cannot send twice.
  const claimed = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || !isDue(snap.data(), now())) return null;
    tx.update(ref, { status: 'sending', startedAt: FieldValue.serverTimestamp() });
    return snap.data();
  });
  if (!claimed) return null;

  const result = { targeted: 0, sent: 0, failed: 0, removed: 0 };
  try {
    const job = claimed;
    // Lateness counts from when it should have gone out.
    const due = millis(job.sendAt) ?? millis(job.createdAt);
    if (maxAgeMs !== null && due !== null && now() - due > maxAgeMs) {
      throw new Error(`Expired: it was not sent within ${Math.round(maxAgeMs / 60000)} minutes of its time. Queue it again.`);
    }
    const messaging = await messagingFor(job.accountId);
    if (!messaging) throw new Error('Push is not set up for this app: add its Firebase service account in the dashboard.');

    const snapshot = await db.collection('profiles')
      .where('accountId', '==', job.accountId).limit(MAX_PROFILES).get();
    const profiles = snapshot.docs.map((d) => ({ id: d.id, path: d.ref.path, data: d.data() }));
    const hasB = typeof job.titleB === 'string' && typeof job.bodyB === 'string';
    const holdout = Number.isInteger(job.holdout) ? job.holdout : 0;
    const everyone = collectTargets(profiles, job.where)
      .map((t) => ({ ...t, group: groupFor(jobId, t.profileId, { holdout, hasB }) }));
    // Saved before sending: a crash halfway must not lose who was chosen.
    if (hasB || holdout > 0 || job.goal) await saveAudience(ref, job.accountId, everyone);
    const targets = everyone.filter((t) => t.group !== 'control');
    result.targeted = targets.length;
    if (holdout > 0) result.heldOut = everyone.length - targets.length;
    result.truncated = snapshot.size >= MAX_PROFILES;
    const second = hasB ? { ...job, title: job.titleB, body: job.bodyB } : job;

    for (let i = 0; i < targets.length; i += BATCH) {
      const chunk = targets.slice(i, i + BATCH);
      const response = await messaging.sendEach(
        chunk.map((t) => buildMessage(t.group === 'b' ? second : job, jobId, t.token)));
      for (const [n, r] of response.responses.entries()) {
        if (r.success) { result.sent++; continue; }
        result.failed++;
        if (r.error && DEAD_TOKEN_CODES.has(r.error.code)) {
          const t = chunk[n];
          await db.doc(t.profilePath).update(new FieldPath('devices', t.deviceId, 'pushToken'), FieldValue.delete());
          result.removed++;
        }
      }
    }
    await ref.update({ status: 'done', result, finishedAt: FieldValue.serverTimestamp() });
  } catch (error) {
    await ref.update({
      status: 'failed', result, error: safeError(error), finishedAt: FieldValue.serverTimestamp(),
    });
  }
  return result;
}

module.exports = { processJob, isDue, buildMessage, safeError, MAX_PROFILES };
