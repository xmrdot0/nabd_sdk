import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../data/rules.dart';
import '../widgets/common.dart';
import '../widgets/rule_editor.dart';

/// Who would a rule reach? Counts the most recent users of one project.
class SegmentsScreen extends StatefulWidget {
  const SegmentsScreen({
    super.key,
    required this.repository,
    required this.accountId,
    required this.onOpenUser,
  });

  final AdminRepository repository;
  final String? accountId;
  final void Function(String profileId) onOpenUser;

  @override
  State<SegmentsScreen> createState() => _SegmentsScreenState();
}

class _SegmentsScreenState extends State<SegmentsScreen> {
  RuleSet _rules = const RuleSet();

  @override
  Widget build(BuildContext context) {
    final accountId = widget.accountId;
    if (accountId == null) {
      return const EmptyState('Pick a project above to build a segment.');
    }
    return StreamBuilder<List<ProfileItem>>(
      stream: widget.repository.watchProfiles(accountId: accountId, limit: 500),
      builder: (context, snapshot) => Loaded<List<ProfileItem>>(
        snapshot: snapshot,
        builder: (profiles) {
          final matching = [
            for (final p in profiles)
              if (_rules.matches(p.lookup)) p,
          ];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Segment', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              const Text(
                'Counts the 500 most recently seen users. Fields marked '
                '"phone" are only known on the device, so they match nobody here.',
              ),
              const SizedBox(height: 12),
              RuleEditor(
                rules: _rules,
                onChanged: (rules) => setState(() => _rules = rules),
              ),
              const Divider(height: 32),
              Text(
                '${matching.length} of ${profiles.length} users match',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final p in matching.take(100))
                ListTile(
                  dense: true,
                  leading: Icon(
                    p.identity == null ? Icons.person_outline : Icons.person,
                  ),
                  title: Text(p.displayName ?? p.title),
                  subtitle: Text('${p.title} · ${formatTime(p.lastSeen)}'),
                  onTap: () => widget.onOpenUser(p.id),
                ),
            ],
          );
        },
      ),
    );
  }
}
