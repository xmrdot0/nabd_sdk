/// Decides who a campaign is for, on the device. The same rule is shown in the
/// dashboard, so a rule is plain data: `{match, conditions: [{field, op, value}]}`.
library;

/// What a rule can ask about. Returns null for anything unknown.
typedef NabdLookup = Object? Function(String field);

const _ops = {
  'eq',
  'neq',
  'gt',
  'gte',
  'lt',
  'lte',
  'contains',
  'notContains',
  'in',
  'exists',
  'notExists',
};

/// True when [rule] is empty, or when its conditions hold.
///
/// Anything that does not look right makes the rule not match, so a broken
/// campaign is never shown to everyone by mistake.
bool ruleMatches(Object? rule, NabdLookup lookup) {
  if (rule == null) return true;
  if (rule is! Map) return false;
  final conditions = rule['conditions'];
  if (conditions == null) return true;
  if (conditions is! List) return false;
  if (conditions.isEmpty) return true;

  final results = conditions.map((c) => _conditionMatches(c, lookup));
  return rule['match'] == 'any'
      ? results.any((r) => r)
      : results.every((r) => r);
}

bool _conditionMatches(Object? condition, NabdLookup lookup) {
  if (condition is! Map) return false;
  final field = condition['field'];
  final op = condition['op'];
  if (field is! String || op is! String || !_ops.contains(op)) return false;

  final actual = lookup(field);
  final expected = condition['value'];

  switch (op) {
    case 'exists':
      return actual != null;
    case 'notExists':
      return actual == null;
    case 'eq':
      return _equal(actual, expected);
    case 'neq':
      return !_equal(actual, expected);
    case 'in':
      return expected is List && expected.any((e) => _equal(actual, e));
    case 'contains':
      return _contains(actual, expected);
    case 'notContains':
      return !_contains(actual, expected);
    default:
      final a = _number(actual);
      final b = _number(expected);
      if (a == null || b == null) return false;
      return switch (op) {
        'gt' => a > b,
        'gte' => a >= b,
        'lt' => a < b,
        _ => a <= b,
      };
  }
}

bool _equal(Object? a, Object? b) {
  if (a == null || b == null) return a == b;
  final x = _number(a);
  final y = _number(b);
  if (a is num && y != null || b is num && x != null) return x == y;
  return a.toString() == b.toString();
}

bool _contains(Object? actual, Object? expected) {
  if (actual is List) return actual.any((e) => _equal(e, expected));
  if (actual is String && expected != null) return actual.contains('$expected');
  return false;
}

num? _number(Object? value) =>
    value is num ? value : (value is String ? num.tryParse(value) : null);
