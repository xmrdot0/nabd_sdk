import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/common.dart';

/// One user: properties, IDs and everything they did.
class UserScreen extends StatefulWidget {
  const UserScreen({
    super.key,
    required this.repository,
    required this.profileId,
  });

  final AdminRepository repository;
  final String profileId;

  @override
  State<UserScreen> createState() => _UserScreenState();
}

class _UserScreenState extends State<UserScreen> {
  late final Stream<ProfileItem?> _profile = widget.repository.watchProfile(
    widget.profileId,
  );
  Stream<List<EventItem>>? _events;
  String _eventIds = '';

  /// A new query is needed only when another ID gets linked to the user.
  Stream<List<EventItem>> _eventsFor(ProfileItem profile) {
    final ids = profile.eventProfileIds;
    final key = ids.join(',');
    if (_events == null || key != _eventIds) {
      _eventIds = key;
      _events = widget.repository.watchUserEvents(
        ids,
        accountId: profile.accountId,
      );
    }
    return _events!;
  }

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('User')),
      body: StreamBuilder<ProfileItem?>(
        stream: _profile,
        builder: (context, snapshot) => Loaded<ProfileItem?>(
          snapshot: snapshot,
          builder: (profile) {
            if (profile == null) return const EmptyState('No such profile.');
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SelectableText(
                  profile.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Text('Last seen ${formatTime(profile.lastSeen)}'),
                Text('Account ID ${profile.accountId ?? '—'}'),
                if (profile.location case (:final lat, :final lng))
                  Text('Location $lat, $lng'),
                const SizedBox(height: 16),
                Text('Properties', style: title),
                if (profile.properties.isEmpty)
                  const Text('None')
                else
                  KeyValues(profile.properties),
                if (profile.anonIds.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Linked anonymous IDs', style: title),
                  for (final id in profile.anonIds) SelectableText(id),
                ],
                const SizedBox(height: 16),
                Text('Devices', style: title),
                if (profile.devices.isEmpty)
                  const Text('Not reported yet')
                else
                  for (final device in profile.devices)
                    Card(
                      margin: const EdgeInsets.only(top: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: KeyValues({
                          ...device.profileRows,
                          'last seen': device.lastSeen,
                        }),
                      ),
                    ),
                const SizedBox(height: 16),
                Text('Activity', style: title),
                StreamBuilder<List<EventItem>>(
                  stream: _eventsFor(profile),
                  builder: (context, snapshot) => Loaded<List<EventItem>>(
                    snapshot: snapshot,
                    builder: (events) => Column(
                      children: [
                        if (events.isEmpty) const EmptyState('No events.'),
                        for (final event in events) EventTile(event),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
