import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import 'events_screen.dart';
import 'overview_screen.dart';
import 'user_screen.dart';
import 'users_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.repository,
    required this.onSignOut,
  });

  final AdminRepository repository;
  final VoidCallback onSignOut;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  void _openUser(String profileId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UserScreen(repository: widget.repository, profileId: profileId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            trailing: IconButton(
              tooltip: 'Sign out',
              onPressed: widget.onSignOut,
              icon: const Icon(Icons.logout),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.dashboard),
                label: Text('Overview'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.bolt),
                label: Text('Events'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.people),
                label: Text('Users'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: switch (_index) {
              0 => OverviewScreen(
                repository: repository,
                onOpenUser: _openUser,
              ),
              1 => EventsScreen(repository: repository, onOpenUser: _openUser),
              _ => UsersScreen(repository: repository, onOpenUser: _openUser),
            },
          ),
        ],
      ),
    );
  }
}
