import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../theme.dart';
import 'reading_options.dart';

class ResearchMemoRow extends StatelessWidget {
  const ResearchMemoRow({
    super.key,
    required this.opportunity,
    required this.onTap,
    this.compact = false,
    this.divider = false,
  });

  final MobileOpportunity opportunity;
  final VoidCallback onTap;
  final bool compact;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final kind = loc.opportunityKindLabel(opportunity.kind);
    final status = opportunity.status.trim();
    final rel = loc.relativeIso(opportunity.updatedAt);
    final meta = [
      if (status.isNotEmpty) loc.opportunityStatusLabel(status),
      if (rel.isNotEmpty) rel,
      if (!compact && opportunity.storyIds.isNotEmpty)
        loc.plural('关联 {0} 条', opportunity.storyIds.length),
    ].join(' · ');
    final archived = opportunity.isArchived;
    final risk = RegExp(
      '风险|挑战|risk|challenge',
      caseSensitive: false,
    ).hasMatch(kind);
    final thesis = opportunity.thesis.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (divider) Divider(height: 1, thickness: 0.7, color: p.hairline),
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 12 : 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (kind.isNotEmpty || meta.isNotEmpty) ...[
                  Row(
                    children: [
                      if (kind.isNotEmpty)
                        Flexible(
                          child: Text(
                            kind,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: archived
                                  ? p.muted
                                  : risk
                                  ? p.coral
                                  : p.accent,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      if (kind.isNotEmpty && meta.isNotEmpty)
                        const SizedBox(width: 10),
                      if (meta.isNotEmpty)
                        Expanded(
                          flex: 3,
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  opportunity.title,
                  style: reading.title(archived ? p.secondary : p.ink),
                ),
                if (thesis.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    thesis,
                    maxLines: compact ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: reading.subtitle(p.summary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
