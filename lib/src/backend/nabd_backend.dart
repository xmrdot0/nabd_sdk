import '../core/record.dart';

/// Where records go. Phase 0 is Firestore, phase 1 is `POST /v1/batch`.
abstract interface class NabdBackend {
  /// Hands over a record without waiting for the network.
  void send(NabdRecord record);

  /// While offline, records are kept on the device and sent once back online.
  void setOffline(bool offline);
}
