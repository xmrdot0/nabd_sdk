/// The same rule format the SDK evaluates on the device. In the dashboard it
/// is used to count who a segment or campaign would reach.
library;

class RuleCondition {
  const RuleCondition({required this.field, required this.op, this.value});

  factory RuleCondition.fromMap(Map<String, dynamic> map) => RuleCondition(
    field: asString(map['field']) ?? '',
    op: asString(map['op']) ?? 'eq',
    value: map['value'],
  );

  final String field;
  final String op;
  final Object? value;

  Map<String, Object?> toMap() => {
    'field': field,
    'op': op,
    if (!noValueOps.contains(op)) 'value': value,
  };

  static String? asString(Object? v) => v is String ? v : null;
}

const noValueOps = {'exists', 'notExists'};

const ruleOps = [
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
];

class RuleSet {
  const RuleSet({this.matchAny = false, this.conditions = const []});

  factory RuleSet.fromMap(Object? raw) {
    if (raw is! Map) return const RuleSet();
    final conditions = raw['conditions'];
    return RuleSet(
      matchAny: raw['match'] == 'any',
      conditions: [
        if (conditions is List)
          for (final c in conditions)
            if (c is Map)
              RuleCondition.fromMap(c.map((k, v) => MapEntry('$k', v))),
      ],
    );
  }

  final bool matchAny;
  final List<RuleCondition> conditions;

  bool get isEmpty => conditions.isEmpty;

  Map<String, Object?> toMap() => {
    'match': matchAny ? 'any' : 'all',
    'conditions': [for (final c in conditions) c.toMap()],
  };

  /// Same behavior as the SDK: no conditions is everyone, and a condition
  /// that cannot be understood matches nobody.
  bool matches(Object? Function(String field) lookup) {
    if (conditions.isEmpty) return true;
    final results = conditions.map((c) => _matches(c, lookup));
    return matchAny ? results.any((r) => r) : results.every((r) => r);
  }
}

bool _matches(RuleCondition c, Object? Function(String) lookup) {
  if (c.field.isEmpty || !ruleOps.contains(c.op)) return false;
  final actual = lookup(c.field);
  final expected = c.value;
  switch (c.op) {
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
      return switch (c.op) {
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

/// Reads what the user typed: `true`, `12`, `a, b` (for lists) or text.
Object? parseRuleValue(String text, String op) {
  final t = text.trim();
  if (op == 'in') {
    return [
      for (final part in t.split(','))
        if (part.trim().isNotEmpty) _scalar(part.trim()),
    ];
  }
  return _scalar(t);
}

Object _scalar(String t) {
  if (t == 'true') return true;
  if (t == 'false') return false;
  return num.tryParse(t) ?? t;
}

String ruleValueText(Object? value) =>
    value is List ? value.join(', ') : '${value ?? ''}';
