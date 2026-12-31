import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'reading_options.dart';

@immutable
class BriefBlock {
  const BriefBlock({required this.text, this.isBullet = false});

  final String text;
  final bool isBullet;
}

@immutable
class BriefEntry {
  const BriefEntry({required this.heading, required this.blocks});

  final String heading;
  final List<BriefBlock> blocks;
}

final RegExp _hrPattern = RegExp(r'^\s*(?:---+|\*\*\*+|___+)\s*$');
final RegExp _headingPattern = RegExp(r'^#{1,4}\s+(.+?)\s*#*\s*$');
final RegExp _bracketedTimePattern = RegExp(
  r'^(?:\*\*|__)?\s*[\[【(（]\s*((?:\d{4}[-/]\d{1,2}[-/]\d{1,2}\s+)?\d{1,2}:\d{2}(?::\d{2})?)\s*[\]】)）]\s*(?:\*\*|__)?(?:\s*[-—–·:：|]\s*)?(.*)$',
);
final RegExp _bareTimePattern = RegExp(
  r'^(?:\*\*|__)?\s*((?:\d{4}[-/]\d{1,2}[-/]\d{1,2}\s+)?\d{1,2}:\d{2}(?::\d{2})?)\s*(?:\*\*|__)?(?:\s*[-—–·:：|]\s*(.*)|\s+(.*))?$',
);
final RegExp _bulletPattern = RegExp(r'^\s*(?:[-*•·])\s+(.+)$');
final RegExp _boldSpanPattern = RegExp(r'\*\*(.+?)\*\*');

/// Splits a daily brief string (which the backend may append to over time)
/// into structured entries and paragraphs without dropping or inventing text.
List<BriefEntry> parseDailyBrief(String raw) {
  final normalized = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .trim();
  if (normalized.isEmpty) return const [];

  final entries = <BriefEntry>[];
  String currentHeading = '';
  final currentLines = <String>[];

  void flushEntry() {
    final blocks = _linesToBlocks(currentLines);
    if (currentHeading.isNotEmpty || blocks.isNotEmpty) {
      entries.add(BriefEntry(heading: currentHeading, blocks: blocks));
    }
    currentHeading = '';
    currentLines.clear();
  }

  for (final rawLine in normalized.split('\n')) {
    final trimmed = rawLine.trim();
    if (_hrPattern.hasMatch(trimmed)) {
      flushEntry();
      continue;
    }

    final headingMatch = _headingPattern.firstMatch(trimmed);
    if (headingMatch != null) {
      flushEntry();
      currentHeading = headingMatch.group(1)!.trim();
      continue;
    }

    final bracketMatch = _bracketedTimePattern.firstMatch(trimmed);
    if (bracketMatch != null) {
      final stamp = bracketMatch.group(1)!.trim();
      final rest = (bracketMatch.group(2) ?? '').trim();
      flushEntry();
      currentHeading = stamp;
      if (rest.isNotEmpty) {
        currentLines.add(rest);
      }
      continue;
    }

    final timeMatch = _bareTimePattern.firstMatch(trimmed);
    if (timeMatch != null) {
      final stamp = timeMatch.group(1)!.trim();
      final rest = (timeMatch.group(2) ?? timeMatch.group(3) ?? '').trim();
      flushEntry();
      currentHeading = stamp;
      if (rest.isNotEmpty) {
        currentLines.add(rest);
      }
      continue;
    }

    currentLines.add(rawLine);
  }
  flushEntry();

  return entries;
}

List<BriefBlock> _linesToBlocks(List<String> lines) {
  final blocks = <BriefBlock>[];
  final paraBuffer = <String>[];

  void flushPara() {
    if (paraBuffer.isEmpty) return;
    final joined = paraBuffer.join('\n').trim();
    if (joined.isNotEmpty) {
      blocks.add(BriefBlock(text: joined));
    }
    paraBuffer.clear();
  }

  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      flushPara();
      continue;
    }
    final bullet = _bulletPattern.firstMatch(trimmed);
    if (bullet != null) {
      flushPara();
      blocks.add(BriefBlock(text: bullet.group(1)!.trim(), isBullet: true));
      continue;
    }
    paraBuffer.add(trimmed);
  }
  flushPara();
  return blocks;
}

/// Renders the daily brief for today or archive editions, supporting both
/// single-paragraph briefs and multi-timestamp appended briefs cleanly.
class DailyBriefSection extends StatefulWidget {
  const DailyBriefSection({
    super.key,
    required this.brief,
    required this.generatedAt,
    required this.isArchive,
    required this.editionDate,
  });

