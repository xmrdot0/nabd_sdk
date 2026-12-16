import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/admin_repository.dart';
import '../data/analytics.dart';
import '../platform/download.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

/// Each event loaded is one database read, so the number is kept down.
const _loadSteps = [5000, 20000];
const _maxSteps = 6;

typedef _Request = (String? accountId, int days, int limit);

/// What has been loaded in this session.
class AnalyticsCache {
  final _loaded = <_Request, Future<AnalyticsData>>{};

  Future<AnalyticsData> _load(AdminRepository repository, _Request request) {
    return _loaded[request] ??= _read(repository, request);
  }

  Future<AnalyticsData> _read(
    AdminRepository repository,
    _Request request,
  ) async {
    final (accountId, days, limit) = request;
    final now = DateTime.now();
    final since = addDays(dayOf(now), 1 - days);
    try {
      final events = await repository.eventsSince(
        since,
        accountId: accountId,
        limit: limit,
      );
      return AnalyticsData.from(events, since: since, now: now, limit: limit);
    } catch (_) {
      // Don't remember a failure.
      _loaded.remove(request);
      rethrow;
    }
  }
}

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({
    super.key,
    required this.repository,
    required this.accountId,
    required this.cache,
  });

  final AdminRepository repository;
  final String? accountId;
  final AnalyticsCache cache;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int _days = 30;
  int _limit = _loadSteps.first;
  late Future<AnalyticsData> _data = _load();

  // Choices are kept here, so that they survive changing tabs and dates.
  String? _event;
  Measure _measure = Measure.users;
  bool _asTable = false;
  List<String>? _steps;
  Duration? _within = const Duration(days: 1);
  bool _weekly = false;
  String _dimension = 'OS';

  _Request get _request => (widget.accountId, _days, _limit);

  Future<AnalyticsData> _load() =>
      widget.cache._load(widget.repository, _request);

  void _reload(VoidCallback change) => setState(() {
    change();
    _data = _load();
  });

  Future<void> _export(AnalyticsData data) async {
    final csv = eventsCsv(data);
    final messenger = ScaffoldMessenger.of(context);
    if (downloadCsv('nabd-events-$_days-days.csv', csv)) return;
    await Clipboard.setData(ClipboardData(text: csv));
    messenger.showSnackBar(const SnackBar(content: Text('CSV copied.')));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: FutureBuilder<AnalyticsData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.connectionState == ConnectionState.done
              ? snapshot.data
              : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(data),
              const TabBar(
                tabs: [
                  Tab(text: 'Trends'),
                  Tab(text: 'Funnels'),
                  Tab(text: 'Retention'),
                  Tab(text: 'Breakdown'),
                ],
              ),
              Expanded(
                child: Loaded<AnalyticsData>(
                  snapshot: snapshot,
                  builder: (data) => data.events.isEmpty
                      ? const EmptyState('No events in this period.')
                      : Builder(builder: (context) => _tab(context, data)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(AnalyticsData? data) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Analytics',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 7, label: Text('7 days')),
                  ButtonSegment(value: 30, label: Text('30 days')),
                  ButtonSegment(value: 90, label: Text('90 days')),
                ],
                selected: {_days},
                onSelectionChanged: (s) => _reload(() {
                  _days = s.single;
                  _limit = _loadSteps.first;
                }),
              ),
              IconButton(
                tooltip: 'Read the events again',
                onPressed: () =>
                    _reload(() => widget.cache._loaded.remove(_request)),
                icon: const Icon(Icons.refresh),
              ),
              OutlinedButton.icon(
                onPressed: data == null || data.events.isEmpty
                    ? null
                    : () => _export(data),
                icon: const Icon(Icons.download),
                label: const Text('Export CSV'),
              ),
            ],
          ),
          if (data != null) ...[
            const SizedBox(height: 4),
            Text(
              '${data.events.length} events from ${_date(data.start)}, '
              'read at ${formatTime(data.now).substring(11, 16)}.',
            ),
            if (data.truncated)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    'There are more: only the newest $_limit are read, so '
                    'the period is shorter than $_days days.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  if (_limit < _loadSteps.last)
                    TextButton(
                      onPressed: () => _reload(() => _limit = _loadSteps.last),
                      child: Text('Read up to ${_loadSteps.last}'),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _tab(BuildContext context, AnalyticsData data) {
    final tabs = DefaultTabController.of(context);
    return ListenableBuilder(
      listenable: tabs,
      builder: (context, _) => ListView(
        key: ValueKey(tabs.index),
        padding: const EdgeInsets.all(16),
        children: switch (tabs.index) {
          0 => _trends(data),
          1 => _funnels(data),
          2 => _retention(data),
          _ => _breakdown(data),
        },
      ),
    );
  }

  // ---- Trends

  List<Widget> _trends(AnalyticsData data) {
    final series = dailySeries(data, event: _event, measure: _measure);
    final matching = data.named(_event).length;
    final users = data.users(_event);
    // Today isn't over, so it would pull the average down.
    final daily = dailySeries(data, event: _event);
    final full = daily.length > 1 ? daily.sublist(0, daily.length - 1) : daily;
    final average = full.fold(0, (sum, d) => sum + d.value) / full.length;
    final unit = _measure == Measure.users ? 'users' : 'events';

    return [
      Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [_eventPicker(data), _measurePicker()],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _Figure('Users', '$users'),
          _Figure('Events', '$matching'),
          _Figure(
            'Events per user',
            users == 0 ? '—' : (matching / users).toStringAsFixed(1),
          ),
          _Figure('Users on an average day', average.toStringAsFixed(1)),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Text(
              'Daily $unit',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _asTable = !_asTable),
            child: Text(_asTable ? 'Show chart' : 'Show table'),
          ),
        ],
      ),
      if (_asTable)
        for (final DayValue(:day, :value) in series.reversed)
          ListTile(
            dense: true,
            title: Text(_date(day)),
            trailing: Text('$value'),
          )
      else
        ColumnChart(
          values: [for (final d in series) d.value],
          tooltips: [
            for (final d in series)
              '${_date(d.day)}${d.day == data.today ? ' (so far)' : ''}: '
                  '${d.value} $unit',
          ],
          firstLabel: _date(series.first.day),
          lastLabel: 'today',
        ),
    ];
  }

  Widget _eventPicker(AnalyticsData data) {
    final names = data.eventNames;
    return _Choice<String>(
      label: 'Event',
      value: _event ?? '',
      // Empty stands for every event.
      options: {
        '': 'Any event',
        for (final name in {...names, ?_event}) name: name,
      },
      onChanged: (v) => setState(() => _event = v.isEmpty ? null : v),
    );
  }

  Widget _measurePicker() => SegmentedButton<Measure>(
    segments: const [
      ButtonSegment(value: Measure.users, label: Text('Count users')),
      ButtonSegment(value: Measure.events, label: Text('Count events')),
    ],
    selected: {_measure},
    onSelectionChanged: (s) => setState(() => _measure = s.single),
  );

  // ---- Funnels

  List<Widget> _funnels(AnalyticsData data) {
    final names = data.eventNames;
    final steps = _steps ??= [
      names.first,
      names.length > 1 ? names[1] : names.first,
    ];
    final reached = funnel(data, steps, within: _within);
    final entered = reached.first;
    String percent(int part, int whole) =>
        whole == 0 ? '—' : '${(part * 100 / whole).toStringAsFixed(1)}%';

    return [
      const Text('Users who did these in this order.'),
      const SizedBox(height: 8),
      for (var i = 0; i < steps.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Flexible(
                child: _Choice<String>(
                  label: 'Step ${i + 1}',
                  value: steps[i],
                  options: {
                    for (final name in {...names, steps[i]}) name: name,
                  },
                  onChanged: (v) => setState(() => steps[i] = v),
                ),
              ),
              if (steps.length > 2)
                IconButton(
                  tooltip: 'Remove step ${i + 1}',
                  onPressed: () => setState(() => steps.removeAt(i)),
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
      Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            onPressed: steps.length < _maxSteps
                ? () => setState(() => steps.add(names.first))
                : null,
            icon: const Icon(Icons.add),
            label: const Text('Add step'),
          ),
          _Choice<Duration>(
            label: 'All steps within',
            // Zero stands for no limit.
            value: _within ?? Duration.zero,
            options: {
              const Duration(hours: 1): '1 hour',
              const Duration(days: 1): '1 day',
              const Duration(days: 7): '7 days',
              Duration.zero: 'Any time',
            },
            onChanged: (v) =>
                setState(() => _within = v == Duration.zero ? null : v),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        entered == 0
            ? 'Nobody did the first step in this period.'
            : '${percent(reached.last, entered)} went from the first step to '
                  'the last (${reached.last} of $entered).',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      for (var i = 0; i < steps.length; i++)
        BarRow(
          label: '${i + 1}. ${steps[i]}',
          value: '${reached[i]} users · ${percent(reached[i], entered)}',
          share: entered == 0 ? 0 : reached[i] / entered,
          color: funnelRamp[i],
          note: i == 0 || reached[i - 1] == 0
              ? null
              : '${percent(reached[i], reached[i - 1])} of the step before, '
                    '${reached[i - 1] - reached[i]} stopped there',
        ),
    ];
  }

  // ---- Retention

  List<Widget> _retention(AnalyticsData data) {
    final offsets = _weekly
        ? const [1, 2, 3, 4, 5, 6, 7, 8]
        : const [1, 2, 3, 4, 5, 6, 7, 14, 30];
    final cohorts = retention(data, offsets: offsets, weekly: _weekly);
    // Only the columns that have an answer yet.
    final columns = [
      for (var i = 0; i < offsets.length; i++)
        if (cohorts.any((c) => c.returned[i] != null)) i,
    ];
    final period = _weekly ? 'Week' : 'Day';

    Widget cell(int? came, int size) {
      if (came == null) return const SizedBox(height: 36);
      final share = came / size;
      return Tooltip(
        message: '$came of $size users',
        child: Container(
          height: 36,
          margin: const EdgeInsets.all(1),
          alignment: Alignment.center,
          color: heatColor(share),
          child: Text(
            '${(share * 100).round()}%',
            style: TextStyle(color: heatInk(share)),
          ),
        ),
      );
    }

    Widget head(String text) => Padding(
      padding: const EdgeInsets.all(8),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    );

    // Each column's share over the cohorts that have reached it.
    Widget overall(int i) {
      final done = cohorts.where((c) => c.returned[i] != null);
      return cell(
        done.fold<int>(0, (sum, c) => sum + c.returned[i]!),
        done.fold<int>(0, (sum, c) => sum + c.size),
      );
    }

    return [
      Wrap(
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Daily')),
              ButtonSegment(value: true, label: Text('Weekly')),
            ],
            selected: {_weekly},
            onSelectionChanged: (s) => setState(() => _weekly = s.single),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Who came back. Users are grouped by the first ${period.toLowerCase()} '
        'they were active in this period, so people who used the app before it '
        'count in the first rows.',
      ),
      const SizedBox(height: 8),
      if (columns.isEmpty)
        Text('No full ${period.toLowerCase()} has passed yet.')
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const FixedColumnWidth(76),
            columnWidths: const {0: FixedColumnWidth(120)},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  head(_weekly ? 'Week of' : 'First active'),
                  head('Users'),
                  for (final i in columns) head('$period ${offsets[i]}'),
                ],
              ),
              TableRow(
                children: [
                  head('All'),
                  head('${cohorts.fold<int>(0, (sum, c) => sum + c.size)}'),
                  for (final i in columns) overall(i),
                ],
              ),
              for (final cohort in cohorts.reversed)
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(_date(cohort.start)),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('${cohort.size}'),
                    ),
                    for (final i in columns)
                      cell(cohort.returned[i], cohort.size),
                  ],
                ),
            ],
          ),
        ),
    ];
  }

  // ---- Breakdown

  List<Widget> _breakdown(AnalyticsData data) {
    // Properties are marked, so that one called "OS" stays apart.
    const marker = 'prop:';
    final options = {
      for (final name in deviceDimensions.keys) name: name,
      for (final key in propertyKeys(data, _event))
        '$marker$key': 'Property: $key',
    };
    final chosen = options.containsKey(_dimension) ? _dimension : 'OS';
    final isProperty = chosen.startsWith(marker);
    final groups = breakdown(
      data,
      dimension: isProperty ? null : chosen,
      property: isProperty ? chosen.substring(marker.length) : null,
      event: _event,
      measure: _measure,
    );
    final largest = groups.fold(0, (a, g) => g.value > a ? g.value : a);
    final unit = _measure == Measure.users ? 'users' : 'events';

    return [
      Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _eventPicker(data),
          _Choice<String>(
            label: 'Split by',
            value: chosen,
            options: options,
            onChanged: (v) => setState(() => _dimension = v),
          ),
          _measurePicker(),
        ],
      ),
      const SizedBox(height: 12),
      if (groups.isEmpty) const Text('Nothing to show for this event.'),
      for (final group in groups)
        BarRow(
          label: group.label,
          value: '${group.value} $unit',
          share: group.value / largest,
        ),
    ];
  }
}

String _date(DateTime day) => formatTime(day).substring(0, 10);

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final void Function(T value) onChanged;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            items: [
              for (final MapEntry(:key, value: text) in options.entries)
                DropdownMenuItem(
                  value: key,
                  child: Text(text, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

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
              Text(value, style: Theme.of(context).textTheme.headlineMedium),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}
