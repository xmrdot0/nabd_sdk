import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/common.dart';

const _experimentHint = '''{
  "Checkout Button": {
    "variants": [
      {"name": "A", "weight": 50, "values": {"ButtonColor": "red"}},
      {"name": "B", "weight": 50, "values": {"ButtonColor": "blue"}}
    ]
  }
}''';

/// Flags, values and experiments the app downloads without a new release.
class ConfigScreen extends StatefulWidget {
  const ConfigScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final AdminRepository repository;
  final String? accountId;

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  late Future<ConfigItem> _loaded;
  final _keys = <TextEditingController>[];
  final _vals = <TextEditingController>[];
  final _experiments = TextEditingController();
  bool _filled = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final id = widget.accountId;
    if (id != null) _loaded = widget.repository.loadConfig(id);
  }

  @override
  void dispose() {
    for (final c in [..._keys, ..._vals, _experiments]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(ConfigItem config) {
    if (_filled) return;
    _filled = true;
    for (final MapEntry(:key, :value) in config.values.entries) {
      _keys.add(TextEditingController(text: key));
      _vals.add(TextEditingController(text: '$value'));
    }
    _experiments.text = config.experiments.isEmpty
        ? ''
        : const JsonEncoder.withIndent('  ').convert(config.experiments);
  }

  static Object _typed(String text) {
    final t = text.trim();
    if (t == 'true') return true;
    if (t == 'false') return false;
    return num.tryParse(t) ?? text;
  }

  Future<void> _save() async {
    final values = <String, dynamic>{};
    for (final (i, key) in _keys.indexed) {
      final k = key.text.trim();
      if (k.isNotEmpty) values[k] = _typed(_vals[i].text);
    }
    var experiments = <String, dynamic>{};
    if (_experiments.text.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(_experiments.text);
        if (decoded is! Map) throw const FormatException('Must be an object');
        experiments = decoded.map((k, v) => MapEntry('$k', v));
      } on FormatException catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Experiments are not valid JSON: ${e.message}'),
          ),
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await widget.repository.saveConfig(
        widget.accountId!,
        ConfigItem(values: values, experiments: experiments),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved. Phones pick it up on their next fetch.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: SelectableText('Could not save: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.accountId == null) {
      return const EmptyState('Pick a project above to edit its settings.');
    }
    return FutureBuilder<ConfigItem>(
      future: _loaded,
      builder: (context, snapshot) => Loaded<ConfigItem>(
        snapshot: snapshot,
        builder: (config) {
          _fill(config);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Values and flags',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'true and false become flags, numbers stay numbers. Anyone '
                'with the app can read these, so never put secrets here.',
              ),
              const SizedBox(height: 12),
              for (final (i, key) in _keys.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: key,
                          decoration: const InputDecoration(
                            labelText: 'Name',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _vals[i],
                          decoration: const InputDecoration(
                            labelText: 'Value',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed: () => setState(() {
                          _keys.removeAt(i).dispose();
                          _vals.removeAt(i).dispose();
                        }),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              TextButton.icon(
                onPressed: () => setState(() {
                  _keys.add(TextEditingController());
                  _vals.add(TextEditingController());
                }),
                icon: const Icon(Icons.add),
                label: const Text('Add value'),
              ),
              const Divider(height: 32),
              Text(
                'Experiments (A/B)',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Phones are split by weight and always keep their variant. A '
                "variant's values win over the values above.",
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _experiments,
                minLines: 8,
                maxLines: 20,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  hintText: _experimentHint,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving…' : 'Save and publish'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
