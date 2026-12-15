import 'package:flutter/material.dart';

import '../data/rules.dart';

/// Fields a rule can use. The phone knows more than the dashboard does: the
/// ones marked "phone" are checked on the device only.
const ruleFields = <String, String>{
  'profile.': 'Profile property (type the name after the dot)',
  'loggedIn': 'Signed in',
  'device.os': 'OS',
  'device.osVersion': 'OS version',
  'device.model': 'Device model',
  'device.brand': 'Brand',
  'device.language': 'Language',
  'device.physical': 'Real device',
  'app.version': 'App version',
  'app.build': 'App build',
  'visits': 'Visits (phone)',
  'launches': 'App launches (phone)',
};

const _opLabels = {
  'eq': 'equals',
  'neq': 'does not equal',
  'gt': 'greater than',
  'gte': 'at least',
  'lt': 'less than',
  'lte': 'at most',
  'contains': 'contains',
  'notContains': 'does not contain',
  'in': 'is one of',
  'exists': 'is set',
  'notExists': 'is not set',
};

/// Edits a [RuleSet]: all or any of some conditions.
class RuleEditor extends StatefulWidget {
  const RuleEditor({super.key, required this.rules, required this.onChanged});

  final RuleSet rules;
  final ValueChanged<RuleSet> onChanged;

  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  late bool _any = widget.rules.matchAny;
  late final List<_Row> _rows = [
    for (final c in widget.rules.conditions) _Row.from(c),
  ];

  void _emit() {
    widget.onChanged(
      RuleSet(
        matchAny: _any,
        conditions: [
          for (final row in _rows)
            if (row.field.text.trim().isNotEmpty)
              RuleCondition(
                field: row.field.text.trim(),
                op: row.op,
                value: parseRuleValue(row.value.text, row.op),
              ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('Match'),
            const SizedBox(width: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('all')),
                ButtonSegment(value: true, label: Text('any')),
              ],
              selected: {_any},
              onSelectionChanged: (s) {
                setState(() => _any = s.first);
                _emit();
              },
            ),
            const SizedBox(width: 8),
            const Text('of these'),
          ],
        ),
        for (final (i, row) in _rows.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: Autocomplete<String>(
                    initialValue: TextEditingValue(text: row.field.text),
                    optionsBuilder: (v) => ruleFields.keys.where(
                      (f) =>
                          f.contains(v.text) ||
                          ruleFields[f]!.toLowerCase().contains(
                            v.text.toLowerCase(),
                          ),
                    ),
                    onSelected: (f) {
                      row.field.text = f;
                      _emit();
                    },
                    fieldViewBuilder: (context, controller, focus, _) =>
                        TextField(
                          controller: controller,
                          focusNode: focus,
                          decoration: const InputDecoration(
                            labelText: 'Field',
                            helperText: 'e.g. profile.Plan',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (t) {
                            row.field.text = t;
                            _emit();
                          },
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: row.op,
                    decoration: const InputDecoration(
                      labelText: 'Is',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final op in ruleOps)
                        DropdownMenuItem(
                          value: op,
                          child: Text(_opLabels[op] ?? op),
                        ),
                    ],
                    onChanged: (op) {
                      setState(() => row.op = op ?? 'eq');
                      _emit();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: row.value,
                    enabled: !noValueOps.contains(row.op),
                    decoration: InputDecoration(
                      labelText: 'Value',
                      helperText: row.op == 'in' ? 'comma separated' : null,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => _emit(),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: () {
                    setState(() => _rows.removeAt(i).dispose());
                    _emit();
                  },
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () => setState(() => _rows.add(_Row.empty())),
          icon: const Icon(Icons.add),
          label: const Text('Add condition'),
        ),
      ],
    );
  }
}

class _Row {
  _Row(String field, this.op, String value)
    : field = TextEditingController(text: field),
      value = TextEditingController(text: value);

  factory _Row.from(RuleCondition c) =>
      _Row(c.field, c.op, ruleValueText(c.value));

  factory _Row.empty() => _Row('', 'eq', '');

  final TextEditingController field;
  final TextEditingController value;
  String op;

  void dispose() {
    field.dispose();
    value.dispose();
  }
}
