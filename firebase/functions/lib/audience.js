'use strict';
const { ruleMatches } = require('./rules');

const millis = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : 0);

/** What a rule can ask about one user on one of their phones. */
function lookupFor(profile, device) {
  const props = (profile.properties && typeof profile.properties === 'object') ? profile.properties : {};
  const app = (device && device.app && typeof device.app === 'object') ? device.app : {};
  return (field) => {
    switch (field) {
      case 'loggedIn': return profile.identity != null;
      case 'device.os': return device.os;
      case 'device.osVersion': return device.osv;
      case 'device.model': return device.model;
      case 'device.brand': return device.brand;
      case 'device.language': return device.lang;
      case 'device.physical': return device.physical;
      case 'app.version': return app.v;
      case 'app.build': return app.build;
      default:
        return field.startsWith('profile.') ? props[field.slice('profile.'.length)] : undefined;
    }
  };
}

/**
 * The phones to notify. One entry per push token.
 *
 * A phone keeps its token in every profile it has been used with: the
 * anonymous one, and each user who signed in. Only the profile it was used
 * with last counts, so a user who signed out never gets the next user's push.
 */
function collectTargets(profiles, rule) {
  const latest = new Map(); // token -> target
  for (const { id, path, data } of profiles) {
    const devices = data.devices;
    if (!devices || typeof devices !== 'object') continue;
    for (const [deviceId, device] of Object.entries(devices)) {
      if (!device || typeof device !== 'object') continue;
      const token = device.pushToken;
      if (typeof token !== 'string' || token === '') continue;
      const seen = millis(device.lastSeen);
      const known = latest.get(token);
      if (!known || seen > known.seen) {
        latest.set(token, { token, profileId: id, profilePath: path, deviceId, seen, data, device });
      }
    }
  }
  return [...latest.values()].filter((t) => ruleMatches(rule, lookupFor(t.data, t.device)));
}

module.exports = { collectTargets, lookupFor };