  final String brief;
  final String generatedAt;
  final bool isArchive;
  final String editionDate;

  @override
  State<DailyBriefSection> createState() => _DailyBriefSectionState();
}

class _DailyBriefSectionState extends State<DailyBriefSection> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant DailyBriefSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editionDate != widget.editionDate) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final entries = parseDailyBrief(widget.brief);
    if (entries.isEmpty) return const SizedBox.shrink();

    final updated = loc.relativeIso(widget.generatedAt);
    final isMultiEntry = entries.length > 1;
    final firstEntry = entries.first;
    final totalBlocks = entries.fold<int>(0, (sum, e) => sum + e.blocks.length);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: reading.gap(context)),
      padding: const EdgeInsets.fromLTRB(0, 17, 0, 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.hairline)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final style = reading.subtitle(p.summary);
          final previewText = firstEntry.blocks.isNotEmpty
              ? firstEntry.blocks.first.text
              : firstEntry.heading;
          final measure = TextPainter(
            text: TextSpan(text: previewText, style: style),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
            maxLines: 3,
          )..layout(maxWidth: box.maxWidth);
          final exceedsThreeLines = measure.didExceedMaxLines;
          measure.dispose();

          final canCollapse =
              isMultiEntry || totalBlocks > 1 || exceedsThreeLines;
          final showFull = !canCollapse || _expanded;

          return InkWell(
            onTap: canCollapse
                ? () => setState(() => _expanded = !_expanded)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      loc.text(widget.isArchive ? '当日简报' : '今日简报'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.accent,
                      ),
                    ),
                    if (updated.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          updated,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: p.muted),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (canCollapse)
                      Text(
                        loc.text(_expanded ? '收起' : '展开'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: p.accent,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                AnimatedSize(
                  duration: const Duration(milliseconds: 190),
                  alignment: Alignment.topLeft,
                  curve: Curves.easeOut,
                  child: showFull
                      ? _buildFullEntries(p, entries, style)
                      : _buildCollapsedPreview(p, firstEntry, style),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCollapsedPreview(
    AppPalette p,
    BriefEntry first,
    TextStyle style,
  ) {
    final hasHeading = first.heading.isNotEmpty;
    final firstBlock = first.blocks.isNotEmpty ? first.blocks.first : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasHeading) ...[
          _BriefHeadingChip(heading: first.heading),
          if (firstBlock != null) const SizedBox(height: 5),
        ],
        if (firstBlock != null)
          _BriefText(
            text: firstBlock.text,
            style: style,
            maxLines: hasHeading ? 2 : 3,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }

  Widget _buildFullEntries(
    AppPalette p,
    List<BriefEntry> entries,
    TextStyle style,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) ...[
            const SizedBox(height: 12),
            Divider(height: 0.7, color: p.hairline),
            const SizedBox(height: 12),
          ],
          if (entries[i].heading.isNotEmpty) ...[
            _BriefHeadingChip(heading: entries[i].heading),
            if (entries[i].blocks.isNotEmpty) const SizedBox(height: 6),
          ],
          for (var j = 0; j < entries[i].blocks.length; j++) ...[
            if (j > 0)
              SizedBox(
                height: entries[i].blocks[j].isBullet &&
                        entries[i].blocks[j - 1].isBullet
                    ? 5
                    : 9,
              ),
            _buildBlock(p, entries[i].blocks[j], style),
          ],
        ],
      ],
    );
  }

  Widget _buildBlock(AppPalette p, BriefBlock block, TextStyle style) {
    if (!block.isBullet) {
      return _BriefText(text: block.text, style: style);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 9, right: 8),
          child: Container(
            width: 4.5,
            height: 4.5,
            decoration: BoxDecoration(color: p.muted, shape: BoxShape.circle),
          ),
        ),
        Expanded(child: _BriefText(text: block.text, style: style)),
      ],
    );
  }
}

class _BriefHeadingChip extends StatelessWidget {
  const _BriefHeadingChip({required this.heading});

  final String heading;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Text(
      heading,
      style: TextStyle(
        color: p.muted,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _BriefText extends StatelessWidget {
  const _BriefText({
    required this.text,
    required this.style,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    if (!_boldSpanPattern.hasMatch(text)) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    final p = AppPalette.of(context);
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _boldSpanPattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      spans.add(
        TextSpan(
          text: m.group(1),
          style: style.copyWith(fontWeight: FontWeight.w600, color: p.ink),
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
    );
  }
}
