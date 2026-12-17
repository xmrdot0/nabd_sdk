import '../../core/log.dart';
import '../nabd_backend.dart';
import 'firebase_config.dart';
import 'firestore_backend.dart';
import 'firestore_content.dart';

Future<NabdConnection?> connectFirebase({required String accountId}) async {
  final options = nabdFirebaseOptions();
  if (options == null) {
    nabdLog('Firebase is not configured, so nothing will be recorded.');
    return null;
  }
  final backend = await FirestoreBackend.connect(options, accountId: accountId);
  return NabdConnection(
    backend: backend,
    content: FirestoreContentSource(backend.firestore, accountId: accountId),
  );
}
