import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/experiment.dart';
import '../data/models.dart';
import '../data/rules.dart';
import '../widgets/common.dart';
import '../widgets/rule_editor.dart';

/// How far ahead a push can be scheduled. The database rules allow no more.
const _furthest = Duration(days: 90);

/// Push notifications: where they are sent from, a new one, and the history.
class PushScreen extends StatefulWidget {
  const PushScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final AdminRepository repository;
  final String? accountId;

  @override
  State<PushScreen> createState() => _PushScreenState();
}

class _PushScreenState extends State<PushScreen> {
  late Future<PushSettings?> _settings;

  // Opened once: a redraw must not read everything again.
  late final Stream<List<ProfileItem>> _profiles = widget.repository
      .watchProfiles(accountId: widget.accountId!, limit: 500);
  late final Stream<List<PushJobItem>> _jobs = widget.repository.watchPushJobs(
    widget.accountId!,
  );
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _image = TextEditingController();
  final _link = TextEditingController();
  final _data = TextEditingController();
  RuleSet _rules = const RuleSet();
  bool _sending = false;
  bool _later = false;
  bool _twoMessages = false;
  final _titleB = TextEditingController();
  final _bodyB = TextEditingController();
  final _goal = TextEditingController();
  int _goalHours = 24;
  int _holdout = 0;
  DateTime _sendAt = _tomorrowMorning();

