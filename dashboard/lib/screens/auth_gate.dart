import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Login, then an admin check, then the dashboard.
///
/// This only decides what to show. The security rules are what protect data.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.auth, required this.repository});

  final FirebaseAuth auth;
  final AdminRepository repository;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Stream<User?> _users = widget.auth.authStateChanges();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _users,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final user = snapshot.data;
        if (user == null) return LoginScreen(auth: widget.auth);
        return AdminGate(
          key: ValueKey(user.uid),
          uid: user.uid,
          repository: widget.repository,
          onSignOut: widget.auth.signOut,
        );
      },
    );
  }
}

class AdminGate extends StatefulWidget {
  const AdminGate({
    super.key,
    required this.uid,
    required this.repository,
    required this.onSignOut,
  });

  final String uid;
  final AdminRepository repository;
  final VoidCallback onSignOut;

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  late Future<bool> _isAdmin = widget.repository.isAdmin(widget.uid);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data ?? false) {
          return HomeShell(
            repository: widget.repository,
            onSignOut: widget.onSignOut,
          );
        }
        return Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  const Icon(Icons.lock_outline, size: 48),
                  const Text('This account is not an admin yet.'),
                  const Text(
                    'In the Firebase console, open Firestore and add a '
                    'document to the "admins" collection with this ID:',
                    textAlign: TextAlign.center,
                  ),
                  SelectableText(
                    widget.uid,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (snapshot.hasError)
                    SelectableText('Error: ${snapshot.error}'),
                  FilledButton(
                    onPressed: () => setState(() {
                      _isAdmin = widget.repository.isAdmin(widget.uid);
                    }),
                    child: const Text('Check again'),
                  ),
                  TextButton(
                    onPressed: widget.onSignOut,
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
