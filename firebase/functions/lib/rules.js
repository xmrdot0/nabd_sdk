'use strict';
// The same rule format the SDK and the dashboard evaluate.
// No rule, or no conditions, is everyone. A condition that cannot be
// understood matches nobody.

const OPS = new Set(['eq', 'neq', 'gt', 'gte', 'lt', 'lte', 'contains',
  'notContains', 'in', 'exists', 'notExists']);

const number = (v) => (typeof v === 'number' ? v
  : typeof v === 'string' && v.trim() !== '' && !Number.isNaN(Number(v)) ? Number(v) : null);

function equal(a, b) {
  if (a == null || b == null) return a == b; // eslint-disable-line eqeqeq
  const x = number(a); const y = number(b);
  if ((typeof a === 'number' && y !== null) || (typeof b === 'number' && x !== null)) return x === y;
  return String(a) === String(b);
}

function contains(actual, expected) {
  if (Array.isArray(actual)) return actual.some((e) => equal(e, expected));
  if (typeof actual === 'string' && expected != null) return actual.includes(String(expected));
  return false;
}

function conditionMatches(c, lookup) {
  if (!c || typeof c !== 'object') return false;
  const { field, op, value } = c;
  if (typeof field !== 'string' || typeof op !== 'string' || !OPS.has(op)) return false;
  const actual = lookup(field);
  switch (op) {
    case 'exists': return actual != null;
    case 'notExists': return actual == null;
    case 'eq': return equal(actual, value);
    case 'neq': return !equal(actual, value);
    case 'in': return Array.isArray(value) && value.some((e) => equal(actual, e));
    case 'contains': return contains(actual, value);
    case 'notContains': return !contains(actual, value);
    default: {
      const a = number(actual); const b = number(value);
      if (a === null || b === null) return false;
      return { gt: a > b, gte: a >= b, lt: a < b, lte: a <= b }[op];
    }
  }
}

function ruleMatches(rule, lookup) {
  if (rule == null) return true;
  if (typeof rule !== 'object' || Array.isArray(rule)) return false;
  const conditions = rule.conditions;
  if (conditions == null) return true;
  if (!Array.isArray(conditions)) return false;
  if (conditions.length === 0) return true;
  const results = conditions.map((c) => conditionMatches(c, lookup));
  return rule.match === 'any' ? results.some(Boolean) : results.every(Boolean);
}

module.exports = { ruleMatches };