  static DateTime _tomorrowMorning() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1, 10);
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _sendAt.isBefore(now) ? now : _sendAt,
      firstDate: now,
      lastDate: now.add(_furthest),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_sendAt),
    );
    if (time == null || !mounted) return;
    setState(() {
      _sendAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final id = widget.accountId;
    if (id != null) _settings = widget.repository.pushSettings(id);
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _body,
      _image,
      _link,
      _data,
      _titleB,
      _bodyB,
      _goal,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: SelectableText(message)));

  Future<void> _setUp() async {
    final controller = TextEditingController();
    final json = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect Firebase Cloud Messaging'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Open the app's own Firebase console, then Project settings → "
                'Service accounts → Generate new private key. Paste the file '
                "here. It is stored where only the sending server can read it, "
                "and can't be shown again.",
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                minLines: 6,
                maxLines: 10,
                obscureText: false,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (json == null || json.trim().isEmpty) return;
    try {
      await widget.repository.savePushCredentials(
        widget.accountId!,
        json.trim(),
      );
      if (!mounted) return;
      setState(_load);
      _say('Saved.');
    } on FormatException catch (e) {
      _say(e.message);
    } catch (e) {
      _say('Could not save: $e');
    }
  }

  String? _problem() {
    if (_title.text.trim().isEmpty) return 'Write a title.';
    if (_body.text.trim().isEmpty) return 'Write a message.';
    if (_later && !_sendAt.isAfter(DateTime.now())) {
      return 'Choose a time in the future.';
    }
    if (_later && _sendAt.isAfter(DateTime.now().add(_furthest))) {
      return 'Choose a time within ${_furthest.inDays} days.';
    }
    if (_twoMessages) {
      if (_titleB.text.trim().isEmpty) return 'Write a title for message B.';
      if (_bodyB.text.trim().isEmpty) return 'Write message B.';
    }
    if (_holdout > 0 && _goal.text.trim().isEmpty) {
      return 'Name a goal event, or there is nothing to compare the control '
          'group with.';
    }
    final image = _image.text.trim();
    if (image.isNotEmpty && !image.startsWith('https://')) {
      return 'The image must be an https link.';
    }
    for (final line in _data.text.split('\n')) {
      if (line.trim().isNotEmpty && !line.contains('=')) {
        return 'Extra data lines look like key=value.';
      }
    }
    return null;
  }

  Future<void> _send(int reach) async {
    final problem = _problem();
    if (problem != null) return _say(problem);
    final sendAt = _later ? _sendAt : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          sendAt == null
              ? 'Send to about $reach phone${reach == 1 ? '' : 's'}?'
              : 'Schedule for ${_minute(sendAt)}?',
        ),
        content: Text(
          [
            if (sendAt == null)
              'A push cannot be taken back once it is sent.'
            else
              'Who gets it is decided at that moment. The sender must be '
                  'running then. You can cancel it until it starts.',
            if (_holdout > 0)
              'About $_holdout% of them get nothing (control group).',
          ].join(' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(sendAt == null ? 'Send' : 'Schedule'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final data = <String, String>{};
    for (final line in _data.text.split('\n')) {
      final at = line.indexOf('=');
      if (at > 0) {
        data[line.substring(0, at).trim()] = line.substring(at + 1).trim();
      }
    }
    if (_link.text.trim().isNotEmpty) data['url'] = _link.text.trim();
    setState(() => _sending = true);
    try {
      await widget.repository.queuePush(
        PushDraft(
          accountId: widget.accountId!,
          title: _title.text.trim(),
          body: _body.text.trim(),
          imageUrl: _image.text.trim(),
          data: data,
          rules: _rules,
          sendAt: sendAt,
          titleB: _twoMessages ? _titleB.text.trim() : '',
          bodyB: _twoMessages ? _bodyB.text.trim() : '',
          holdout: _holdout,
          goal: _goal.text.trim(),
          goalHours: _goalHours,
        ),
      );
      if (!mounted) return;
      _title.clear();
      _body.clear();
      _titleB.clear();
      _bodyB.clear();
      _goal.clear();
      // A test is chosen each time, never carried over to the next push.
      setState(() {
        _twoMessages = false;
        _holdout = 0;
      });
      _say(
        sendAt == null
            ? 'Queued. It goes out within seconds: see History below.'
            : 'Scheduled: see History below.',
      );
    } catch (e) {
      if (mounted) _say('Could not queue: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.accountId;
    if (id == null) {
      return const EmptyState('Pick a project above to send a push.');
    }
    final heading = Theme.of(context).textTheme.titleLarge;
    // Not a lazy list: it would drop the queries above when scrolled away.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Sending setup', style: heading),
          const SizedBox(height: 8),
          FutureBuilder<PushSettings?>(
            future: _settings,
            builder: (context, snapshot) {
              final settings = snapshot.data;
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      snapshot.hasError
                          ? 'Could not load: ${snapshot.error}'
                          : settings == null
                          ? 'Not connected. Pushes can be sent only after you connect '
                                "the app's Firebase project."
                          : 'Sends through Firebase project "${settings.projectId}" '
                                '(${settings.clientEmail}).',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: _setUp,
                    child: Text(settings == null ? 'Connect' : 'Replace key'),
                  ),
                ],
              );
            },
          ),
          const Divider(height: 32),
          Text('New push', style: heading),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Title',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _body,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Message',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _image,
            decoration: const InputDecoration(
              labelText: 'Image link (optional, https)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _link,
            decoration: const InputDecoration(
              labelText: 'Where it opens (your app decides)',
              helperText: 'Sent to the app as "url", for example /orders/12',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _data,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Extra data for your app, one key=value per line',
              border: OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Test a second message (A/B)'),
            subtitle: const Text(
              'Half get the message above, half get this one.',
            ),
            value: _twoMessages,
            onChanged: (on) => setState(() => _twoMessages = on),
          ),
          if (_twoMessages) ...[
            TextField(
              controller: _titleB,
              decoration: const InputDecoration(
                labelText: 'Title B',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _bodyB,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Message B',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text('Measure', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _goal,
            decoration: const InputDecoration(
              labelText: 'Goal event (optional)',
              helperText:
                  'The exact name of the event that means it worked, such as '
                  'Order Placed',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Pick(
                label: 'Goal counts for',
                value: _goalHours,
                options: const {
                  1: '1 hour',
                  24: '1 day',
                  72: '3 days',
                  168: '7 days',
                },
                onChanged: (v) => setState(() => _goalHours = v),
              ),
              _Pick(
                label: 'Control group',
                value: _holdout,
                options: const {0: 'None', 10: '10%', 20: '20%', 50: '50%'},
                onChanged: (v) => setState(() => _holdout = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Who', style: Theme.of(context).textTheme.titleMedium),
          const Text('No conditions means every phone that allowed push.'),
          const SizedBox(height: 8),
          RuleEditor(
            rules: _rules,
            onChanged: (r) => setState(() => _rules = r),
          ),
          const SizedBox(height: 16),
          Text('When', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Now')),
                  ButtonSegment(value: true, label: Text('Later')),
                ],
                selected: {_later},
                onSelectionChanged: (s) => setState(() => _later = s.single),
              ),
              if (_later) ...[
                OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule),
                  label: Text(_minute(_sendAt)),
                ),
                const Text('your local time'),
              ],
            ],
          ),
          const SizedBox(height: 16),
          StreamBuilder<List<ProfileItem>>(
            stream: _profiles,
            builder: (context, snapshot) {
              final profiles = snapshot.data;
              final reach = profiles == null
                  ? 0
                  : estimatePushReach(profiles, _rules);
              return Row(
                children: [
                  FilledButton.icon(
                    onPressed: _sending || profiles == null
                        ? null
                        : () => _send(reach),
                    icon: Icon(_later ? Icons.schedule_send : Icons.send),
                    label: Text(
                      _sending
                          ? 'Queuing…'
                          : _later
                          ? 'Schedule'
                          : 'Send',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      profiles == null
                          ? 'Counting…'
                          : 'Reaches about $reach phone${reach == 1 ? '' : 's'} '
                                '(of the 500 most recent users)'
                                '${_holdout > 0 ? ', before holding back $_holdout%' : ''}',
                    ),
                  ),
                ],
              );
            },
          ),
          const Divider(height: 32),
          Text('History', style: heading),
          StreamBuilder<List<PushJobItem>>(
            stream: _jobs,
            builder: (context, snapshot) => Loaded<List<PushJobItem>>(
              snapshot: snapshot,
              builder: (jobs) {
                if (jobs.isEmpty) return const EmptyState('Nothing sent yet.');
                return Column(
                  children: [
                    for (final job in jobs)
                      _JobTile(
                        job: job,
                        repository: widget.repository,
                        accountId: id,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Date and time without the seconds.
String _minute(DateTime time) => formatTime(time).substring(0, 16);

class _JobTile extends StatelessWidget {
  const _JobTile({
    required this.job,
    required this.repository,
    required this.accountId,
  });

  final PushJobItem job;
  final AdminRepository repository;
  final String accountId;

  /// Due for a couple of minutes: nothing is sending pushes.
  bool get _waitingTooLong {
    final due = switch (job.status) {
      'queued' => job.createdAt,
      'scheduled' => job.sendAt,
      _ => null,
    };
    return due != null &&
        DateTime.now().difference(due) > const Duration(minutes: 2);
  }

  Future<void> _cancel(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repository.cancelPush(job.id);
    } catch (e) {
      // Most often it started while the page was open.
      messenger.showSnackBar(SnackBar(content: Text('Could not cancel: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final failed = job.status == 'failed';
    return ExpansionTile(
      key: ValueKey(job.id),
      title: Text(job.title),
      subtitle: Text(
        [
          formatTime(job.createdAt),
          if (job.status == 'done')
            'sent ${job.sent} of ${job.targeted}'
          else if (job.status == 'scheduled' && job.sendAt != null)
            'scheduled for ${_minute(job.sendAt!)}'
          else
            job.status,
        ].join(' · '),
      ),
      trailing: Chip(
        label: Text(job.status),
        backgroundColor: job.status == 'done'
            ? Colors.green.shade100
            : failed
            ? Colors.red.shade100
            : null,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text(job.titleB == null ? job.body : 'A: ${job.title}. ${job.body}'),
        if (job.titleB != null) Text('B: ${job.titleB}. ${job.bodyB}'),
        const SizedBox(height: 8),
        if (_waitingTooLong)
          const Text(
            'Not picked up yet. Is the sender running? Run `npm run worker` in '
            'firebase/functions, or deploy the Cloud Function (see PUSH_SETUP.md).',
          ),
        if (job.status == 'scheduled')
          TextButton.icon(
            onPressed: () => _cancel(context),
            icon: const Icon(Icons.cancel),
            label: const Text('Cancel this push'),
          ),
        if (job.error != null) SelectableText('Problem: ${job.error}'),
        if (job.status == 'done' || failed)
          KeyValues({
            'phones targeted': job.targeted,
            'sent': job.sent,
            'failed': job.failed,
            'dead tokens removed': job.removed,
            if (job.holdout > 0) 'held back (control)': job.heldOut,
          }),
        if (job.status == 'done' && job.isTest)
          _Results(job: job, repository: repository, accountId: accountId),
        if (job.status == 'done' && !job.isTest)
          FutureBuilder<CampaignStats>(
            future: repository.campaignStats(accountId, job.id),
            builder: (context, snapshot) {
              final stats = snapshot.data;
              if (stats == null) return const SizedBox.shrink();
              return Text(
                'Opened ${stats.clicked} · viewed ${stats.viewed} '
                '(counts what the app reports)',
              );
            },
          ),
      ],
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final int value;
  final Map<int, String> options;
  final void Function(int value) onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        const SizedBox(width: 8),
        DropdownButton<int>(
          value: value,
          items: [
            for (final MapEntry(:key, value: text) in options.entries)
              DropdownMenuItem(value: key, child: Text(text)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

/// How the groups of a test did. Read when the push is opened in the history.
class _Results extends StatefulWidget {
  const _Results({
    required this.job,
    required this.repository,
    required this.accountId,
  });

  final PushJobItem job;
  final AdminRepository repository;
  final String accountId;

  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  late Future<PushData> _data = _load();

  Future<PushData> _load() =>
      widget.repository.pushData(widget.accountId, widget.job);

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final goal = job.goal;
    final ends = job.startedAt?.add(Duration(hours: job.goalHours));
    return FutureBuilder<PushData>(
      future: _data,
      builder: (context, snapshot) => Loaded<PushData>(
        snapshot: snapshot,
        builder: (data) {
          final groups = compareGroups(data, job);
          Widget cell(String text, {bool bold = false}) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              text,
              style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null,
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                children: [
                  TableRow(
                    children: [
                      for (final head in [
                        'Group',
                        'Users',
                        'Opened',
                        if (goal != null) 'Did "$goal"',
                        if (goal != null) 'Rate',
                      ])
                        cell(head, bold: true),
                    ],
                  ),
                  for (final g in groups)
                    TableRow(
                      children: [
                        cell(g.label),
                        cell('${g.users}'),
                        cell(g.group == controlGroup ? '—' : '${g.opened}'),
                        if (goal != null) cell('${g.converted}'),
                        if (goal != null)
                          cell('${(g.rate * 100).toStringAsFixed(1)}%'),
                      ],
                    ),
                ],
              ),
              if (goal != null) ...[
                const SizedBox(height: 8),
                if (ends != null && DateTime.now().isBefore(ends))
                  Text(
                    'Still counting until ${_minute(ends)}. Don\'t decide yet.',
                  )
                else
                  for (final line in conclusions(groups)) Text(line),
              ],
              if (data.truncated)
                const Text(
                  'Only the newest $pushEventLimit events were read, so the '
                  'counts are too low.',
                ),
              TextButton.icon(
                onPressed: () => setState(() {
                  _data = _load();
                }),
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh results'),
              ),
            ],
          );
        },
      ),
    );
  }
}
