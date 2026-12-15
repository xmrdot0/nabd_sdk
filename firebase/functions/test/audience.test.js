'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Timestamp } = require('firebase-admin/firestore');
const { ruleMatches } = require('../lib/rules');
const { collectTargets } = require('../lib/audience');

const at = (ms) => Timestamp.fromMillis(ms);
const profile = (id, data) => ({ id, path: `profiles/${id}`, data });
const one = (field, op, value) => ({ conditions: [{ field, op, value }] });

test('rules behave like the SDK and the dashboard', () => {
  const lookup = (f) => ({ 'profile.Plan': 'free', 'profile.N': 12, 'profile.Tags': ['vip'] })[f];
  assert.ok(ruleMatches(null, lookup));
  assert.ok(ruleMatches({}, lookup));
  assert.ok(ruleMatches(one('profile.Plan', 'eq', 'free'), lookup));
  assert.ok(ruleMatches(one('profile.N', 'gt', 10), lookup));
  assert.ok(ruleMatches(one('profile.N', 'eq', '12'), lookup));
  assert.ok(ruleMatches(one('profile.Tags', 'contains', 'vip'), lookup));
  assert.ok(ruleMatches(one('profile.Plan', 'in', ['pro', 'free']), lookup));
  assert.ok(ruleMatches(one('profile.X', 'notExists'), lookup));
  assert.ok(!ruleMatches(one('profile.Plan', 'bogus', 1), lookup));
  assert.ok(!ruleMatches('x', lookup));
  assert.ok(!ruleMatches({ conditions: 'x' }, lookup));
  assert.ok(!ruleMatches({ conditions: [{ op: 'eq' }] }, lookup));
  assert.ok(ruleMatches({ match: 'any', conditions: [
    { field: 'profile.Plan', op: 'eq', value: 'pro' }, { field: 'profile.N', op: 'gte', value: 12 }] }, lookup));
});

test('one entry per token, from the profile the phone was used with last', () => {
  const targets = collectTargets([
    profile('a-1', { devices: { d1: { pushToken: 'T', lastSeen: at(1000) } } }),
    profile('u_ann', { identity: 'ann', devices: { d1: { pushToken: 'T', lastSeen: at(2000) } } }),
    // Ann signed out, so the phone was last used with the new anonymous profile.
    profile('a-2', { devices: { d1: { pushToken: 'T', lastSeen: at(3000) } } }),
    profile('u_bo', { identity: 'bo', devices: { d2: { pushToken: 'U', lastSeen: at(500) } } }),
  ], null);

  assert.deepStrictEqual(
    targets.map((t) => [t.token, t.profileId]).sort(),
    [['T', 'a-2'], ['U', 'u_bo']],
  );
});

test('a signed-out user is not reached by a push meant for them', () => {
  const profiles = [
    profile('u_ann', { identity: 'ann', properties: { Plan: 'pro' },
      devices: { d1: { pushToken: 'T', lastSeen: at(2000) } } }),
    profile('a-2', { devices: { d1: { pushToken: 'T', lastSeen: at(3000) } } }),
  ];
  assert.strictEqual(collectTargets(profiles, one('profile.Plan', 'eq', 'pro')).length, 0);
  assert.strictEqual(collectTargets(profiles, one('loggedIn', 'eq', false)).length, 1);
});

test('rules can use the phone and the app', () => {
  const profiles = [profile('u_x', { identity: 'x', devices: {
    a: { pushToken: 'A', os: 'android', model: 'Pixel', lastSeen: at(1), app: { v: '2.0.0' } },
    b: { pushToken: 'B', os: 'iOS', lastSeen: at(1), app: { v: '1.0.0' } },
  } })];
  assert.deepStrictEqual(collectTargets(profiles, one('device.os', 'eq', 'iOS')).map((t) => t.token), ['B']);
  assert.deepStrictEqual(collectTargets(profiles, one('app.version', 'eq', '2.0.0')).map((t) => t.token), ['A']);
});

test('bad data is skipped, not fatal', () => {
  const profiles = [
    profile('1', {}),
    profile('2', { devices: 'x' }),
    profile('3', { devices: { d: 'x', e: { pushToken: 5 }, f: { pushToken: '' }, g: null } }),
    profile('4', { devices: { d: { pushToken: 'OK' } } }),
  ];
  assert.deepStrictEqual(collectTargets(profiles, null).map((t) => t.token), ['OK']);
});
