import 'device_info.dart';

/// Matches the `type` field of the `/v1/batch` contract.
enum NabdRecordType { event, login, profile }

/// A change to one profile property that cannot be a plain "set".
enum NabdProfileOpKind {
  remove,
  replaceList,
  addToList,
  removeFromList,
  increment,
}

class NabdProfileOp {
  const NabdProfileOp(this.kind, this.key, [this.value]);

  final NabdProfileOpKind kind;
  final String key;

  /// A `List<String>` for the list operations, a `num` for [increment].
  final Object? value;
}

/// One thing to send to the backend, independent of which backend it is.
class NabdRecord {
  const NabdRecord({
    required this.id,
    required this.type,
    required this.ts,
    required this.anonId,
    required this.deviceId,
    required this.device,
    this.identity,
    this.name,
    this.props = const {},
    this.profileOps = const [],
    this.items,
    this.session,
    this.location,
    this.pushToken,
  });

  /// Unique, so that a retried send is not counted twice.
  final String id;
  final NabdRecordType type;
  final DateTime ts;
  final String anonId;

  /// Random, made on first launch and kept until the app is uninstalled. Unlike
  /// [anonId] it survives logout, so one phone stays one device.
  final String deviceId;
  final NabdDeviceInfo device;
  final String? identity;

  /// Event name. Set only for [NabdRecordType.event].
  final String? name;

  /// Event properties, or profile fields for a login.
  final Map<String, Object> props;

  /// Changes to profile properties. Only for [NabdRecordType.profile].
  final List<NabdProfileOp> profileOps;

  /// What was bought, for the "Charged" event.
  final List<Map<String, Object>>? items;

  /// Random ID of the app session this happened in.
  final String? session;

  /// Set by the app through `setLocation`. Never read from the device.
  final ({double lat, double lng})? location;

  /// Push token of this device. Kept on the profile, never on events.
  final String? pushToken;
}
