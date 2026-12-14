import 'log.dart';

const maxNameLength = 120;
const maxStringLength = 1024;
const maxEventProperties = 50;
const maxProfileProperties = 256;
const maxIdentityLength = 200;
const _maxListItems = 100;
const _maxListItemLength = 512;

bool isValidEventName(String name) =>
    name.isNotEmpty &&
    name.length <= maxNameLength &&
    !name.startsWith(r'$') &&
    !name.contains('.') &&
    !name.contains(':');

/// The user's ID as a string, or null when it cannot be used.
String? parseIdentity(Object? value) {
  if (value is! String && value is! int) return null;
  final identity = value.toString().trim();
  if (identity.isEmpty || identity.length > maxIdentityLength) return null;
  return identity;
}

/// Keeps the properties that are within the limits and drops the rest.
///
/// Lists of strings are allowed on profiles only.
Map<String, Object> cleanProperties(
  Map<String, Object?> input, {
  required int maxCount,
  bool allowLists = false,
}) {
  final result = <String, Object>{};
  for (final MapEntry(:key, :value) in input.entries) {
    final clean = _cleanValue(value, allowLists: allowLists);
    if (!_isValidKey(key) || clean == null) {
      nabdLog('Property "$key" dropped: unsupported name or value.');
    } else if (result.length == maxCount) {
      nabdLog('Property "$key" dropped: more than $maxCount properties.');
    } else {
      result[key] = clean;
    }
  }
  return result;
}

bool _isValidKey(String key) =>
    key.isNotEmpty &&
    key.length <= maxNameLength &&
    !(key.startsWith('__') && key.endsWith('__')); // Reserved by Firestore.

Object? _cleanValue(Object? value, {required bool allowLists}) {
  return switch (value) {
    String s when s.length <= maxStringLength => s,
    num n when n.isFinite => n,
    bool b => b,
    DateTime d => d.toUtc(),
    List<Object?> l
        when allowLists &&
            l.length <= _maxListItems &&
            l.every((e) => e is String && e.length <= _maxListItemLength) =>
      List<String>.from(l),
    _ => null,
  };
}
