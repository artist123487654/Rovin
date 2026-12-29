import 'manage_items.dart';
import 'reading_options.dart';
import 'desk.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'opportunity_detail_screen.dart';

class OpportunitiesTab extends StatefulWidget {
  const OpportunitiesTab({
    super.key,
    required this.controller,
    required this.onGoToConfig,
  });

  final MobileController controller;
  final VoidCallback onGoToConfig;

  @override
  State<OpportunitiesTab> createState() => _OpportunitiesTabState();
}

class _OpportunitiesTabState extends State<OpportunitiesTab> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ctrl = widget.controller;

    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final active = ctrl.activeOpportunities;
        final archived = ctrl.archivedOpportunities;
        final isEmpty = active.isEmpty && archived.isEmpty;

        final loc = l10n(context);
        return Scaffold(
          appBar: ReadingHeader(
            loc.text('潜在机会'),
            note: active.isEmpty ? '' : active.length.toString(),
            refresh: ctrl.isConfigured ? ctrl.refreshHome : null,
            loading: ctrl.loadingHome,
            actions: [
              if (active.isNotEmpty)
                IconButton(
                  tooltip: loc.text('批量管理'),
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: () => manageItems(context, ctrl, saved: false),
                ),
            ],
          ),
          body: RefreshIndicator(
            color: p.accent,
            backgroundColor: p.surface,
            onRefresh: ctrl.refreshHome,
            child: isEmpty
                ? _buildEmpty(context, p, ctrl)
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 28),
                    children: [
                      if (active.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                          child: Text(
                            loc.text('当前没有未归档机会'),
                            style: TextStyle(color: p.muted, fontSize: 13.5),
                          ),
                        )
                      else
                        for (var i = 0; i < active.length; i++) ...[
                          _OpportunityRow(
                            opportunity: active[i],
                            onTap: () => _openDetail(context, active[i]),
                          ),
                          if (i != active.length - 1)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 20),
                              child: Divider(height: 0.7),
                            ),
                        ],
                      if (archived.isNotEmpty) ...[
                        const Divider(height: 0.7),
                        InkWell(
                          onTap: () =>
                              setState(() => _showArchived = !_showArchived),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    loc.text('已归档 ({0})', [archived.length]),
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Icon(
                                  _showArchived
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                  color: p.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_showArchived)
                          for (var i = 0; i < archived.length; i++) ...[
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 20),
                              child: Divider(height: 0.7),
                            ),
                            _OpportunityRow(
                              opportunity: archived[i],
                              onTap: () => _openDetail(context, archived[i]),
                            ),
                          ],
                      ],
                    ],
                  ),
          ),
        );
      },
    );
  }

  void _openDetail(BuildContext context, MobileOpportunity opp) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OpportunityDetailScreen(
          opportunity: opp,
          controller: widget.controller,
        ),
      ),
    );
  }

  Widget _buildEmpty(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
  ) {
    final loc = l10n(context);
    if (!ctrl.isConfigured) {
      return QuietPage(
        title: loc.text('查看潜在机会'),
        body: loc.text('连接后可以查看 Agent 发现的机会、依据和后续进展。'),
        label: loc.text('连接主机'),
        action: widget.onGoToConfig,
        icon: Icons.lightbulb_outline_rounded,
      );
    }
    return QuietPage(
      title: loc.text(ctrl.homeError == null ? '还没有新机会' : '无法同步机会'),
      body: ctrl.homeError == null
          ? loc.text('有了值得跟进的线索，你可以在这里回顾进展。')
          : loc.message(ctrl.homeError!),
      label: loc.text('刷新'),
      action: ctrl.refreshHome,
      icon: Icons.lightbulb_outline_rounded,
    );
  }
}

class _OpportunityRow extends StatelessWidget {
  const _OpportunityRow({required this.opportunity, required this.onTap});

  final MobileOpportunity opportunity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final archived = opportunity.isArchived;
    final rel = loc.relativeIso(opportunity.updatedAt);
    final metaParts = <String>[
      if (opportunity.kind.isNotEmpty) opportunity.kind,
      loc.opportunityStatusLabel(opportunity.status),
      if (rel.isNotEmpty) rel,
      if (opportunity.storyIds.isNotEmpty)
        loc.plural('关联 {0} 条', opportunity.storyIds.length),
    ];

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: reading.gap(context),
          vertical: 22,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (metaParts.isNotEmpty) ...[
              Text(
                metaParts.join('  ·  '),
                style: TextStyle(color: p.muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              opportunity.title,
              style: reading.title(archived ? p.secondary : p.ink),
            ),
            if (opportunity.thesis.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                opportunity.thesis,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: reading.subtitle(p.summary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
