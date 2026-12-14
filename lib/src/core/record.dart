/// Matches the `type` field of the `/v1/batch` contract.
enum NabdRecordType { event, login, profile }

/// One thing to send to the backend, independent of which backend it is.
class NabdRecord {
  const NabdRecord({
    required this.id,
    required this.type,
    required this.ts,
    required this.anonId,
    this.identity,
    this.name,
    this.props = const {},
  });

  /// Unique, so that a retried send is not counted twice.
  final String id;
  final NabdRecordType type;
  final DateTime ts;
  final String anonId;
  final String? identity;

  /// Event name. Set only for [NabdRecordType.event].
  final String? name;

  /// Event properties, or profile fields for a login.
  final Map<String, Object> props;
}
