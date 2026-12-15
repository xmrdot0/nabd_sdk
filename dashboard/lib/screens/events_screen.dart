import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/common.dart';

const _pageSize = 100;

/// Events as they arrive.
class EventsScreen extends StatefulWidget {
  const EventsScreen({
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
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  String? _name;
  int _limit = _pageSize;
  late Stream<List<EventItem>> _events = _watch();

  Stream<List<EventItem>> _watch() => widget.repository.watchEvents(
    accountId: widget.accountId,
    name: _name,
    limit: _limit,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.filter_alt),
              labelText: 'Exact event name, then Enter',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (value) => setState(() {
              _name = value.trim().isEmpty ? null : value.trim();
              _limit = _pageSize;
              _events = _watch();
            }),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<EventItem>>(
            stream: _events,
            builder: (context, snapshot) {
              // Keep the list while more rows load.
              if (!snapshot.hasData || snapshot.hasError) {
                return Loaded<List<EventItem>>(
                  snapshot: snapshot,
                  builder: (_) => const SizedBox(),
                );
              }
              final events = snapshot.data!;
              if (events.isEmpty) return const EmptyState('No events found.');
              final hasMore = events.length >= _limit;
              return ListView.builder(
                itemCount: events.length + (hasMore ? 1 : 0),
                itemBuilder: (context, i) => i < events.length
                    ? EventTile(
                        events[i],
                        projectName: widget.projectNames[events[i].accountId],
                        onOpenUser: widget.onOpenUser,
                      )
                    : TextButton(
                        onPressed: () => setState(() {
                          _limit += _pageSize;
                          _events = _watch();
                        }),
                        child: const Text('Load more'),
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}
