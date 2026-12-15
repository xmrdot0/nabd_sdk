import 'package:flutter/material.dart';

import '../data/admin_repository.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'campaign_editor.dart';

const _typeLabels = {
  'inapp': 'In-app message',
  'inbox': 'Inbox message',
  'display': 'Display unit',
};

/// Messages published to one app's SDK.
class CampaignsScreen extends StatelessWidget {
  const CampaignsScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final AdminRepository repository;
  final String? accountId;

  void _edit(BuildContext context, CampaignItem campaign) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            CampaignEditor(repository: repository, campaign: campaign),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = accountId;
    if (id == null) {
      return const EmptyState('Pick a project above to see its campaigns.');
    }
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, CampaignItem(accountId: id)),
        icon: const Icon(Icons.add),
        label: const Text('New campaign'),
      ),
      body: StreamBuilder<List<CampaignItem>>(
        stream: repository.watchCampaigns(id),
        builder: (context, snapshot) => Loaded<List<CampaignItem>>(
          snapshot: snapshot,
          builder: (campaigns) {
            if (campaigns.isEmpty) {
              return const EmptyState('No campaigns yet. Create one.');
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                for (final c in campaigns)
                  _CampaignCard(
                    campaign: c,
                    repository: repository,
                    onEdit: () => _edit(context, c),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CampaignCard extends StatelessWidget {
  const _CampaignCard({
    required this.campaign,
    required this.repository,
    required this.onEdit,
  });

  final CampaignItem campaign;
  final AdminRepository repository;
  final VoidCallback onEdit;

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${campaign.name}"?'),
        content: const Text('Its statistics stay in the events.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await repository.deleteCampaign(campaign.id!);
  }

  @override
  Widget build(BuildContext context) {
    final c = campaign;
    final live = c.status == 'live';
    return Card(
      child: ExpansionTile(
        key: ValueKey(c.id),
        title: Text(c.name),
        subtitle: Text(
          [
            _typeLabels[c.type] ?? c.type,
            c.type == 'inapp'
                ? (c.triggerEvent.isEmpty
                      ? 'on app open'
                      : 'on "${c.triggerEvent}"')
                : null,
            if (!c.rules.isEmpty) '${c.rules.conditions.length} condition(s)',
          ].whereType<String>().join(' · '),
        ),
        trailing: Chip(
          label: Text(c.status),
          backgroundColor: live ? Colors.green.shade100 : null,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.title.isNotEmpty)
            Text(c.title, style: Theme.of(context).textTheme.titleSmall),
          if (c.body.isNotEmpty) Text(c.body),
          const SizedBox(height: 8),
          KeyValues({
            'max views': c.maxViews == 0 ? 'no limit' : c.maxViews,
            'priority': c.priority,
            if (c.startAt != null) 'starts': c.startAt,
            if (c.endAt != null) 'ends': c.endAt,
            'campaign id': c.id,
          }),
          const SizedBox(height: 8),
          FutureBuilder<CampaignStats>(
            future: repository.campaignStats(c.accountId, c.id!),
            builder: (context, snapshot) {
              final stats = snapshot.data;
              if (snapshot.hasError) return Text('Stats: ${snapshot.error}');
              if (stats == null) return const Text('Loading stats…');
              return Text(
                'Viewed ${stats.viewed} · clicked ${stats.clicked} '
                '(${(stats.clickRate * 100).toStringAsFixed(1)}%) · '
                'dismissed ${stats.dismissed}  — from the latest 500 events of each kind',
              );
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (c.status != 'live' && c.status != 'ended')
                FilledButton(
                  onPressed: () => repository.setCampaignStatus(c.id!, 'live'),
                  child: const Text('Go live'),
                ),
              if (live)
                OutlinedButton(
                  onPressed: () =>
                      repository.setCampaignStatus(c.id!, 'paused'),
                  child: const Text('Pause'),
                ),
              if (c.status != 'ended')
                OutlinedButton(
                  onPressed: () => repository.setCampaignStatus(c.id!, 'ended'),
                  child: const Text('End'),
                ),
              OutlinedButton(onPressed: onEdit, child: const Text('Edit')),
              TextButton(
                onPressed: () => _delete(context),
                child: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
