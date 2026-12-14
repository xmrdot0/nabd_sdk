import '../core/record.dart';

/// Where records go. Phase 0 is Firestore, phase 1 is `POST /v1/batch`.
abstract interface class NabdBackend {
  /// Hands over a record without waiting for the network.
  void send(NabdRecord record);
}
