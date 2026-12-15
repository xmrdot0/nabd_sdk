import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/rule_editor.dart';

/// Creates or edits a campaign. Saving a live campaign changes it at once.
class CampaignEditor extends StatefulWidget {
  const CampaignEditor({
    super.key,
    required this.repository,
    required this.campaign,
  });

  final AdminRepository repository;
  final CampaignItem campaign;

  @override
  State<CampaignEditor> createState() => _CampaignEditorState();
}

class _CampaignEditorState extends State<CampaignEditor> {
  late CampaignItem _c = widget.campaign;
  late final _name = TextEditingController(text: _c.name);
  late final _title = TextEditingController(text: _c.title);
  late final _body = TextEditingController(text: _c.body);
  late final _image = TextEditingController(text: _c.imageUrl);
  late final _trigger = TextEditingController(text: _c.triggerEvent);
  late final _views = TextEditingController(text: '${_c.maxViews}');
  late final _priority = TextEditingController(text: '${_c.priority}');
  late final _data = TextEditingController(
    text: _c.data.entries.map((e) => '${e.key}=${e.value}').join('\n'),
  );
  late final _labels = [
    for (var i = 0; i < 3; i++)
      TextEditingController(
        text: i < _c.buttons.length ? _c.buttons[i].label : '',
      ),
  ];
  late final _urls = [
    for (var i = 0; i < 3; i++)
      TextEditingController(
        text: i < _c.buttons.length ? _c.buttons[i].url : '',
      ),
  ];
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _name,
      _title,
      _body,
      _image,
      _trigger,
      _views,
      _priority,
      _data,
      ..._labels,
      ..._urls,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime? initial) => showDatePicker(
    context: context,
    initialDate: initial ?? DateTime.now(),
    firstDate: DateTime(2024),
    lastDate: DateTime(2100),
  );

  /// The first problem found, or null.
  String? _problem() {
    if (_name.text.trim().isEmpty) return 'Give the campaign a name.';
    if (_title.text.trim().isEmpty && _body.text.trim().isEmpty) {
      return 'Write a title or a message.';
    }
    final image = _image.text.trim();
    if (image.isNotEmpty && !RegExp('^https?://').hasMatch(image)) {
      return 'The image must be an http or https link.';
    }
    if (int.tryParse(_views.text.trim()) == null) {
      return 'Max views must be a number.';
    }
    if (int.tryParse(_priority.text.trim()) == null) {
      return 'Priority must be a number.';
    }
    for (final (i, label) in _labels.indexed) {
      final url = _urls[i].text.trim();
      if (label.text.trim().isEmpty && url.isNotEmpty) {
        return 'Button ${i + 1} has a link but no label.';
      }
    }
    for (final line in _data.text.split('\n')) {
      if (line.trim().isNotEmpty && !line.contains('=')) {
        return 'Extra data lines look like key=value.';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final problem = _problem();
    if (problem != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final data = <String, String>{};
    for (final line in _data.text.split('\n')) {
      final at = line.indexOf('=');
      if (at > 0) {
        data[line.substring(0, at).trim()] = line.substring(at + 1).trim();
      }
    }
    final campaign = _c.copyWith(
      name: _name.text.trim(),
      title: _title.text.trim(),
      body: _body.text.trim(),
      imageUrl: _image.text.trim(),
      triggerEvent: _c.type == 'inapp' ? _trigger.text.trim() : '',
      maxViews: int.parse(_views.text.trim()),
      priority: int.parse(_priority.text.trim()),
      buttons: [
        for (var i = 0; i < 3; i++)
          if (_labels[i].text.trim().isNotEmpty)
            (label: _labels[i].text.trim(), url: _urls[i].text.trim()),
      ],
      data: data,
    );
    setState(() => _saving = true);
    try {
      await widget.repository.saveCampaign(campaign);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: SelectableText('Could not save: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inapp = _c.type == 'inapp';
    const gap = SizedBox(height: 12);
    final heading = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.campaign.id == null ? 'New campaign' : 'Edit campaign',
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Name (only you see it)',
                  border: OutlineInputBorder(),
                ),
              ),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _c.type,
                decoration: const InputDecoration(
                  labelText: 'Kind',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'inapp',
                    child: Text('In-app message (pops up)'),
                  ),
                  DropdownMenuItem(
                    value: 'inbox',
                    child: Text('Inbox message (a list the user opens)'),
                  ),
                  DropdownMenuItem(
                    value: 'display',
                    child: Text('Display unit (your app draws it)'),
                  ),
                ],
                onChanged: (v) => setState(() => _c = _c.copyWith(type: v)),
              ),
              const SizedBox(height: 20),
              Text('Content', style: heading),
              gap,
              if (inapp) ...[
                DropdownButtonFormField<String>(
                  initialValue: _c.layout,
                  decoration: const InputDecoration(
                    labelText: 'Layout',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'modal', child: Text('Dialog')),
                    DropdownMenuItem(
                      value: 'banner',
                      child: Text('Banner on top'),
                    ),
                    DropdownMenuItem(
                      value: 'fullscreen',
                      child: Text('Full screen'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _c = _c.copyWith(layout: v)),
                ),
                gap,
              ],
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  border: OutlineInputBorder(),
                ),
              ),
              gap,
              TextField(
                controller: _body,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Message',
                  border: OutlineInputBorder(),
                ),
              ),
              gap,
              TextField(
                controller: _image,
                decoration: const InputDecoration(
                  labelText: 'Image link (optional)',
                  helperText: 'https only. The image is loaded from there.',
                  border: OutlineInputBorder(),
                ),
              ),
              gap,
              for (var i = 0; i < 3; i++) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _labels[i],
                        decoration: InputDecoration(
                          labelText: 'Button ${i + 1} label',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _urls[i],
                        decoration: const InputDecoration(
                          labelText: 'Link or app route (your app decides)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                gap,
              ],
              TextField(
                controller: _data,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Extra data for your app, one key=value per line',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              Text('When', style: heading),
              gap,
              if (inapp) ...[
                TextField(
                  controller: _trigger,
                  decoration: const InputDecoration(
                    labelText: 'Show when this event happens',
                    helperText: 'Leave empty to show when the app opens.',
                    border: OutlineInputBorder(),
                  ),
                ),
                gap,
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _views,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Max views per phone',
                          helperText: '0 = no limit',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _priority,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Priority',
                          helperText: 'Higher shows first',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                gap,
              ],
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      final d = await _pick(_c.startAt);
                      if (d != null) {
                        setState(() => _c = _c.copyWith(startAt: () => d));
                      }
                    },
                    child: Text(
                      _c.startAt == null
                          ? 'Start date'
                          : 'Starts ${_c.startAt!.toString().substring(0, 10)}',
                    ),
                  ),
                  if (_c.startAt != null)
                    IconButton(
                      tooltip: 'Clear start',
                      onPressed: () =>
                          setState(() => _c = _c.copyWith(startAt: () => null)),
                      icon: const Icon(Icons.close),
                    ),
                  OutlinedButton(
                    onPressed: () async {
                      final d = await _pick(_c.endAt);
                      if (d != null) {
                        setState(
                          () => _c = _c.copyWith(
                            endAt: () =>
                                d.add(const Duration(hours: 23, minutes: 59)),
                          ),
                        );
                      }
                    },
                    child: Text(
                      _c.endAt == null
                          ? 'End date'
                          : 'Ends ${_c.endAt!.toString().substring(0, 10)}',
                    ),
                  ),
                  if (_c.endAt != null)
                    IconButton(
                      tooltip: 'Clear end',
                      onPressed: () =>
                          setState(() => _c = _c.copyWith(endAt: () => null)),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text('Who', style: heading),
              const Text(
                'No conditions means everyone. Each phone checks this itself.',
              ),
              gap,
              RuleEditor(
                rules: _c.rules,
                onChanged: (rules) => _c = _c.copyWith(rules: rules),
              ),
              const SizedBox(height: 24),
              Text(
                'New campaigns start as drafts. Press "Go live" in the list '
                'when you are ready. Reaches phones the next time they open the app.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
