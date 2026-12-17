import 'admin_repository.dart';
import 'auth.dart';
import 'firebase/connect.dart';

/// Connects to the server the dashboard uses. This is the only place that
/// chooses it: to replace Firebase, implement [AdminAuth] and
/// [AdminRepository] and return them here.
Future<({AdminAuth auth, AdminRepository repository})> connectBackend() =>
    connectFirebase();
