import 'package:flutter/material.dart';

import '../data/models.dart';

String formatTime(DateTime? time) {
  if (time == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

String formatValue(Object? value) => switch (value) {
  DateTime d => formatTime(d.toLocal()),
  List<Object?> l => l.map(formatValue).join(', '),
  _ => '$value',
};

/// Shows loading and error states, then the data.
class Loaded<T> extends StatelessWidget {
  const Loaded({super.key, required this.snapshot, required this.builder});

  final AsyncSnapshot<T> snapshot;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // Selectable: Firestore puts "create index" links in its errors.
          child: SelectableText('Could not load: ${snapshot.error}'),
        ),
      );
    }
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    return builder(snapshot.data as T);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
  );
}

/// Label and value rows. Values can be selected and copied.
class KeyValues extends StatelessWidget {
  const KeyValues(this.values, {super.key});

  final Map<String, Object?> values;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(:key, :value) in values.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 140,
                  child: Text(
                    key,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ),
                Expanded(child: SelectableText(formatValue(value))),
              ],
            ),
          ),
      ],
    );
  }
}

/// One event that expands to show everything stored with it.
class EventTile extends StatelessWidget {
  const EventTile(this.event, {super.key, this.onOpenUser, this.projectName});

  final EventItem event;

  /// Shown when events of several projects are listed together.
  final String? projectName;
  final void Function(String profileId)? onOpenUser;

  @override
  Widget build(BuildContext context) {
    final open = onOpenUser;
    return ExpansionTile(
      key: ValueKey(event.id),
      leading: Icon(event.type == 'login' ? Icons.login : Icons.bolt),
      title: Text(event.title),
      subtitle: Text(
        [
          ?projectName,
          event.identity ?? 'anonymous',
          event.device.summary,
          formatTime(event.ts),
        ].join(' · '),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(56, 0, 16, 16),
      children: [
        KeyValues({
          for (final MapEntry(:key, :value) in event.props.entries)
            'props.$key': value,
          ...event.device.rows,
          for (var i = 0; i < event.items.length; i++)
            'item ${i + 1}': event.items[i].entries
                .map((e) => '${e.key}: ${formatValue(e.value)}')
                .join(', '),
          if (event.session != null) 'session': event.session,
          'identity': event.identity ?? '—',
          'anonId': event.anonId,
          'eventId': event.id,
          'accountId': event.accountId ?? '—',
          'sdk': event.sdk ?? '—',
        }),
        if (open != null && event.profileId.isNotEmpty)
          TextButton.icon(
            onPressed: () => open(event.profileId),
            icon: const Icon(Icons.person),
            label: const Text('Open user'),
          ),
      ],
    );
  }
}
