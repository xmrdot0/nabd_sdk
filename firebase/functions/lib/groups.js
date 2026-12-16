'use strict';
const { createHash } = require('node:crypto');

/**
 * Which group of a push test a user is in: 'control' (gets nothing), 'a' or
 * 'b'. Worked out from the user, so their phones all land in the same group,
 * and each push splits the users differently.
 */
function groupFor(jobId, profileId, { holdout = 0, hasB = false } = {}) {
  const hash = createHash('sha256').update(`${jobId}\n${profileId}`).digest();
  if (hash.readUInt32BE(0) % 100 < holdout) return 'control';
  return hasB && hash[4] % 2 === 1 ? 'b' : 'a';
}

module.exports = { groupFor };
