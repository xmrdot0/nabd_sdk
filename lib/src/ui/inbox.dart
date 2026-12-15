import 'package:flutter/material.dart';

import '../engage/engage.dart';

/// A ready-made inbox screen. Use your own UI with `Nabd.getAllInboxMessages`
/// if you want it to look different.
class NabdInboxPage extends StatefulWidget {
  const NabdInboxPage({
    super.key,
    required this.load,
    required this.onViewed,
    required this.onOpened,
    required this.onDelete,
    this.title = 'Inbox',
  });

  final Future<List<NabdInboxMessage>> Function() load;
  final void Function(String id) onViewed;
  final void Function(NabdInboxMessage message) onOpened;
  final void Function(String id) onDelete;
  final String title;

  @override
  State<NabdInboxPage> createState() => _NabdInboxPageState();
}

class _NabdInboxPageState extends State<NabdInboxPage> {
  late Future<List<NabdInboxMessage>> _messages = widget.load();
  final _seen = <String>{};

  void _reload() => setState(() => _messages = widget.load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: FutureBuilder<List<NabdInboxMessage>>(
        future: _messages,
        builder: (context, snapshot) {
          final messages = snapshot.data;
          if (messages == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (messages.isEmpty) return const Center(child: Text('No messages'));
          return ListView(
            children: [
              for (final message in messages)
                Dismissible(
                  key: ValueKey(message.id),
                  onDismissed: (_) {
                    widget.onDelete(message.id);
                    _reload();
                  },
                  child: Builder(
                    builder: (context) {
                      if (_seen.add(message.id)) widget.onViewed(message.id);
                      return ListTile(
                        leading: message.isRead
                            ? null
                            : const Icon(Icons.circle, size: 10),
                        title: Text(message.title ?? ''),
                        subtitle: Text(message.body ?? ''),
                        onTap: () {
                          widget.onOpened(message);
                          _reload();
                        },
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
