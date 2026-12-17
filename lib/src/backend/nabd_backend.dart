import '../core/record.dart';
import '../engage/content_source.dart';

/// Where records go. Phase 0 is Firestore, phase 1 is `POST /v1/batch`.
///
/// The SDK relies on an implementation for all of this:
/// * [send] returns at once and never throws;
/// * a record survives being offline and the app being closed, and is
///   delivered later;
/// * records arrive in the order they were sent;
/// * a record delivered twice is stored once, by its [NabdRecord.id].
///
/// What the server must then do with a record is in `BACKEND.md`.
abstract interface class NabdBackend {
  /// Hands over a record without waiting for the network.
  void send(NabdRecord record);

  /// While offline, records are kept on the device and sent once back online.
  void setOffline(bool offline);
}

/// The two things the SDK needs from a server.
class NabdConnection {
  const NabdConnection({required this.backend, required this.content});

  final NabdBackend backend;
  final NabdContentSource content;
}
