// Made-up data for showing Nabd: 30 days of shoppers in a project of its own,
// ACC-DEMO, with campaigns ready for the demo shop in ../../example.
//
//   node seed.js --emulator        write to the local emulator
//   node seed.js --live            write to nabd-phase0 (your firebase login)
//   node seed.js --live --empty    delete all data, but keep the project in the
//                                  dashboard, to add things by hand
//   node seed.js --live --remove   delete everything in ACC-DEMO, the project
//                                  too
//
// Running it again replaces the same records; it does not add copies.
'use strict';
const { execSync } = require('node:child_process');

const ACCOUNT = 'ACC-DEMO';
const DAY = 86400000;

const mode = process.argv.includes('--live') ? 'live'
  : process.argv.includes('--emulator') ? 'emulator' : null;
const remove = process.argv.includes('--remove');
const empty = process.argv.includes('--empty');
if (!mode) {
  console.log('Say where to write: --emulator or --live (add --empty or --remove to delete).');
  process.exit(1);
}
const project = mode === 'live' ? 'nabd-phase0' : 'demo-nabd';
const root = `projects/${project}/databases/(default)/documents`;

// ---- Talking to Firestore, with rights the apps don't have

async function connect() {
  if (mode === 'emulator') {
    return async (path, body) => {
      const response = await fetch(`http://127.0.0.1:8089/v1/${path}`, {
        method: 'POST',
        headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      });
      if (!response.ok) throw new Error(`${response.status} ${await response.text()}`);
      return response.json();
    };
  }
  const lib = `${execSync('npm root -g').toString().trim()}/firebase-tools/lib`;
  const { requireAuth } = require(`${lib}/requireAuth`);
  const { Client } = require(`${lib}/apiv2`);
  const auth = require(`${lib}/auth`);
  const options = { project };
  auth.setActiveAccount(options, auth.getGlobalDefaultAccount());
  await requireAuth(options);
  const api = new Client({ urlPrefix: 'https://firestore.googleapis.com', apiVersion: 'v1' });
  return async (path, body) => (await api.post(path, body)).body;
}

function value(v) {
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (Number.isInteger(v)) return { integerValue: String(v) };
  if (typeof v === 'number') return { doubleValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(value) } };
  return { mapValue: { fields: fields(v) } };
}
const fields = (map) => Object.fromEntries(Object.entries(map).map(([k, v]) => [k, value(v)]));

async function commit(post, writes) {
  for (let i = 0; i < writes.length; i += 400) {
    await post(`${root}:commit`, { writes: writes.slice(i, i + 400) });
  }
}

// ---- The made-up shop. The same random numbers every run.

