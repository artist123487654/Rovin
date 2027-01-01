import 'reading_options.dart';
import 'control.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_api_client.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'news_tab.dart';

enum _BodyReadMode { original, bilingual, translatedOnly }

class NewsDetailScreen extends StatefulWidget {
  const NewsDetailScreen({
    super.key,
    required this.item,
    required this.controller,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final MobileNewsListItem item;
  final MobileController controller;
  final AppThemeMode themeMode;
  final Future<void> Function(AppThemeMode mode) onThemeModeChanged;

  @override
  State<NewsDetailScreen> createState() => _NewsDetailScreenState();
}

class _NewsDetailScreenState extends State<NewsDetailScreen> {
  MobileNewsDetail? _detail;
  bool _loading = true;
  bool _fetchingBody = false;
  bool _translating = false;
  String? _error;
  String? _actionError;
  _BodyReadMode _readMode = _BodyReadMode.original;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _target = '';

  void _showArticle(MobileNewsDetail detail, {String? selected}) {
    _detail = detail;
    // Legacy hosts can only translate to Chinese. An English reader
    // should opt in before seeing a cached Chinese body.
    _target = selected ?? (detail.contentLanguage.isEmpty ? 'zh' : detail.contentLanguage);
    final showCached = selected != null || detail.contentLanguage.isNotEmpty ||
        l10n(context).locale.languageCode == 'zh';
    _readMode = showCached && detail.translationFor(_target).isNotEmpty
        ? _BodyReadMode.bilingual
        : _BodyReadMode.original;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _actionError = null;
    });
    try {
      final detail = await widget.controller.fetchNewsDetail(widget.item.id);
      if (!mounted) return;
      setState(() {
        _showArticle(detail);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _fetchBodyOnDemand() async {
    final d = _detail;
    if (d == null || _fetchingBody) return;
    setState(() {
      _fetchingBody = true;
      _actionError = null;
    });
    try {
      final updated = await widget.controller.fetchNewsBody(d.id);
      if (!mounted) return;
      setState(() {
        _showArticle(updated, selected: updated.contentLanguage.isEmpty ? null : _target);
        _fetchingBody = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchingBody = false;
        _actionError = e.toString();
      });
    }
  }

  Future<void> _translateOnDemand() async {
    final d = _detail;
    if (d == null || _translating) return;
    setState(() {
      _translating = true;
      _actionError = null;
    });
    try {
      final updated = await widget.controller.translateNews(d.id,
        target: d.contentLanguage.isEmpty ? null : _target);
      if (updated.translationFor(_target).isEmpty) throw '翻译未返回有效内容';
      if (!mounted) return;
      setState(() {
        _showArticle(updated, selected: _target);
        _translating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _translating = false;
        _actionError = e.toString();
      });
    }
  }

  void _cycleReadMode() {
    setState(() {
      _readMode = switch (_readMode) {
        _BodyReadMode.bilingual => _BodyReadMode.translatedOnly,
        _BodyReadMode.translatedOnly => _BodyReadMode.original,
        _BodyReadMode.original => _BodyReadMode.bilingual,
      };
    });
  }

  Future<void> _openExternal(String rawUrl) async {
    if (!MobileApiClient.isSafeExternalUrl(rawUrl)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr(context, '链接无效或协议不受支持'))));
      return;
    }
    try {
      await launchUrl(
        Uri.parse(rawUrl.trim()),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr(context, '无法打开外部浏览器'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final d = _detail;
    final NewsTitles article = d ?? widget.item;
    final headline = article.headline(loc.locale.languageCode);
    final translated = d?.translationFor(_target) ?? '';
    final primaryUrl = d?.url ?? '';

    return ReadingDesk(
      controller: widget.controller,
      reference:
          '${loc.text('新闻')} #${widget.item.id} · $headline',
      builder: (ask) => Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Text(
            widget.item.sourceName.isNotEmpty
                ? widget.item.sourceName
                : loc.text('新闻详情'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontFamily: "Roboto",
              fontWeight: FontWeight.w500,
              color: p.secondary,
            ),
          ),
          actions: [
            if (d != null)
              CopyArticleButton(
                [
                  if (_readMode == _BodyReadMode.original) d.title else headline,
                  if (_readMode == _BodyReadMode.bilingual && d.title != headline) d.title,
                  if (d.summary.trim() != d.content.trim() &&
                      (d.content.isNotEmpty ||
                          translated.isEmpty ||
                          _readMode != _BodyReadMode.translatedOnly))
                    d.summary,
                  if (_readMode != _BodyReadMode.translatedOnly ||
                      translated.isEmpty)
                    d.content,
                  if (_readMode != _BodyReadMode.original) translated,
                  d.sourceName,
                  d.url,
                ].where((s) => s.trim().isNotEmpty).join('\n\n'),
              ),
            ReadingButton(
              preview: d == null
                  ? headline
                  : _readMode != _BodyReadMode.original &&
                        translated.isNotEmpty
                  ? translated
                  : d.content.isNotEmpty
                  ? d.content
                  : d.summary,
            ),
            ask,
            if (d != null && MobileApiClient.isSafeExternalUrl(primaryUrl))
              IconButton(
                tooltip: loc.text('浏览器打开原文'),
                onPressed: () => _openExternal(primaryUrl),
                icon: Icon(
                  Icons.open_in_new_rounded,
                  size: 19,
                  color: p.secondary,
                ),
              ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(0.7),
            child: Divider(height: 0.7),
          ),
        ),
        body: SafeArea(
          child: _loading
              ? Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.accent,
                    ),
                  ),
                )
              : _error != null || d == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error != null
                              ? loc.message(_error!)
                              : loc.text('未能加载新闻详情'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.coral, fontSize: 13.5),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _load,
                          child: Text(
                            loc.text('重试'),
                            style: TextStyle(
                              color: p.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : _buildContent(context, p, d),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, AppPalette p, MobileNewsDetail d) {
    final loc = l10n(context);
    final headline = d.headline(loc.locale.languageCode);
    final translated = d.translationFor(_target);
    final metaParts = <String>[
      if (d.sourceName.isNotEmpty) d.sourceName,
      if (d.category.isNotEmpty && d.category != d.sourceName) d.category,
      if (d.publishedAt.isNotEmpty) loc.articleDateTime(d.publishedAt),
      if (d.selected) loc.text('精选'),
    ];
    final bodyParas = paragraphs(d.content);
    final summaryParas = paragraphs(d.summary);
    final sourceParas = bodyParas.isNotEmpty ? bodyParas : summaryParas;
    final translatedParas = paragraphs(translated);
    final hasBody = bodyParas.isNotEmpty;
    final hasAnyText = sourceParas.isNotEmpty;
    final hasTranslation = translatedParas.isNotEmpty;
    final actionStyle = TextButton.styleFrom(
      foregroundColor: p.secondary,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      minimumSize: const Size(44, 36),
      textStyle: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans CJK SC', 'sans-serif'],
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    );

    return ListView(
      padding: reading.padding(context),
      children: [
        Text(headline, style: reading.headline(p.ink)),
        if (headline != d.title) ...[
          const SizedBox(height: 6),
          SelectableText(d.title, style: reading.subtitle(p.muted)),
        ],
        if (metaParts.isNotEmpty || d.priority != null) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (d.priority != null)
                Builder(
                  builder: (_) {
                    final tone = newsPriorityColor(p, d.priority!);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6.5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: p.isDark ? 0.18 : 0.12),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: tone.withValues(alpha: 0.45),
                          width: 0.7,
                        ),
                      ),
                      child: Text(
                        loc.newsPriorityLabel(d.priority!),
                        style: TextStyle(
                          color: tone,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    );
                  },
                ),
              if (metaParts.isNotEmpty)
                Text(
                  metaParts.join(' · '),
                  style: TextStyle(
                    color: d.selected ? p.accent : p.muted,
                    fontSize: 13,
                    fontFamily: 'Roboto',
                  ),
                ),
            ],
          ),
        ],
        if (d.selected && d.selectedWhy.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: p.accent, width: 2)),
            ),
            child: SelectableText(
              d.selectedWhy,
              style: reading.subtitle(p.summary),
            ),
          ),
        ],

        // Action bar: on-demand fetch body & 初筛模型 translate
        if (!hasBody || hasAnyText) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 0,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!hasBody && MobileApiClient.isSafeExternalUrl(d.url))
                TextButton.icon(
                  onPressed: _fetchingBody || _translating ? null : _fetchBodyOnDemand,
                  style: actionStyle,
                  icon: _fetchingBody
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: p.accent,
                          ),
                        )
                      : const Icon(Icons.download_rounded, size: 16),
                  label: Text(loc.text(_fetchingBody ? '正在读取全文...' : '读取全文')),
                ),
              if (hasAnyText && !hasTranslation)
                Tooltip(
                  message: loc.text('使用初筛/翻译模型翻译正文'),
                  child: TextButton.icon(
                    onPressed: _translating || _fetchingBody ? null : _translateOnDemand,
                    style: actionStyle,
                    icon: _translating
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: p.accent,
                            ),
                          )
                        : const Icon(Icons.translate_rounded, size: 16),
                    label: Text(loc.text(_translating ? '翻译中...' :
                        _target == 'en' ? '翻译成英文' : '翻译成中文')),
                  ),
                ),
              if (hasAnyText && d.contentLanguage.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: loc.text('本篇译文语言'),
                  enabled: !_translating && !_fetchingBody,
                  initialValue: _target,
                  onSelected: (value) {
                    setState(() {
                      _showArticle(d, selected: value);
                      _actionError = null;
                    });
                  },
                  itemBuilder: (_) => [
                    for (final language in AppLocalizations.languages)
                      PopupMenuItem(value: language.language.key, child: Text(language.nativeName)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_target.toUpperCase(), style: TextStyle(color: p.secondary)),
                        Icon(Icons.arrow_drop_down_rounded, size: 18, color: p.secondary),
                      ],
                    ),
                  ),
                ),
              if (hasTranslation)
                TextButton.icon(
                  onPressed: _cycleReadMode,
                  style: actionStyle,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: Text(
                    loc.text(switch (_readMode) {
                      _BodyReadMode.bilingual => '双语对照',
                      _BodyReadMode.translatedOnly => _target == 'en' ? '英文译文' : '中文译文',
                      _BodyReadMode.original => '原文',
                    }),
                  ),
                ),
            ],
          ),
        ],

        if (_actionError != null) ...[
          const SizedBox(height: 10),
          Text(
            loc.message(_actionError!),
            style: TextStyle(color: p.coral, fontSize: 12.8, height: 1.45),
          ),
        ],

        if (summaryParas.isNotEmpty &&
            d.summary.trim() != d.content.trim()) ...[
          const SizedBox(height: 6),
          const Divider(height: 0.7),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  loc.text('RSS 摘要'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!hasBody && hasTranslation) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    loc.text(switch (_readMode) {
                      _BodyReadMode.original => '原文',
                      _BodyReadMode.bilingual => '双语对照',
                      _BodyReadMode.translatedOnly => _target == 'en' ? '英文译文' : '中文译文',
                    }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: p.accent,
                      fontSize: 13,
                      fontFamily: 'Roboto',
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < summaryParas.length; i++)
            ReadingParagraph(
              last: i == summaryParas.length - 1,
              child: _buildParagraphBlock(
                p,
                orig: summaryParas[i],
                translated: !hasBody && i < translatedParas.length ? translatedParas[i] : '',
                hasTranslation: !hasBody && hasTranslation,
              ),
            ),
        ],
        if (hasBody) ...[
          const SizedBox(height: 18),
          const Divider(height: 0.7),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  loc.text('正文'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (hasTranslation) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    loc.text(switch (_readMode) {
                      _BodyReadMode.original => '原文',
                      _BodyReadMode.bilingual => '双语对照',
                      _BodyReadMode.translatedOnly => _target == 'en' ? '英文译文' : '中文译文',
                    }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: p.accent,
                      fontSize: 13,
                      fontFamily: 'Roboto',
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < bodyParas.length; i++)
            ReadingParagraph(
              last: i == bodyParas.length - 1,
              child: _buildParagraphBlock(
                p,
                orig: bodyParas[i],
                translated: i < translatedParas.length ? translatedParas[i] : '',
                hasTranslation: hasTranslation,
              ),
            ),
        ] else if (d.summary.isEmpty) ...[
          const SizedBox(height: 18),
          const Divider(height: 0.7),
          const SizedBox(height: 16),
          Text(
            loc.text('库内暂无摘要或正文，可点击上方「读取全文」按需从服务器抓取原文，或点击右上角用浏览器打开。'),
            style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.6),
          ),
        ],

        if (d.sources.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Divider(height: 0.7),
          const SizedBox(height: 14),
          Text(
            loc.plural('多来源原文 ({0})', d.sources.length),
            style: TextStyle(
              color: p.muted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 6),
          for (final src in d.sources)
            InkWell(
              onTap: src.url.isEmpty ? null : () => _openExternal(src.url),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            src.title.isNotEmpty
                                ? src.title
                                : (src.name.isNotEmpty ? src.name : src.url),
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 14,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (src.name.isNotEmpty) src.name,
                              if (src.publishedAt.isNotEmpty)
                                loc.relativeIso(src.publishedAt),
                            ].join(' · '),
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (src.url.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildParagraphBlock(
    AppPalette p, {
    required String orig,
    required String translated,
    required bool hasTranslation,
  }) {
    if (!hasTranslation || _readMode == _BodyReadMode.original) {
      return SelectableText(orig, style: reading.style(p.ink));
    }
    if (_readMode == _BodyReadMode.translatedOnly) {
      return SelectableText(
        translated.isNotEmpty ? translated : orig,
        style: reading.style(p.ink),
      );
    }
    // Bilingual mode (default after translation)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(orig, style: reading.style(p.secondary, offset: -1.5)),
        if (translated.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 2, 0, 2),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: p.accent, width: 2)),
            ),
            child: SelectableText(translated, style: reading.style(p.ink)),
          ),
        ],
      ],
    );
  }
}
