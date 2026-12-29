import 'package:http/http.dart' as http;

import 'personal.dart';
import 'reading_options.dart';

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../services/mobile_controller.dart';
import '../services/update_service.dart';
import '../theme.dart';
import 'desk.dart';
import 'update_sheet.dart';

Future<void> showLanguageSheet(
  BuildContext context,
  AppLanguage current,
  Future<void> Function(AppLanguage) onChanged,
) async {
  final chosen = await showModalBottomSheet<AppLanguage>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final p = AppPalette.of(ctx);
      final loc = l10n(ctx);
      final resolved = AppLocalizations.resolveLocale(AppLanguage.system);
      final resolvedLabel = AppLocalizations.nativeNameForLocale(resolved);
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
              child: Text(
                loc.text('界面语言'),
                style: TextStyle(
                  color: p.ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final option in AppLanguage.values)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 22),
                title: Text(
                  loc.languageOptionLabel(option),
                  style: TextStyle(
                    color: option == current ? p.ink : p.secondary,
                    fontWeight:
                        option == current ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                subtitle: option == AppLanguage.system
                    ? Text(
                        loc.text('当前使用：{0}', [resolvedLabel]),
                        style: TextStyle(color: p.muted, fontSize: 12.5),
                      )
                    : null,
                trailing: option == current
                    ? Icon(Icons.check_rounded, color: p.accent)
                    : null,
                onTap: () => Navigator.pop(ctx, option),
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (chosen != null && chosen != current) {
    await onChanged(chosen);
  }
}

class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    this.active = true,
    required this.controller,
    this.updateController,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.language = AppLanguage.zh,
    this.onLanguageChanged,
  });
  final bool active;
  final MobileController controller;
  final UpdateController? updateController;
  final AppThemeMode themeMode;
  final Future<void> Function(AppThemeMode) onThemeModeChanged;
  final AppLanguage language;
  final Future<void> Function(AppLanguage)? onLanguageChanged;
  @override
  State<SettingsTab> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsTab> {
  MobileController get c => widget.controller;
  final url = TextEditingController(),
      token = TextEditingController(),
      endpoint = TextEditingController(),
      key = TextEditingController(),
      agent = TextEditingController(),
      triage = TextEditingController();
  bool busy = false, hasKey = false, managed = false, clearKey = false;
  String engine = 'opencode', message = '';
  final engines = const {
    'opencode': 'OpenCode',
    'codex': 'Codex',
    'antigravity': 'Antigravity',
    'claude': 'Claude Code',
    'cursor': 'Cursor',
    'api': 'API Key · OpenCode',
  };
  @override
  void initState() {
    super.initState();
    c.addListener(changed);
    changed();
  }

  bool expandConnection = false;
  bool modelsOpen = false;
  bool initialized = false;
  @override
  void didUpdateWidget(SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) refreshSettings();
  }

  void refreshSettings() {
    if (!modelsOpen || dirty || busy || !c.isConfigured) return;
    final token = c.token;
    unawaited(
      run(() async {
        final data = await c.callHost('config');
        if (mounted && !dirty && token == c.token) load(data);
      }),
    );
  }

  void changed() {
    if (!initialized && c.bootstrapped) {
      initialized = true;
      c.savedHosts().then((list) {
        if (mounted) setState(() => known = list);
      });
      url.text = c.config.baseUrl;
      if (widget.active) refreshSettings();
    }
  }

  @override
  void dispose() {
    c.removeListener(changed);
    for (final f in [url, token, endpoint, key, agent, triage]) {
      f.dispose();
    }
    super.dispose();
  }

  void load(Map<String, dynamic> data) {
    if (!mounted) return;
    if (data['managed'] is! bool ||
        data['hasKey'] is! bool ||
        [
          'endpoint',
          'agent',
          'triage',
          'engine',
        ].any((key) => data[key] is! String)) {
      throw '主机返回的设置不完整，请检查主机版本后重新加载。';
    }
    setState(() {
      savedEndpoint = endpoint.text = data['endpoint'];
      agent.text = data['agent'];
      triage.text = data['triage'];
      engine = data['engine'];
      if (connectedUrl != c.config.baseUrl || !hasKey) expandConnection = false;
      hasKey = data['hasKey'];
      managed = data['managed'];
      connectedUrl = c.config.baseUrl;
      dirty = showKey = false;
      clearKey = false;
      key.clear();
    });
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await fn();
    } catch (e) {
      message = e.toString();
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (message.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(uiMessage(context, message))),
          );
        }
      }
    }
  }

  Future<void> choose(TextEditingController field, String title) async {
    final data = field == agent && engine != 'api'
        ? await c.callHost('native', {'engine': engine})
        : await c.callHost('models', {
            'endpoint': endpoint.text,
            'key': key.text,
          });
    final names = List<String>.from(data['models']);
    if (!mounted) return;
    if (names.isEmpty) throw '服务商未返回模型，请手动输入模型 ID';
    var search = '';
    final other = field == triage ? agent : triage;
    final picked = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) {
          final filtered = names
              .where((e) => e.toLowerCase().contains(search))
              .toList();
          final p = AppPalette.of(context);
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                0,
                18,
                MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: FractionallySizedBox(
                heightFactor: .78,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr(context, '关闭'),
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: tr(context, '搜索模型'),
                      ),
                      onChanged: (v) =>
                          update(() => search = v.trim().toLowerCase()),
                    ),
                    const SizedBox(height: 10),
                    if (filtered.isEmpty) Text(tr(context, '没有匹配的模型')),
                    Expanded(
                      child: ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final m = filtered[i];
                          final used = modelId(m) == modelId(other.text);
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                            ),
                            title: Text(m),
                            enabled: !used,
                            subtitle: used
                                ? Text(tr(context, '另一模型已使用'))
                                : null,
                            trailing: m == field.text
                                ? Icon(Icons.check, color: p.accent)
                                : null,
                            onTap: () => Navigator.pop(context, m),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (picked != null && mounted) {
      field.text = picked;
      markDirty(picked);
    }
  }

  Future<void> save() async {
    String id(String v) => v.trim().toLowerCase().split('/').last;
    if (id(agent.text).isNotEmpty && id(agent.text) == id(triage.text)) {
      throw '请为初筛和 Agent 选择不同的模型';
    }
    load(
      await c.callHost('save', {
        'engine': engine,
        'agent': agent.text,
        'triage': triage.text,
        'endpoint': endpoint.text,
        'key': key.text,
        'clearKey': clearKey,
      }),
    );
    message = '已保存。新设置从下一轮生效。';
  }

  bool editHost = false, adding = false;
  Future<bool> confirmForget(String url) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, '移除已保存的连接？')),
          content: Text(tr(ctx, '再次连接 {0} 时需要重新输入令牌。', [url])),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(ctx, '取消')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(ctx, '移除')),
            ),
          ],
        ),
      ) ??
      false;
  List<String> known = [];
  String savedEndpoint = '';
  Future<void> manageHosts() async {
    if (dirty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, '模型设置尚未保存')),
          content: Text(tr(ctx, '切换或断开主机后，当前的修改会丢失。')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(ctx, '返回')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(ctx, '继续管理主机')),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    final list = await c.savedHosts();
    if (!mounted) return;
    setState(() {
      known = list;
      adding = false;
      editHost = true;
      url.text = c.config.baseUrl;
      token.clear();
    });
  }

  Future<void> switchTo(String target) async {
    final cred = await c.savedCredential(target);
    if (!mounted) return;
    url.text = target;
    await connect(credential: cred);
  }

  Future<void> pickProvider() async {
    final selected = await chooseProvider(context, endpoint.text);
    if (!mounted || selected == null || selected == endpoint.text) return;
    setState(() {
      endpoint.text = selected;
      key.clear();
      dirty = true;
      clearKey = false;
    });
  }

  bool showKey = false;
  bool showToken = false;
  String? connectedUrl;
  bool dirty = false;
  String modelId(String s) => s.trim().toLowerCase().split('/').last;
  bool get duplicate =>
      agent.text.trim().isNotEmpty &&
      modelId(agent.text) == modelId(triage.text);
  void markDirty(String _) => setState(() => dirty = true);

  Future<void> pairFrom(bool camera) async {
    String? raw;
    try {
      raw = camera
          ? await const MethodChannel('yourradar/vault')
                .invokeMethod<String>('scanPair')
          : (await Clipboard.getData('text/plain'))?.text;
    } on PlatformException catch (e) {
      throw e.message ?? '无法拍码';
    }
    if (!mounted || camera && raw == null) return;
    final invite = Uri.tryParse(raw?.trim() ?? '');
    final host = Uri.tryParse(invite?.queryParameters['host'] ?? '');
    if (invite?.scheme != 'yourradar' ||
        invite?.host != 'pair' ||
        host == null ||
        host.scheme != 'https' ||
        host.userInfo.isNotEmpty ||
        !host.host.endsWith('.ts.net') ||
        invite!.fragment.isEmpty) {
      throw '请使用电脑「主机连接」生成的邀请';
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, '连接到这台主机？')),
        content: Text(host.authority),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, '连接')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse('${host.origin}/v1/pair'))
        ..followRedirects = false
        ..body = jsonEncode({'code': invite.fragment});
      final response = await http.Response.fromStream(
        await client.send(req).timeout(const Duration(seconds: 12)),
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw '邀请已失效，请重新生成';
      final credential = jsonDecode(response.body)['token'] as String;
      if (!mounted) return;
      url.text = host.origin;
      await connect(credential: credential);
    } on String {
      rethrow;
    } catch (_) {
      throw '连接失败，请确认两台设备均在线且已登录 Tailscale';
    } finally {
      client.close();
    }
  }

  Future<void> connect({String? credential}) async {
    final result = await c.saveConnection(
      baseUrl: url.text.trim(),
      token:
          credential ??
          (token.text.isEmpty && url.text.trim() == c.config.baseUrl
              ? c.token
              : token.text),
      persistToken: true,
    );
    if (!mounted) return;
    if (!result.ok) throw result.message;
    token.clear();
    showToken = false;
    editHost = adding = false;
    hasKey = managed = showKey = dirty = clearKey = false;
    connectedUrl = null;
    for (final field in [agent, triage, key, endpoint]) {
      field.clear();
    }
    message = result.sealedInKeystore ? '已连接主机' : '已连接，本次关闭后需重新连接';
  }

  Widget field(
    TextEditingController f,
    String name,
    String hint, {
    bool enabled = true,
    bool hidden = false,
    Widget? suffix,
  }) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          name,
          style: TextStyle(
            color: p.ink,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 7),
        TextField(
          controller: f,
          enabled: enabled && !busy,
          obscureText: hidden,
          onChanged: (f == url || f == token)
              ? null
              : (v) {
                  if (f == endpoint) key.clear();
                  markDirty(v);
                },
          style: TextStyle(fontSize: 14, color: p.ink),
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(hintText: hint, suffixIcon: suffix),
        ),
      ],
    );
  }

  Widget reveal(bool visible, VoidCallback tap) => IconButton(
    tooltip: tr(context, visible ? '隐藏' : '显示'),
    onPressed: tap,
    icon: Icon(
      visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      size: 19,
    ),
  );
  Widget picker(TextEditingController f, String name) {
    final loc = l10n(context);
    return IconButton(
      tooltip: loc.text('选择{0}', [name]),
      onPressed: busy ? null : () => run(() => choose(f, name)),
      icon: const Icon(Icons.unfold_more_rounded, size: 21),
    );
  }

  Widget pair(Widget a, Widget b) => LayoutBuilder(
    builder: (context, box) => box.maxWidth >= 560
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 20),
              Expanded(child: b),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [a, const SizedBox(height: 14), b],
          ),
  );

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final compact = MediaQuery.sizeOf(context).width < 820;
    Widget heading(String title, IconData icon) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Icon(icon, color: p.accent, size: 19),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.ink,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    Widget info(String s) =>
        Text(s, style: TextStyle(color: p.muted, fontSize: 13, height: 1.55));
    return ListenableBuilder(
      listenable: c,
      builder: (context, child) {
        final connected = c.isConfigured;
        final models = connected && connectedUrl == c.config.baseUrl;
        if (connected && !editHost && !modelsOpen) return _preferences(p);
        final canReturn = connected && (modelsOpen || editHost);
        void goBack() {
          FocusScope.of(context).unfocus();
          setState(() {
            if (editHost) {
              url.text = c.config.baseUrl;
              token.clear();
              editHost = adding = showToken = false;
            }
            modelsOpen = false;
            showKey = false;
          });
        }

        return PopScope(
          canPop: !widget.active || !canReturn,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && canReturn && (!busy || modelsOpen)) goBack();
          },
          child: Scaffold(
            appBar: AppBar(
              leading: canReturn
                  ? BackButton(onPressed: busy && editHost ? () {} : goBack)
                  : null,
              titleSpacing: canReturn ? 0 : 20,
              title: Text(
                loc.text(
                  modelsOpen
                      ? '模型设置'
                      : connected
                      ? '主机管理'
                      : '设置',
                ),
              ),
              actions: [
                if (!connected && widget.onLanguageChanged != null)
                  IconButton(
                    tooltip: loc.text('界面语言'),
                    onPressed: () => showLanguageSheet(
                      context,
                      widget.language,
                      widget.onLanguageChanged!,
                    ),
                    icon: const Icon(Icons.translate_rounded),
                  ),
                if (!connected) const ReadingButton(),
                if (!connected) _themeButton(p),
              ],
            ),
            body: Column(
              children: [
                if (busy) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 20 : 32,
                      22,
                      compact ? 20 : 32,
                      24,
                    ),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!connected || editHost) ...[
                            heading(loc.text('连接主机'), Icons.dns_outlined),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () => run(() => pairFrom(true)),
                                    icon: const Icon(
                                      Icons.qr_code_scanner,
                                      size: 18,
                                    ),
                                    label: Text(
                                      loc.text('扫码连接'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: busy
                                        ? null
                                        : () => run(() => pairFrom(false)),
                                    child: Text(
                                      loc.text('粘贴邀请'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            info(
                              loc.text('在电脑上打开「设置 → 主机连接」，扫码或粘贴邀请即可连接。'),
                            ),
                            const SizedBox(height: 16),
                            if (connected || known.isNotEmpty) ...[
                              for (final host in known)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.dns_outlined,
                                    color: p.accent,
                                  ),
                                  title: Text(
                                    host,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap:
                                      busy ||
                                          connected && host == c.config.baseUrl
                                      ? null
                                      : () => run(() => switchTo(host)),
                                  trailing:
                                      connected && host == c.config.baseUrl
                                      ? Text(
                                          loc.text('当前'),
                                          style: TextStyle(color: p.accent),
                                        )
                                      : IconButton(
                                          tooltip: loc.text('移除主机'),
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                          ),
                                          onPressed: busy
                                              ? null
                                              : () => run(() async {
                                                  if (!await confirmForget(
                                                        host,
                                                      ) ||
                                                      !mounted) {
                                                    return;
                                                  }
                                                  await c.forgetHost(host);
                                                  if (mounted) {
                                                    setState(
                                                      () => known.remove(host),
                                                    );
                                                  }
                                                }),
                                        ),
                                ),
                              TextButton.icon(
                                onPressed: busy
                                    ? null
                                    : () => setState(() {
                                        adding = true;
                                        url.clear();
                                        token.clear();
                                        showToken = false;
                                      }),
                                icon: const Icon(Icons.add),
                                label: Text(loc.text('添加主机')),
                              ),
                            ],
                            info(
                              loc.text('填写局域网或 Tailscale 的 HTTPS 地址，以及主机启动时显示的访问令牌。'),
                            ),
                            const SizedBox(height: 16),
                            pair(
                              field(url, loc.text('服务地址'), 'https://…'),
                              field(
                                token,
                                loc.text('访问令牌'),
                                loc.text('粘贴主机令牌'),
                                hidden: !showToken,
                                suffix: reveal(
                                  showToken,
                                  () => setState(() => showToken = !showToken),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (connected && !adding)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            if (!await confirmForget(
                                                  c.config.baseUrl,
                                                ) ||
                                                !mounted) {
                                              return;
                                            }
                                            await c.clearToken();
                                            known = await c.savedHosts();
                                            if (!mounted) return;
                                            setState(() {
                                              for (final f in [
                                                token,
                                                key,
                                                agent,
                                                triage,
                                                endpoint,
                                              ]) {
                                                f.clear();
                                              }
                                              editHost = dirty = showToken =
                                                  showKey = managed = hasKey =
                                                      false;
                                              connectedUrl = null;
                                            });
                                          },
                                    child: Text(
                                      loc.text('断开连接'),
                                      style: TextStyle(color: p.coral),
                                    ),
                                  ),
                                if (connected)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => setState(() {
                                            url.text = c.config.baseUrl;
                                            token.clear();
                                            editHost = false;
                                          }),
                                    child: Text(loc.text('取消')),
                                  ),
                                FilledButton(
                                  onPressed: busy ? null : () => run(connect),
                                  child: Text(
                                    loc.text(
                                      connected && !adding ? '重新连接' : '验证并连接',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (!connected) ...[
                              const Divider(height: 40),
                              heading(loc.text('模型设置'), Icons.tune_rounded),
                              info(
                                loc.text(
                                  '连接后可分别选择初筛模型和 Agent 模型。两者可以共用一个 API 地址和密钥。',
                                ),
                              ),
                              if (widget.onLanguageChanged != null) ...[
                                const Divider(height: 36),
                                _languageTile(p),
                              ],
                              if (widget.updateController != null) ...[
                                const Divider(height: 24),
                                _updateTile(p, widget.updateController!),
                              ],
                            ],
                          ] else if (!models && !busy) ...[
                            TextButton(
                              onPressed: refreshSettings,
                              child: Text(loc.text('重新加载配置')),
                            ),
                          ] else if (models) ...[
                            if (hasKey)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.key_outlined,
                                  color: clearKey ? p.muted : p.emerald,
                                ),
                                title: Text(loc.text('共享 API 连接')),
                                subtitle: Text(
                                  '${Uri.tryParse(endpoint.text)?.host ?? ""} · ${loc.text(managed ? "由主机管理" : "密钥已保存")}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Icon(
                                  expandConnection
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                ),
                                onTap: () => setState(
                                  () => expandConnection = !expandConnection,
                                ),
                              )
                            else
                              heading(loc.text('共享 API 连接'), Icons.key_outlined),
                            if (!hasKey || expandConnection) ...[
                              OutlinedButton(
                                onPressed: managed || busy
                                    ? null
                                    : pickProvider,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        loc.text('选择服务商'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    for (final item in providers.take(4))
                                      Padding(
                                        padding: const EdgeInsets.only(left: 7),
                                        child: providerLogo(context, item.$1),
                                      ),
                                    const Icon(Icons.chevron_right, size: 18),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              pair(
                                field(
                                  endpoint,
                                  loc.text('API 地址'),
                                  loc.text('兼容接口基础地址'),
                                  enabled: !managed,
                                ),
                                field(
                                  key,
                                  loc.text('API Key'),
                                  managed
                                      ? loc.text('由主机管理')
                                      : hasKey && savedEndpoint == endpoint.text
                                      ? loc.text('已保存 · 留空沿用')
                                      : loc.text('输入密钥'),
                                  enabled: !managed,
                                  hidden: !showKey,
                                  suffix: managed
                                      ? null
                                      : reveal(
                                          showKey,
                                          () => setState(
                                            () => showKey = !showKey,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              info(
                                loc.text('初筛和 API 模式的 Agent 共用这组凭据。更换地址时请重新输入密钥。'),
                              ),
                              if (hasKey && !managed)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () => setState(() {
                                      clearKey = !clearKey;
                                      dirty = true;
                                      if (clearKey) key.clear();
                                    }),
                                    icon: Icon(
                                      clearKey
                                          ? Icons.undo
                                          : Icons.delete_outline,
                                      size: 17,
                                    ),
                                    label: Text(
                                      loc.text(
                                        clearKey ? '将于保存后移除密钥 · 撤销' : '移除密钥',
                                      ),
                                      style: TextStyle(color: p.coral),
                                    ),
                                  ),
                                ),
                            ],
                            const Divider(height: 34),
                            heading(loc.text('初筛'), Icons.filter_alt_outlined),
                            field(
                              triage,
                              loc.text('初筛模型'),
                              loc.text('选择模型或输入 ID'),
                              suffix: picker(triage, loc.text('初筛模型')),
                            ),
                            const SizedBox(height: 8),
                            info(loc.text('用于批量筛选新闻和翻译。留空时仅采集。')),
                            const Divider(height: 34),
                            heading(
                              loc.text('研究与对话'),
                              Icons.chat_bubble_outline_rounded,
                            ),
                            pair(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    loc.text('Agent 接入方式'),
                                    style: TextStyle(
                                      color: p.ink,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: busy
                                        ? null
                                        : () async {
                                            final v = await showModalBottomSheet<String>(
                                              context: context,
                                              useSafeArea: true,
                                              showDragHandle: true,
                                              builder: (ctx) => SafeArea(
                                                child: ListView(
                                                  shrinkWrap: true,
                                                  children: [
                                                    for (final item
                                                        in engines.entries)
                                                      ListTile(
                                                        leading: Icon(
                                                          item.key == 'api'
                                                              ? Icons
                                                                    .key_outlined
                                                              : Icons
                                                                    .terminal_rounded,
                                                        ),
                                                        title: Text(
                                                          l10n(ctx).engineLabel(
                                                            item.key,
                                                          ),
                                                        ),
                                                        subtitle: Text(
                                                          tr(
                                                            ctx,
                                                            item.key == 'api'
                                                                ? '使用共享 API 连接'
                                                                : '使用主机上的 CLI 登录',
                                                          ),
                                                        ),
                                                        trailing:
                                                            item.key == engine
                                                            ? Icon(
                                                                Icons.check,
                                                                color: p.accent,
                                                              )
                                                            : null,
                                                        onTap: () =>
                                                            Navigator.pop(
                                                              ctx,
                                                              item.key,
                                                            ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            );
                                            if (mounted &&
                                                v != null &&
                                                v != engine) {
                                              setState(() {
                                                engine = v;
                                                agent.clear();
                                                dirty = true;
                                              });
                                            }
                                          },
                                    child: InputDecorator(
                                      decoration: const InputDecoration(
                                        suffixIcon: Icon(Icons.expand_more),
                                      ),
                                      child: Text(
                                        loc.engineLabel(engine),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              field(
                                agent,
                                loc.text('Agent 模型'),
                                loc.text(
                                  engine == 'opencode'
                                      ? '选择模型或填 provider/model'
                                      : '选择模型或输入 ID',
                                ),
                                suffix: picker(agent, loc.text('Agent 模型')),
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (duplicate)
                              Text(
                                loc.text('请为初筛和 Agent 选择不同的模型。'),
                                style: TextStyle(color: p.coral),
                              )
                            else
                              info(
                                loc.text(
                                  engine == 'api'
                                      ? '使用上方共享连接，通过 OpenCode 运行。'
                                      : '使用主机上的原生登录。留空时暂停 Agent 执行。',
                                ),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (models && !editHost)
                  SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: p.hairline)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: info(
                              loc.text(
                                duplicate
                                    ? '模型重复'
                                    : dirty
                                    ? '有未保存的更改'
                                    : '设置已同步',
                              ),
                            ),
                          ),
                          FilledButton(
                            onPressed: duplicate || busy || !dirty
                                ? null
                                : () => run(save),
                            child: Text(loc.text('保存设置')),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _toggleNight(AppPalette p) => widget.onThemeModeChanged(
    p.isDark ? AppThemeMode.paper : AppThemeMode.dark,
  );
  Widget _themeButton(AppPalette p) => IconButton(
    tooltip: tr(context, p.isDark ? '切换到日间模式' : '切换到夜间模式'),
    onPressed: () => _toggleNight(p),
    icon: Icon(p.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
  );

  Widget _languageTile(AppPalette p) {
    final loc = l10n(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      minTileHeight: 54,
      leading: Icon(Icons.translate_rounded, color: p.secondary, size: 23),
      title: Text(
        loc.text('界面语言'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: p.ink,
          fontSize: 17,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            loc.languageOptionLabel(widget.language),
            style: TextStyle(color: p.secondary, fontSize: 14),
          ),
          Icon(Icons.chevron_right_rounded, size: 21, color: p.muted),
        ],
      ),
      onTap: widget.onLanguageChanged == null
          ? null
          : () => showLanguageSheet(
              context,
              widget.language,
              widget.onLanguageChanged!,
            ),
    );
  }

  Widget _preferences(AppPalette p) {
    final loc = l10n(context);
    Widget entry(
      String name,
      IconData icon,
      VoidCallback open, {
      Widget? end,
      String? note,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      minTileHeight: 54,
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: p.ink,
          fontSize: 17,
          fontWeight: FontWeight.w500,
        ),
      ),
      leading: Icon(icon, color: p.secondary, size: 23),
      trailing:
          end ?? Icon(Icons.chevron_right_rounded, size: 21, color: p.muted),
      subtitle: note == null
          ? null
          : Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.muted, fontSize: 14),
            ),
      onTap: open,
    );
    return Scaffold(
      appBar: ReadingHeader(loc.text('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 8),
        children: [
          ListTile(
            leading: const BookMark(size: 38),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 6,
            ),
            title: Text(
              loc.text('关于我'),
              style: TextStyle(
                color: p.ink,
                fontSize: 21,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              loc.text('个人背景与阅读偏好'),
              style: TextStyle(color: p.muted, fontSize: 14),
            ),
            trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ProfilePage(c)),
            ),
          ),
          const Divider(height: 16),
          entry(loc.text('阅读排版'), Icons.text_fields, () => readingPanel(context)),
          entry(
            loc.text('夜间模式'),
            Icons.dark_mode_outlined,
            () => _toggleNight(p),
            end: Tooltip(
              message: loc.text(p.isDark ? '切换到日间模式' : '切换到夜间模式'),
              child: Switch.adaptive(
                value: p.isDark,
                onChanged: (_) => _toggleNight(p),
                activeTrackColor: p.ink,
                activeThumbColor: p.canvas,
              ),
            ),
          ),
          if (widget.onLanguageChanged != null) _languageTile(p),
          const Divider(height: 16),
          entry(
            loc.text('我的收藏'),
            Icons.bookmarks_outlined,
            () => library(context, c),
          ),
          Tooltip(
            message: loc.text('运行统计'),
            child: entry(
              loc.text('运行统计'),
              Icons.bar_chart_rounded,
              () => statistics(context, c),
            ),
          ),
          const Divider(height: 16),
          entry(
            loc.text('主机管理'),
            Icons.computer_outlined,
            manageHosts,
            note: Uri.tryParse(c.config.baseUrl)?.authority,
            end: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 8,
                  color: c.homeError == null ? p.emerald : p.coral,
                ),
                const SizedBox(width: 7),
                Text(
                  loc.text(c.homeError == null ? '已连接' : '同步失败'),
                  style: TextStyle(color: p.secondary, fontSize: 14),
                ),
                Icon(Icons.chevron_right_rounded, size: 21, color: p.muted),
              ],
            ),
          ),
          entry(loc.text('模型设置'), Icons.tune_rounded, () {
            setState(() => modelsOpen = true);
            refreshSettings();
          }, note: loc.text(dirty ? '有未保存的更改' : '初筛与对话')),
          if (widget.updateController != null) ...[
            const Divider(height: 24),
            _updateTile(p, widget.updateController!),
          ],
        ],
      ),
    );
  }

  String _updateSubtitle(BuildContext context, UpdateController u) {
    final loc = l10n(context);
    if (u.checking) return loc.text('正在检查更新…');
    if (u.hasUnignoredUpdate) {
      return loc.text('发现新版本 v{0} · 当前 v{1}', [
        u.result!.latestVersion,
        u.currentVersion,
      ]);
    }
    if (u.hasUpdate) {
      return loc.text('v{0}（已忽略）· 当前 v{1}', [
        u.result!.latestVersion,
        u.currentVersion,
      ]);
    }
    return switch (u.result?.status) {
      UpdateStatus.upToDate => loc.text('已是最新版本 · v{0}', [u.currentVersion]),
      UpdateStatus.offline => loc.text('网络不可用 · v{0}', [u.currentVersion]),
      UpdateStatus.error => loc.text('检查失败 · v{0}', [u.currentVersion]),
      _ => loc.text('当前 v{0}', [u.currentVersion]),
    };
  }

  Future<void> _handleUpdateTap(UpdateController u) async {
    if (u.checking) return;
    if (u.hasUnignoredUpdate) {
      await showUpdateSheet(context, u);
      return;
    }
    final res = await u.checkForUpdates(manual: true);
    if (!mounted) return;
    if (res.status == UpdateStatus.updateAvailable) {
      await showUpdateSheet(context, u);
      return;
    }
    final loc = l10n(context);
    final text = switch (res.status) {
      UpdateStatus.upToDate => loc.text('已是最新版本 (v{0})', [res.currentVersion]),
      UpdateStatus.offline => loc.text('网络不可用，未能检查更新'),
      _ =>
        res.error != null
            ? loc.message(res.error!)
            : loc.text('检查更新失败，请稍后再试'),
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _updateTile(AppPalette p, UpdateController u) {
    final loc = l10n(context);
    return ListenableBuilder(
      listenable: u,
      builder: (_, _) {
        final trailing =
            u.checking
                ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : u.hasUnignoredUpdate
                ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: p.amber),
                    const SizedBox(width: 7),
                    Text(
                      loc.text('有新版'),
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 21, color: p.muted),
                  ],
                )
                : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      loc.text('检查'),
                      style: TextStyle(color: p.secondary, fontSize: 14),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 21, color: p.muted),
                  ],
                );
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 4,
          ),
          minTileHeight: 62,
          leading: Icon(
            Icons.system_update_outlined,
            color: p.secondary,
            size: 23,
          ),
          title: Text(
            loc.text('版本更新'),
            style: TextStyle(
              color: p.ink,
              fontSize: 17,
              fontWeight: FontWeight.w500,
            ),
          ),
          subtitle: Text(
            _updateSubtitle(context, u),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: p.muted, fontSize: 14),
          ),
          trailing: trailing,
          onTap: () => _handleUpdateTap(u),
        );
      },
    );
  }
}

// Keep the newest reply visible while the keyboard or composer changes height.
// Leave the scroll offset alone when the reader is looking at earlier messages.
class _ConversationPhysics extends ScrollPhysics {
  const _ConversationPhysics({super.parent});
  @override
  _ConversationPhysics applyTo(ScrollPhysics? ancestor) =>
      _ConversationPhysics(parent: buildParent(ancestor));
  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (!isScrolling &&
        oldPosition.viewportDimension != newPosition.viewportDimension &&
        oldPosition.extentAfter <= 1 &&
        !oldPosition.outOfRange) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

class ChatTab extends StatefulWidget {
  const ChatTab({
    super.key,
    required this.controller,
    this.article,
    this.active = true,
    this.onConfig,
  });
  final VoidCallback? onConfig;
  final MobileController controller;
  final String? article;
  final bool active;
  @override
  State<ChatTab> createState() => _ChatState();
}

class _ChatState extends State<ChatTab> {
  final input = TextEditingController();
  final scroll = ScrollController();
  List<dynamic> turns = [];
  Timer? timer;
  String error = '', lastToken = '';
  final focus = FocusNode();
  String effort = 'auto';
  bool sending = false, loading = false;
  int sequence = 0;
  MobileController get c => widget.controller;
  @override
  void initState() {
    super.initState();
    c.addListener(check);
    check();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => load());
  }

  @override
  void didUpdateWidget(ChatTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) unawaited(load());
  }

  String lastUrl = "";
  void check() {
    if (lastToken != c.token || lastUrl != c.config.baseUrl) {
      lastUrl = c.config.baseUrl;
      input.clear();
      _expandedTools.clear();
      sequence++;
      sending = loading = false;
      lastToken = c.token;
      setState(() {
        turns = [];
        error = '';
      });
      unawaited(load());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    c.removeListener(check);
    scroll.dispose();
    focus.dispose();
    input.dispose();
    super.dispose();
  }

  final Set<Object> _expandedTools = {};

  static bool _isActiveStatus(dynamic status) =>
      status == 'running' || status == 'queued';

  static bool _canStopTurn(dynamic row) =>
      row is Map &&
      (row['status'] == 'running' ||
          (row['status'] == 'queued' && row['source'] == 'user'));

  static String _convergeToolStatus(dynamic rawToolStatus, String turnStatus) {
    final s = (rawToolStatus ?? '').toString();
    if (!_isActiveStatus(turnStatus) &&
        (s == 'running' || s == 'pending' || s == 'queued')) {
      return turnStatus == 'cancelled' ? 'cancelled' : 'interrupted';
    }
    return s;
  }

  static List<Map<String, dynamic>> _extractTools(dynamic activity) {
    if (activity is! Map) return const [];
    final raw = activity['tools'];
    final out = <Map<String, dynamic>>[];
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.value is Map) {
          final item = Map<String, dynamic>.from(entry.value as Map);
          item.putIfAbsent('id', () => entry.key.toString());
          out.add(item);
        }
      }
    } else if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          out.add(Map<String, dynamic>.from(item));
        }
      }
    }
    return out;
  }

  static String _toolLabel(Map<String, dynamic> tool, AppLocalizations loc) {
    for (final k in const [
      'summary',
      'title',
      'label',
      'name',
      'tool',
      'command',
    ]) {
      final v = tool[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return loc.text('工具调用');
  }

  Widget _buildToolsCue(
    BuildContext context,
    AppPalette p,
    Object turnKey,
    List<Map<String, dynamic>> tools,
    String turnStatus,
  ) {
    final loc = l10n(context);
    var doneCount = 0;
    var errorCount = 0;
    var interruptedCount = 0;
    var runningCount = 0;
    for (final t in tools) {
      final st = _convergeToolStatus(t['status'], turnStatus);
      if (st == 'done') {
        doneCount++;
      } else if (st == 'error' || st == 'failed') {
        errorCount++;
      } else if (st == 'interrupted') {
        interruptedCount++;
      } else if (st == 'running') {
        runningCount++;
      }
    }
    final expanded = _expandedTools.contains(turnKey);
    final parts = <String>[loc.plural('调用了 {0} 次工具', tools.length)];
    if (runningCount > 0) {
      parts.add(loc.plural('{0} 项进行中', runningCount));
    }
    if (turnStatus == 'interrupted' && doneCount > 0) {
      parts.add(loc.plural('已完成 {0} 项', doneCount));
    }
    if (interruptedCount > 0) {
      parts.add(loc.plural('{0} 项已中断', interruptedCount));
    }
    if (errorCount > 0) {
      parts.add(loc.plural('{0} 次失败', errorCount));
    }
    final hasAlert = interruptedCount > 0 || errorCount > 0;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.sidebar,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.hairline, width: .8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                if (expanded) {
                  _expandedTools.remove(turnKey);
                } else {
                  _expandedTools.add(turnKey);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      hasAlert
                          ? Icons.warning_amber_rounded
                          : Icons.layers_outlined,
                      size: 15,
                      color: hasAlert ? p.coral : p.muted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        parts.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: hasAlert ? p.coral : p.secondary,
                        ),
                      ),
                    ),
                    Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 17,
                      color: p.muted,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 0, 11, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: p.hairline),
                    const SizedBox(height: 6),
                    for (final t in tools)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2.5),
                        child: Builder(
                          builder: (_) {
                            final st = _convergeToolStatus(
                              t['status'],
                              turnStatus,
                            );
                            final stateText = loc.text(switch (st) {
                              'running' => '进行中',
                              'done' => '完成',
                              'error' || 'failed' => '失败',
                              'interrupted' => '已中断',
                              'cancelled' => '已停止',
                              _ => '等待中',
                            });
                            final stateColor = switch (st) {
                              'error' || 'failed' || 'interrupted' => p.coral,
                              'done' => p.emerald,
                              _ => p.muted,
                            };
                            return Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _toolLabel(t, loc),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: p.ink,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  stateText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: stateColor,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> load([String action = 'history']) async {
    if (!c.isConfigured || sending || action == 'history' && loading) return;
    if (action == 'history' &&
        !widget.active &&
        !turns.any((row) => row is Map && _isActiveStatus(row['status']))) {
      return;
    }
    final token = c.token;
    final send = action == 'send';
    final text = input.text.trim();
    if (send && text.isEmpty) return;
    if (action != 'history') setState(() => sending = true);
    final id = ++sequence;
    loading = true;
    try {
      final payload = await c.callHost(
        action,
        send
            ? {
                'effort': effort,
                'text': widget.article == null
                    ? text
                    : '[${widget.article}] $text',
              }
            : {},
      );
      if (!mounted || token != c.token || id != sequence) return;
      final next = payload['turns'] is List
          ? payload['turns'] as List
          : const [];
      if (send && input.text.trim() == text) input.clear();
      if (next.isNotEmpty) {
        final last = next.last;
        final lastStatus = last is Map ? last['status'] : null;
        final prev = turns.isNotEmpty ? turns.last : null;
        final prevId = prev is Map ? prev['id'] : null;
        final prevStatus = prev is Map ? prev['status'] : null;
        if ((lastStatus == 'done' || lastStatus == 'interrupted') &&
            (turns.isEmpty ||
                prevId != last['id'] ||
                prevStatus != lastStatus)) {
          unawaited(c.refreshHome());
        }
      }
      if (send || jsonEncode(next) != jsonEncode(turns) || error.isNotEmpty) {
        final follow =
            send || !scroll.hasClients || scroll.position.extentAfter < 90;
        setState(() {
          turns = next;
          error = '';
        });
        if (follow) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && scroll.hasClients) {
              scroll.jumpTo(scroll.position.maxScrollExtent);
            }
          });
        }
      }
    } catch (e) {
      if (mounted && id == sequence) setState(() => error = e.toString());
    } finally {
      if (id == sequence) loading = false;
      if (mounted && id == sequence && action != 'history') {
        setState(() => sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final canStop = turns.any(_canStopTurn);
    final article = widget.article;
    final levels = {
      'auto': loc.text('自动'),
      'low': loc.text('低'),
      'medium': loc.text('中'),
      'high': loc.text('高'),
    };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
            load('send'),
      },
      child: Scaffold(
        backgroundColor: p.canvas,
        appBar: ReadingHeader(
          loc.text(article == null ? '对话' : '继续追问'),
          actions: [
            if (article != null)
              IconButton(
                tooltip: loc.text('返回文章'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            if (canStop)
              TextButton.icon(
                onPressed: sending ? null : () => load('stop'),
                icon: const Icon(Icons.stop_circle_outlined),
                label: Text(loc.text('停止')),
              ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, bounds) {
            final compact = bounds.maxHeight < 375;
            return SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: Column(
                    children: [
                      if (article != null && bounds.maxHeight >= 236)
                        Container(
                          width: double.infinity,
                          margin: EdgeInsets.fromLTRB(
                            20,
                            compact ? 6 : 12,
                            20,
                            4,
                          ),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(color: p.ink, width: 2),
                            ),
                          ),
                          child: Text(
                            article.replaceFirst(RegExp(r'^.*? · '), ''),
                            maxLines: compact ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.accent, height: 1.55),
                          ),
                        ),
                      if (error.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.all(compact ? 6 : 12),
                          child: Text(
                            loc.message(error),
                            maxLines: compact ? 1 : 4,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.coral),
                          ),
                        ),
                      Expanded(
                        child: !c.isConfigured
                            ? QuietPage(
                                title: loc.text('连接后开始对话'),
                                body: loc.text('主机上的 Agent 会在这里回复你的问题。'),
                                label: loc.text('前往设置'),
                                action:
                                    widget.onConfig ??
                                    () => Navigator.maybePop(context),
                              )
                            : turns.isEmpty
                            ? LayoutBuilder(
                                builder: (context, box) => SingleChildScrollView(
                                  physics: focus.hasFocus
                                      ? const AlwaysScrollableScrollPhysics()
                                      : null,
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight: box.maxHeight,
                                    ),
                                    child: Align(
                                      alignment: const Alignment(0, -.22),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 18,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Center(
                                              child: BookMark(size: 58),
                                            ),
                                            const SizedBox(height: 20),
                                            Text(
                                              loc.text(
                                                article == null
                                                    ? '今天想读点什么？'
                                                    : '一起读这篇报道',
                                              ),
                                              textAlign: TextAlign.center,
                                              style: reading.headline(p.ink),
                                            ),
                                            const SizedBox(height: 24),
                                            for (final q
                                                in (article == null
                                                    ? [
                                                        loc.text(
                                                          '今天有什么值得细读的报道？',
                                                        ),
                                                        loc.text(
                                                          '帮我找一条可能漏掉的消息',
                                                        ),
                                                        loc.text(
                                                          '最近追踪的事情有新进展吗？',
                                                        ),
                                                      ]
                                                    : [
                                                        loc.text('这条消息为什么重要？'),
                                                        loc.text('能找到一手来源吗？'),
                                                        loc.text('帮我继续关注这件事。'),
                                                      ]))
                                              Center(
                                                child: ConstrainedBox(
                                                  constraints:
                                                      const BoxConstraints(
                                                        maxWidth: 392,
                                                      ),
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      border: Border(
                                                        bottom: BorderSide(
                                                          color: p.hairline,
                                                          width: .7,
                                                        ),
                                                      ),
                                                    ),
                                                    child: InkWell(
                                                      onTap: () {
                                                        input.value =
                                                            TextEditingValue(
                                                              text: q,
                                                              selection:
                                                                  TextSelection.collapsed(
                                                                    offset: q
                                                                        .length,
                                                                  ),
                                                            );
                                                        focus.requestFocus();
                                                      },
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 6,
                                                              vertical: 15,
                                                            ),
                                                        child: Row(
                                                          children: [
                                                            Expanded(
                                                              child: Text(
                                                                q,
                                                                style:
                                                                    TextStyle(
                                                                      color:
                                                                          p.ink,
                                                                      fontSize:
                                                                          16,
                                                                      height:
                                                                          1.5,
                                                                    ),
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              width: 6,
                                                            ),
                                                            Icon(
                                                              Icons
                                                                  .north_west_rounded,
                                                              size: 16,
                                                              color: p.muted,
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : SelectionArea(
                                child: ListView.builder(
                                  controller: scroll,
                                  physics: const _ConversationPhysics(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 12,
                                  ),
                                  itemCount: turns.length,
                                  itemBuilder: (_, i) {
                                    final row = turns[i];
                                    final mine = row['source'] == 'user';
                                    final status =
                                        (row['status'] ?? '').toString();
                                    final reply =
                                        (row['reply'] ?? '').toString().trim();
                                    final tools = _extractTools(
                                      row['activity'],
                                    );
                                    final statusLabel = switch (status) {
                                      'queued' => loc.text('等待中'),
                                      'failed' => loc.text('请求失败'),
                                      'cancelled' => loc.text('已停止'),
                                      'interrupted' => loc.text('已中断'),
                                      _ => null,
                                    };
                                    final isAlertStatus =
                                        status == 'failed' ||
                                        status == 'interrupted';
                                    final replyText = reply.isNotEmpty
                                        ? reply
                                        : loc.text(switch (status) {
                                            'queued' => '等待执行…',
                                            'running' => '正在处理…',
                                            'interrupted' => '任务已中断',
                                            'cancelled' => '本轮已停止',
                                            'failed' => '本轮请求失败',
                                            _ => '本轮已结束',
                                          });
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (!mine)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 6,
                                            ),
                                            child: Text(
                                              loc.text(switch (row['source']) {
                                                'radar' => '初筛唤醒',
                                                'event' => '事件唤醒',
                                                _ => '定时唤醒',
                                              }),
                                              style: TextStyle(
                                                color: p.secondary,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        Align(
                                          alignment: mine
                                              ? Alignment.centerRight
                                              : Alignment.centerLeft,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: mine
                                                  ? p.accentSoft
                                                  : p.surface,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 15,
                                              vertical: 11,
                                            ),
                                            child: Text(
                                              (row['prompt'] ?? '').toString(),
                                              style: TextStyle(
                                                color: p.ink,
                                                fontSize: 15,
                                                height: 1.55,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Row(
                                          children: [
                                            const BookMark(size: 27),
                                            const SizedBox(width: 8),
                                            Text(
                                              'Rovin',
                                              style: TextStyle(
                                                color: p.secondary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (status == 'running')
                                              const Padding(
                                                padding: EdgeInsets.only(
                                                  left: 12,
                                                ),
                                                child: SizedBox.square(
                                                  dimension: 12,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 1.5,
                                                      ),
                                                ),
                                              )
                                            else if (statusLabel != null)
                                              Flexible(
                                                child: Padding(
                                                  padding: const EdgeInsets.only(
                                                    left: 10,
                                                  ),
                                                  child: Text(
                                                    statusLabel,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: isAlertStatus
                                                          ? p.coral
                                                          : p.muted,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (tools.isNotEmpty)
                                          _buildToolsCue(
                                            context,
                                            p,
                                            row['id'] ?? i,
                                            tools,
                                            status,
                                          ),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 9,
                                            bottom: 26,
                                          ),
                                          child: Text(
                                            replyText,
                                            style: TextStyle(
                                              height: 1.72,
                                              fontSize: 15,
                                              color: isAlertStatus
                                                  ? p.coral
                                                  : p.ink,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                      ),
                      if (c.isConfigured)
                        Container(
                          margin: EdgeInsets.fromLTRB(
                            16,
                            6,
                            16,
                            compact ? 6 : 14,
                          ),
                          padding: const EdgeInsets.fromLTRB(14, 4, 7, 5),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Color.lerp(p.hairline, p.ink, .16)!,
                            ),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextField(
                                controller: input,
                                focusNode: focus,
                                minLines: 1,
                                maxLines: bounds.maxHeight < 260
                                    ? 1
                                    : compact
                                    ? 2
                                    : 4,
                                keyboardAppearance: p.brightness,
                                style: TextStyle(
                                  fontSize: 16,
                                  color: p.ink,
                                  height: 1.5,
                                ),
                                textInputAction: TextInputAction.newline,
                                decoration: InputDecoration(
                                  hintText: loc.text(
                                    article == null ? '问问 Rovin…' : '继续追问…',
                                  ),
                                  hintStyle: TextStyle(
                                    color: p.muted,
                                    fontSize: 16,
                                  ),
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: const EdgeInsets.fromLTRB(
                                    3,
                                    10,
                                    6,
                                    8,
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: PopupMenuButton<String>(
                                      tooltip: loc.text('思考强度'),
                                      initialValue: effort,
                                      position: PopupMenuPosition.over,
                                      onSelected: (e) =>
                                          setState(() => effort = e),
                                      itemBuilder: (_) => [
                                        for (final item in levels.entries)
                                          PopupMenuItem(
                                            value: item.key,
                                            child: Text(
                                              loc.text('思考 · {0}', [item.value]),
                                            ),
                                          ),
                                      ],
                                      child: SizedBox(
                                        height: 48,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.psychology_outlined,
                                              color: p.secondary,
                                              size: 21,
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                loc.text('思考 · {0}', [
                                                  levels[effort],
                                                ]),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: p.secondary,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 3),
                                            Icon(
                                              Icons.expand_more,
                                              size: 18,
                                              color: p.muted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ValueListenableBuilder(
                                    valueListenable: input,
                                    builder: (_, value, _) => IconButton.filled(
                                      tooltip: loc.text('发送'),
                                      style: IconButton.styleFrom(
                                        backgroundColor: p.ink,
                                        foregroundColor: p.canvas,
                                        disabledBackgroundColor:
                                            p.selectionFill,
                                        disabledForegroundColor: p.muted,
                                      ),
                                      onPressed:
                                          sending || value.text.trim().isEmpty
                                          ? null
                                          : () => load('send'),
                                      icon: const Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 22,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class ReadingDesk extends StatelessWidget {
  const ReadingDesk({
    super.key,
    required this.controller,
    required this.reference,
    required this.builder,
  });
  final MobileController controller;
  final String reference;
  final Widget Function(Widget ask) builder;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: reading,
      builder: (_, _) => builder(
        IconButton(
          tooltip: tr(context, '追问 Agent'),
          icon: Icon(
            Icons.chat_bubble_outline_rounded,
            color: AppPalette.of(context).secondary,
            size: 22,
          ),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ChatTab(controller: controller, article: reference),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> copyArticle(BuildContext context, String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr(context, '文章已复制')),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, '复制失败，请重试'))),
      );
    }
  }
}

class CopyArticleButton extends StatelessWidget {
  const CopyArticleButton(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.copy_rounded, size: 20),
    tooltip: tr(context, '复制文章'),
    onPressed: () => copyArticle(context, text),
  );
}
