import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/common.dart';

const _recent = 500;

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({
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
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  late Future<Stats> _stats = _loadStats();
  late final Stream<List<EventItem>> _events = widget.repository.watchEvents(
    accountId: widget.accountId,
    limit: _recent,
  );

  Future<Stats> _loadStats() =>
      widget.repository.stats(accountId: widget.accountId);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Text('Overview', style: text.headlineSmall),
            IconButton(
              tooltip: 'Refresh totals',
              onPressed: () => setState(() {
                _stats = _loadStats();
              }),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        FutureBuilder<Stats>(
          future: _stats,
          builder: (context, snapshot) => Loaded<Stats>(
            snapshot: snapshot,
            builder: (stats) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StatCard('All events', stats.events),
                _StatCard('Events, last 24 hours', stats.eventsLastDay),
                _StatCard('Profiles', stats.profiles),
                _StatCard('Identified users', stats.identifiedProfiles),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        StreamBuilder<List<EventItem>>(
          stream: _events,
          builder: (context, snapshot) => Loaded<List<EventItem>>(
            snapshot: snapshot,
            builder: (events) {
              if (events.isEmpty) return const EmptyState('No events yet.');
              final counts = <String, int>{};
              for (final event in events) {
                counts[event.title] = (counts[event.title] ?? 0) + 1;
              }
              final top = counts.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Top events in the latest ${events.length}',
                    style: text.titleMedium,
                  ),
                  for (final MapEntry(:key, :value) in top.take(8))
                    ListTile(
                      dense: true,
                      title: Text(key),
                      subtitle: LinearProgressIndicator(
                        value: value / top.first.value,
                      ),
                      trailing: Text('$value'),
                    ),
                  const SizedBox(height: 16),
                  Text('Latest activity', style: text.titleMedium),
                  for (final event in events.take(10))
                    EventTile(
                      event,
                      projectName: widget.projectNames[event.accountId],
                      onOpenUser: widget.onOpenUser,
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$value', style: Theme.of(context).textTheme.headlineMedium),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}
