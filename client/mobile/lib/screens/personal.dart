import 'reading_options.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../l10n/app_localizations.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';

const providers = [
  ('deepseek', 'DeepSeek', 'https://api.deepseek.com'),
  ('qwen', '通义千问', 'https://dashscope.aliyuncs.com/compatible-mode/v1'),
  ('openai', 'OpenAI', 'https://api.openai.com/v1'),
  ('kimi', 'Kimi', 'https://api.moonshot.cn/v1'),
  ('zhipu', '智谱 GLM', 'https://open.bigmodel.cn/api/paas/v4'),
  ('doubao', '豆包', 'https://ark.cn-beijing.volces.com/api/v3'),
  ('hunyuan', '腾讯混元', 'https://api.hunyuan.cloud.tencent.com/v1'),
  ('siliconcloud', '硅基流动', 'https://api.siliconflow.cn/v1'),
  (
    'gemini',
    'Gemini',
    'https://generativelanguage.googleapis.com/v1beta/openai',
  ),
  ('custom', '自定义', ''),
];

Widget providerLogo(BuildContext ctx, String key) {
  final p = AppPalette.of(ctx);
  final color =
      const {
        'deepseek': Color(0xff4b76e8),
        'qwen': Color(0xff8064ee),
        'gemini': Color(0xff548ddd),
        'doubao': Color(0xffe89059),
      }[key] ??
      p.ink;
  return key == 'custom'
      ? Icon(Icons.tune, size: 20, color: p.ink)
      : SvgPicture.asset(
          'assets/providers/$key.svg',
          width: 21,
          height: 21,
          colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        );
}

Future<String?> chooseProvider(BuildContext context, String value) {
  final p = AppPalette.of(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(ctx, '选择服务商'),
              style: TextStyle(
                color: p.ink,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr(ctx, '按密钥所在区域选择 API 地址。预设地址可能只适用于中国区。'),
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (_, box) => Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final item in providers)
                    SizedBox(
                      width: (box.maxWidth - 10) / 2,
                      child: Material(
                        color: item.$3 == value && value.isNotEmpty
                            ? p.accentSoft
                            : p.canvas,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.pop(ctx, item.$3),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 16,
                            ),
                            child: Row(
                              children: [
                                providerLogo(ctx, item.$1),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    l10n(ctx).providerName(item.$1, item.$2),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: p.ink,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage(this.host, {super.key});
  final MobileController host;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final editor = TextEditingController();
  String? original;
  String error = '';
  bool saving = false;
  @override
  void initState() {
    super.initState();
    read();
  }

  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  // Only suppress the unmodified starter templates, never user text.
  String _editable(String text) {
    final normalized = text.trim().replaceAll('\r\n', '\n');
    if (normalized == '# 关于我\n\n这里记录我确认过的背景、偏好和正在关心的事情。' ||
        normalized == '# About Me\n\nMy confirmed background, preferences and current interests.') {
      return '';
    }
    return text;
  }

  Future<void> read() async {
    try {
      final result = await widget.host.callHost('profile');
      if (!mounted) return;
      setState(() {
        original = result['text'] as String;
        editor.text = _editable(original!);
      });
    } catch (_) {
      if (mounted) setState(() => error = '无法读取 ME.md，请确认主机已连接并已更新。');
    }
  }

  Future<void> save() async {
    setState(() {
      saving = true;
      error = '';
    });
    try {
      final data = await widget.host.callHost('profile', {
        'original': original,
        'text': editor.text,
      });
      if (mounted) {
        setState(() => original = data['text'] as String);
        FocusManager.instance.primaryFocus?.unfocus();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, '已保存到当前主机'))),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final dirty = original != null && editor.text != _editable(original!);
    return PopScope(
      canPop: !dirty && !saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || saving) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr(ctx, '放弃未保存的修改？')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr(ctx, '继续编辑')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr(ctx, '放弃')),
              ),
            ],
          ),
        );
        if (context.mounted && leave == true) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            loc.text('关于我'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          actions: [
            TextButton(
              onPressed: dirty && !saving ? save : null,
              child: Text(loc.text(saving ? '保存中…' : '保存')),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              reading.gap(context),
              12,
              reading.gap(context),
              20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: MediaQuery.viewInsetsOf(context).bottom > 0
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              loc.text('让 Rovin 更了解你'),
                              style: reading.headline(p.ink),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              loc.text(
                                '你正在做什么，最近关心什么？也可以告诉 Rovin 哪些消息不用再看。',
                              ),
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.65,
                                color: p.secondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                ),
                Text(
                  'ME.md   ·   ${Uri.tryParse(widget.host.config.baseUrl)?.host ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const Divider(height: 28),
                if (error.isNotEmpty)
                  Text(loc.message(error), style: TextStyle(color: p.coral)),
                if (original != null)
                  Expanded(
                    child: TextField(
                      controller: editor,
                      keyboardAppearance: p.brightness,
                      readOnly: saving,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      style: reading.style(p.ink),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: loc.text('我最近在关注…'),
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                if (original == null && error.isEmpty)
                  const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
