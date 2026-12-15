import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/common.dart';

const _limit = 200;

class UsersScreen extends StatefulWidget {
  const UsersScreen({
    super.key,
    required this.repository,
    required this.accountId,
    required this.projectNames,
    required this.onOpenUser,
  });

  final AdminRepository repository;
  final String? accountId;
  final Map<String, String> projectNames;
  final void Function(String profileId) onOpenUser;

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  late final Stream<List<ProfileItem>> _profiles = widget.repository
      .watchProfiles(accountId: widget.accountId, limit: _limit);
  String _search = '';
  bool _identifiedOnly = true;

  bool _matches(ProfileItem profile) {
    if (_identifiedOnly && profile.identity == null) return false;
    if (_search.isEmpty) return true;
    return [
      profile.id,
      profile.identity,
      ...profile.properties.values,
    ].any((value) => '$value'.toLowerCase().contains(_search));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Search the $_limit most recently seen',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) =>
                setState(() => _search = value.trim().toLowerCase()),
          ),
        ),
        SwitchListTile(
          title: const Text('Logged-in users only'),
          value: _identifiedOnly,
          onChanged: (value) => setState(() => _identifiedOnly = value),
        ),
        Expanded(
          child: StreamBuilder<List<ProfileItem>>(
            stream: _profiles,
            builder: (context, snapshot) => Loaded<List<ProfileItem>>(
              snapshot: snapshot,
              builder: (all) {
                final profiles = all.where(_matches).toList();
                if (profiles.isEmpty) {
                  return const EmptyState('No users found.');
                }
                return ListView.builder(
                  itemCount: profiles.length,
                  itemBuilder: (context, i) {
                    final profile = profiles[i];
                    return ListTile(
                      leading: Icon(
                        profile.identity == null
                            ? Icons.person_outline
                            : Icons.person,
                      ),
                      title: Text(profile.title),
                      subtitle: Text(
                        [
                          ?widget.projectNames[profile.accountId],
                          ?profile.displayName,
                          'last seen ${formatTime(profile.lastSeen)}',
                        ].join(' · '),
                      ),
                      onTap: () => widget.onOpenUser(profile.id),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
