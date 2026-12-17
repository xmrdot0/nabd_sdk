import '../core/region.dart';
import 'firebase/connect.dart';
import 'nabd_backend.dart';

typedef NabdConnector =
    Future<NabdConnection?> Function({
      required String accountId,
      required String token,
      required NabdRegion region,
    });

/// Connects to the server Nabd uses. This is the only place that chooses it:
/// to replace Firebase, write another [NabdConnection] and return it here.
///
/// Null, after saying why, when nothing can be recorded on this device.
Future<NabdConnection?> connectBackend({
  required String accountId,
  required String token, // Not checked by Firebase.
  required NabdRegion region, // Firebase has one location.
}) => connectFirebase(accountId: accountId);