let state = 20261217;
function random() {
  state = (state + 0x6d2b79f5) | 0;
  let t = Math.imul(state ^ (state >>> 15), 1 | state);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const chance = (p) => random() < p;
const pick = (list) => list[Math.floor(random() * list.length)];
const hex = () => Array.from({ length: 32 }, () => Math.floor(random() * 16).toString(16)).join('');

// Keep in step with example/lib/shop.dart.
const PRODUCTS = [
  { id: 'coffee', name: 'Coffee beans', price: 45, category: 'Grocery' },
  { id: 'dates', name: 'Dates box', price: 60, category: 'Grocery' },
  { id: 'headphones', name: 'Headphones', price: 220, category: 'Electronics' },
  { id: 'watch', name: 'Smart watch', price: 540, category: 'Electronics' },
  { id: 'shirt', name: 'Cotton shirt', price: 85, category: 'Fashion' },
  { id: 'shoes', name: 'Running shoes', price: 310, category: 'Fashion' },
];
const PHONES = [
  { os: 'iOS', osv: '26.4', model: 'iPhone18,3', brand: 'Apple' },
  { os: 'iOS', osv: '18.6', model: 'iPhone16,1', brand: 'Apple' },
  { os: 'android', osv: '15', model: 'SM-S921B', brand: 'samsung' },
  { os: 'android', osv: '14', model: 'Pixel 8', brand: 'Google' },
];
const NAMES = ['Lina', 'Khalid', 'Noura', 'Faisal', 'Reem', 'Yousef', 'Hala', 'Majed',
  'Dana', 'Tariq', 'Maha', 'Sami', 'Rana', 'Ziad', 'Joud', 'Nasser'];
const CITIES = ['Riyadh', 'Jeddah', 'Dammam', 'Makkah'];

const now = Date.now();
const writes = [];
const put = (path, data) => writes.push({ update: { name: `${root}/${path}`, fields: fields(data) } });
const counts = { events: 0, visitors: 0, signedUp: 0 };
const funnel = { 'App Launched': new Set(), 'Product Viewed': new Set(), 'Added to Cart': new Set(), Charged: new Set() };

/** A moment [daysAgo] days back, between 05:00 and 20:00 UTC, never later than now. */
function moment(daysAgo) {
  const midnight = Math.floor((now - daysAgo * DAY) / DAY) * DAY;
  const at = midnight + (5 + random() * 15) * 3600000;
  // Drawn every time: the IDs after this must not depend on the time of day.
  const earlier = random() * 3600000;
  return at < now - 60000 ? at : now - 60000 - earlier;
}

function visitor(i, fixed) {
  const anonId = `a-${hex()}`;
  const deviceId = `d-${hex()}`;
  const phone = pick(PHONES);
  const device = { id: deviceId, ...phone, physical: true, lang: chance(0.6) ? 'ar-SA' : 'en-US', tz: '+03', tzOffset: 180 };
  const app = { v: chance(0.7) ? '1.1.0' : '1.0.0', build: '1', id: 'io.nabd.example' };
  const firstAgo = fixed ? 20 : Math.floor(29 * random() ** 1.2);
  const signsUp = fixed || chance(0.6);
  const identity = fixed ? fixed.identity : `demo-${String(i).padStart(3, '0')}`;
  const properties = fixed ? fixed.properties
    : { Name: pick(NAMES), Plan: chance(0.3) ? 'gold' : 'free', City: pick(CITIES) };
  const key = `u_${ACCOUNT}:${identity}`;

  const days = [firstAgo];
  for (let k = 1; k <= firstAgo; k++) {
    if (chance(0.55 / Math.sqrt(k))) days.push(firstAgo - k);
  }

  let signedIn = false;
  let anonSeen = 0;
  let userSeen = 0;
  const signUpVisit = days.length > 1 && chance(0.4) ? 1 : 0;

  days.forEach((daysAgo, visit) => {
    let at = moment(daysAgo);
    const session = hex();
    const event = (name, props = {}, extra = {}) => {
      at += 3000 + Math.floor(random() * 40000);
      at = Math.min(at, now - 1000);
      const ts = new Date(at);
      const profileId = signedIn ? key : anonId;
      put(`events/${hex()}`, {
        accountId: ACCOUNT,
        type: extra.login ? 'login' : 'event',
        ...(extra.login ? {} : { name }),
        ts,
        receivedAt: ts,
        expireAt: new Date(at + 90 * DAY),
        anonId,
        ...(signedIn ? { identity } : {}),
        profileId,
        props,
        ...(extra.items ? { items: extra.items } : {}),
        device,
        app,
        session,
        sdk: { name: 'flutter', v: '0.2.1' },
      });
      counts.events++;
      funnel[name]?.add(i);
      if (signedIn) userSeen = at; else anonSeen = at;
    };

    event('App Launched');
    if (signsUp && !signedIn && visit >= signUpVisit) {
      signedIn = true;
      event('login', properties, { login: true });
    }
    event('Screen Viewed', { 'Screen Name': 'Home' });
    if (daysAgo <= 9 && chance(0.6)) {
      event('Notification Viewed', { campaignId: 'demo-banner', campaignName: 'Weekend offer', channel: 'display' });
      if (chance(0.3)) event('Notification Clicked', { campaignId: 'demo-banner', campaignName: 'Weekend offer', channel: 'display' });
    }
    if (daysAgo <= 9 && chance(0.25)) {
      event('Notification Viewed', { campaignId: 'demo-inbox', campaignName: 'Welcome', channel: 'inbox' });
      if (chance(0.4)) event('Notification Clicked', { campaignId: 'demo-inbox', campaignName: 'Welcome', channel: 'inbox' });
    }
    if (!chance(0.55)) return;

    const cart = [];
    const looks = 1 + Math.floor(random() * 3);
    for (let n = 0; n < looks; n++) {
      const product = pick(PRODUCTS);
      event('Screen Viewed', { 'Screen Name': 'Product' });
      event('Product Viewed', { ...product });
      if (chance(0.15)) {
        event('Added to Cart', { ...product });
        cart.push(product);
      }
    }
    if (!cart.length || !chance(0.45)) return;
    event('Screen Viewed', { 'Screen Name': 'Cart' });
    event('Charged', { Amount: cart.reduce((sum, p) => sum + p.price, 0), Currency: 'SAR' },
      { items: cart.map((p) => ({ name: p.name, price: p.price })) });
  });

  const devices = (seen) => ({ [deviceId]: { ...device, app, lastSeen: new Date(seen) } });
  counts.visitors++;
  if (anonSeen) {
    put(`profiles/${anonId}`, { accountId: ACCOUNT, devices: devices(anonSeen), lastSeen: new Date(anonSeen) });
  }
  if (!signedIn) return;
  counts.signedUp++;
  const link = { accountId: ACCOUNT, identity };
  put(`profiles/${key}`, { ...link, anonIds: [anonId], properties, devices: devices(userSeen), lastSeen: new Date(userSeen) });
  put(`identities/${key}`, { ...link, anonIds: [anonId], updatedAt: new Date(userSeen) });
  put(`anon/${anonId}`, { ...link, profileId: key, linkedAt: new Date(userSeen) });
}

function published() {
  const created = new Date(now - 10 * DAY);
  const campaign = (id, data) => put(`campaigns/${id}`, {
    accountId: ACCOUNT, maxViews: 0, priority: 0, createdAt: created, updatedAt: created, ...data,
  });
  // A draft, to publish on camera.
  campaign('demo-thankyou', {
    name: 'Thank you after an order', type: 'inapp', status: 'draft', trigger: { event: 'Charged' },
    content: { title: 'Thank you!', body: 'Your order is on its way.', layout: 'modal', buttons: [{ label: 'Great' }] },
  });
  campaign('demo-banner', {
    name: 'Weekend offer', type: 'display', status: 'live',
    content: { title: 'Weekend offer', body: '20% off coffee beans', buttons: [{ label: 'Shop now', url: '/product/coffee' }] },
  });
  campaign('demo-inbox', {
    name: 'Welcome', type: 'inbox', status: 'live',
    content: { title: 'Welcome to Demo Shop', body: 'Your first order ships free.' },
  });
  put(`config/${ACCOUNT}`, { accountId: ACCOUNT, values: { free_delivery: false }, experiments: {}, updatedAt: created });
  put(`projects/${ACCOUNT}`, { name: 'Demo Shop (sample data)' });
}

async function removeAll(post, { keepProject = false } = {}) {
  const projectDoc = `${root}/projects/${ACCOUNT}`;
  const names = [`${root}/config/${ACCOUNT}`, ...(keepProject ? [] : [projectDoc])];
  for (const collectionId of ['events', 'profiles', 'identities', 'anon', 'campaigns']) {
    const found = await post(`${root}:runQuery`, {
      structuredQuery: {
        from: [{ collectionId }],
        where: { fieldFilter: { field: { fieldPath: 'accountId' }, op: 'EQUAL', value: { stringValue: ACCOUNT } } },
        select: { fields: [{ fieldPath: '__name__' }] },
      },
    });
    names.push(...found.filter((r) => r.document).map((r) => r.document.name));
  }
  await commit(post, names.map((name) => ({ delete: name })));
  console.log(`Deleted ${names.length} documents of ${ACCOUNT} from ${project}.`);
  if (!keepProject) return;
  // Without this record the dashboard would not list an app that has no data.
  await commit(post, [{ update: { name: projectDoc, fields: fields({ name: 'Demo Shop' }) } }]);
}

(async () => {
  const post = await connect();
  if (remove) return removeAll(post);
  if (empty) return removeAll(post, { keepProject: true });

  // The two people the demo app can sign in as, with a history of their own.
  visitor(900, { identity: 'demo-sara', properties: { Name: 'Sara', Plan: 'gold', City: 'Jeddah' } });
  visitor(901, { identity: 'demo-omar', properties: { Name: 'Omar', Plan: 'free', City: 'Riyadh' } });
  for (let i = 1; i <= 110; i++) visitor(i);
  published();

  await commit(post, writes);
  console.log(`Wrote ${writes.length} documents to ${project}, account ${ACCOUNT}.`);
  console.log(`${counts.events} events from ${counts.visitors} visitors, ${counts.signedUp} signed up.`);
  console.log('Visitors who did each step:', Object.entries(funnel).map(([k, v]) => `${k} ${v.size}`).join(' > '));
})().catch((error) => {
  console.error(String(error.message || error).slice(0, 500));
  process.exit(1);
});
