import 'package:http/http.dart' as http;

import 'personal.dart';
import 'model_role.dart';
import 'reading_options.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_api_client.dart';
import '../services/mobile_controller.dart';
import '../services/update_service.dart';
import '../theme.dart';
import 'desk.dart';
import 'update_sheet.dart';

Widget _expandSection(BuildContext context, Widget? child) => AnimatedSize(
  duration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 220),
  reverseDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 180),
  curve: Curves.easeOutCubic,
  alignment: Alignment.topCenter,
  child: child ?? const SizedBox(width: double.infinity),
);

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
                    fontWeight: option == current
                        ? FontWeight.w600
                        : FontWeight.w400,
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
    this.modelRoute = false,
    required this.controller,
    this.updateController,
    this.themeMode = AppThemeMode.paper,
    this.onThemeModeChanged,
    this.language = AppLanguage.system,
    this.onLanguageChanged,
  });
  final bool active, modelRoute;
  final MobileController controller;
  final UpdateController? updateController;
  final AppThemeMode themeMode;
  final Future<void> Function(AppThemeMode)? onThemeModeChanged;
  final AppLanguage language;
  final Future<void> Function(AppLanguage)? onLanguageChanged;
  @override
  State<SettingsTab> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsTab> {
  MobileController get c => widget.controller;
  final direct = TextEditingController();
  final url = TextEditingController(), token = TextEditingController();
  bool busy = false, reconnecting = false;
  String message = '';
  Map<String, dynamic> draft = {};
  @override
  void initState() {
    super.initState();
    modelsOpen = widget.modelRoute;
    c.addListener(changed);
    changed();
  }

  bool modelsOpen = false;
  bool initialized = false;
  @override
  void didUpdateWidget(SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) refreshSettings();
  }

  void refreshSettings() {
    if (!modelsOpen && widget.updateController != null) {
      unawaited(_readHostVersion());
    }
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
    for (final f in [url, token, direct]) {
      f.dispose();
    }
    super.dispose();
  }

  String instanceLabel = '';

  Future<void> showSelectedInstance() async {
    final selected = draft;
    final id = selected['nativeId'];
    instanceLabel = '';
    if (id == null || id == '' || selected['engine'] == 'api') return;
    try {
      final data = await c.modelCatalog('agents', const {});
      final match = (data['instances'] as List? ?? [])
          .whereType<Map>()
          .where((m) => m['id'] == id && m['engine'] == selected['engine'])
          .firstOrNull;
      if (mounted &&
          identical(draft, selected) &&
          draft['nativeId'] == id &&
          match != null) {
        setState(() => instanceLabel = match['label'] as String);
      }
    } catch (_) {
      // Keep the engine name available while the catalog is offline.
    }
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
      draft = {
        ...data,
        'savedEndpoint': data['endpoint'],
        'savedTriageEndpoint': data['triageEndpoint'],
      };
      connectedUrl = c.config.baseUrl;
      dirty = false;
    });
    unawaited(showSelectedInstance());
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
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(uiMessage(context, message))));
        }
      }
    }
  }

  Future<void> editRole(bool screen) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          ModelRoleSheet(controller: c, config: draft, screen: screen),
    );
    if (mounted && result != null) {
      setState(() {
        draft.addAll(result);
        dirty = true;
      });
      if (!screen) unawaited(showSelectedInstance());
    }
  }

  Future<void> changeContentLanguage(String? language) async {
    if (language == null || connectedUrl != c.config.baseUrl) return;
    final currentHost = connectedUrl;
    await run(() async {
      final data = await c.callHost('language', {'contentLanguage': language});
      if (!mounted || currentHost != c.config.baseUrl) return;
      if (data['contentLanguage'] != language) throw '主机返回的设置不完整，请检查主机版本后重新加载。';
      setState(() {
        // A language change must not drop pending model edits or save their keys.
        draft['contentLanguage'] = language;
        draft['contentLanguageExplicit'] = true;
      });
      message = '已保存。新设置从下一轮生效。';
    });
  }

  Future<void> save() async {
    if (!draft.containsKey('triageHasKey')) throw '请先更新电脑端，再保存独立模型设置。';
    final data = await c.callHost('save', {
      for (final k in [
        'engine',
        'agent',
        'nativeId',
        'triage',
        'endpoint',
        'key',
        'clearKey',
        'triageEndpoint',
        'triageKey',
        'clearTriageKey',
      ])
        if (draft.containsKey(k)) k: draft[k],
    });
    if (mounted) load(data);
    message = '已保存。新设置从下一轮生效。';
  }

  bool editHost = false, manualExpanded = false;
  Future<bool> confirmForget(String url) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, '移除已保存的连接？')),
          content: Text(MobileApiClient.isDirect(url) ? url : tr(ctx, '再次连接 {0} 时需要重新输入令牌。', [url])),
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
      manualExpanded = false;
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

  bool showToken = false;
  String? connectedUrl;
  bool dirty = false;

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
        invite!.fragment.isEmpty) {
      throw '请使用电脑「主机连接」生成的邀请';
    }
    if (host.scheme != 'https' ||
        host.userInfo.isNotEmpty ||
        !host.host.endsWith('.ts.net')) {
      throw '邀请需要 Tailscale HTTPS 地址（*.ts.net）。其他地址请用手动连接。';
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
    final client = c.transport;
    try {
      final req = http.Request('POST', Uri.parse('${host.origin}/v1/pair'))
        ..followRedirects = false
        ..headers['Accept-Language'] = c.acceptLanguage
        ..body = jsonEncode({'code': invite.fragment});
      final response = await http.Response.fromStream(
        await client.send(req).timeout(const Duration(seconds: 20)),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw '邀请已失效，请重新生成';
      final credential = jsonDecode(response.body)['token'] as String;
      if (!mounted) return;
      url.text = host.origin;
      await connect(credential: credential);
    } on String {
      rethrow;
    } on TimeoutException {
      throw '连接超时，请确认两台设备均已开启 Tailscale（且未被其他 VPN 占用）';
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('Failed host lookup') ||
          msg.contains('SocketException')) {
        throw '无法连接到主机，请确认手机 Tailscale 处于已连接状态（注意不能与其他 VPN 同时开启）';
      }
      throw '连接失败：$msg';
    }
  }

  Future<void> connectDirect() async {
    final address = await MobileApiClient.resolveDirect(direct.text);
    if (!mounted) return;
    await connect(credential: '', target: address);
    if (mounted) direct.clear();
  }

  Future<void> connect({String? credential, String? target}) async {
    final result = await c.saveConnection(
      baseUrl: target ?? url.text.trim(),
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
    editHost = manualExpanded = false;
    dirty = false;
    draft = {};
    connectedUrl = null;
    if (target != null) url.text = target;
    message = (target != null || result.sealedInKeystore) ? '已连接主机' : '已连接，本次关闭后需重新连接';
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
    Widget roleRow(bool screen) {
      final name = screen ? 'triage' : 'agent';
      final model = draft[name] as String? ?? '';
      final local = !screen && draft['engine'] != 'api';
      final host =
          Uri.tryParse(draft[screen ? 'triageEndpoint' : 'endpoint'] ?? '')
              ?.host ??
          '';
      final source = local
          ? (instanceLabel.isEmpty
                ? loc.engineLabel(draft['engine'])
                : instanceLabel)
          : host;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          screen
              ? Icons.filter_alt_outlined
              : Icons.chat_bubble_outline_rounded,
          color: p.accent,
        ),
        title: Text(
          loc.text(screen ? '初筛/翻译模型' : '研究与对话'),
          style: TextStyle(fontWeight: FontWeight.w600, color: p.ink),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              model.isEmpty ? loc.text('选择模型') : model,
              overflow: TextOverflow.ellipsis,
            ),
            if (source.isNotEmpty)
              Text(
                source,
                style: TextStyle(fontSize: 12, color: p.muted),
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: busy ? null : () => editRole(screen),
      );
    }

    Widget info(String s) =>
        Text(s, style: TextStyle(color: p.muted, fontSize: 13, height: 1.55));
    return ListenableBuilder(
      listenable: c,
      builder: (context, child) {
        final connected = c.isConfigured;
        final models = connected && connectedUrl == c.config.baseUrl;

        final root = connected && !editHost && !modelsOpen;
        final canReturn = connected && !root;
        final others = known.where((h) => !connected || h != c.config.baseUrl);
        final page = root
            ? 'settings'
            : modelsOpen
            ? 'models'
            : 'hosts';
        void goBack() {
          if (widget.modelRoute) {
            Navigator.pop(context);
            return;
          }
          FocusScope.of(context).unfocus();
          setState(() {
            token.clear();
            showToken = false;
            manualExpanded = false;
            editHost = modelsOpen = false;
            url.text = c.config.baseUrl;
          });
        }

        final body = root
            ? _preferences(p)
            : Scaffold(
                appBar: AppBar(
                  leading: canReturn
                      ? BackButton(
                          onPressed: busy && !modelsOpen ? () {} : goBack,
                        )
                      : null,
                  titleSpacing: canReturn ? 0 : 20,
                  title: Text(
                    loc.text(
                      modelsOpen
                          ? '模型设置'
                          : connected
                          ? '主机管理'
                          : '连接主机',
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
                  ],
                ),
                body: Column(
                  children: [
                    if (busy) const LinearProgressIndicator(minHeight: 2),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(
                          compact ? 18 : 32,
                          16,
                          compact ? 18 : 32,
                          28,
                        ),
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!connected || editHost) ...[
                                if (connected) ...[
                                  Container(
                                    decoration: BoxDecoration(
                                      color: p.sidebar,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: p.hairline,
                                        width: 0.8,
                                      ),
                                    ),
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      13,
                                      14,
                                      8,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.computer_outlined,
                                              size: 17,
                                              color: p.secondary,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: info(loc.text('当前主机')),
                                            ),
                                            if (reconnecting) ...[
                                              const SizedBox.square(
                                                dimension: 12,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 1.5,
                                                    ),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                loc.text('连接中…'),
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: p.muted,
                                                ),
                                              ),
                                            ] else ...[
                                              Icon(
                                                Icons.circle,
                                                size: 7,
                                                color: c.homeError == null
                                                    ? p.emerald
                                                    : p.coral,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                loc.text(
                                                  c.homeError == null
                                                      ? '已连接'
                                                      : '同步失败',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: c.homeError == null
                                                      ? p.emerald
                                                      : p.coral,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          Uri.tryParse(c.config.baseUrl)
                                                  ?.authority ??
                                              c.config.baseUrl,
                                          style: TextStyle(
                                            fontSize: 16,
                                            height: 1.35,
                                            fontWeight: FontWeight.w600,
                                            color: p.ink,
                                          ),
                                        ),
                                        const Divider(height: 20),
                                        Row(
                                          children: [
                                            TextButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => run(() async {
                                                      setState(
                                                        () =>
                                                            reconnecting = true,
                                                      );
                                                      try {
                                                        await c.refreshHome();
                                                        message =
                                                            c.homeError ??
                                                            '已连接主机';
                                                      } finally {
                                                        if (mounted) {
                                                          setState(
                                                            () => reconnecting =
                                                                false,
                                                          );
                                                        }
                                                      }
                                                    }),
                                              style: TextButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                minimumSize: Size.zero,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              child: Text(
                                                loc.text(
                                                  reconnecting
                                                      ? '连接中…'
                                                      : '重新连接',
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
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
                                                      known = await c
                                                          .savedHosts();
                                                      if (!mounted) return;
                                                      setState(() {
                                                        token.clear();
                                                        draft = {};
                                                        manualExpanded =
                                                            editHost = dirty =
                                                                showToken =
                                                                    false;
                                                        connectedUrl = null;
                                                      });
                                                    },
                                              style: TextButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                minimumSize: Size.zero,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              child: Text(
                                                loc.text('断开连接'),
                                                style: TextStyle(
                                                  color: p.coral,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  Text(
                                    loc.text('添加主机'),
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                field(
                                  direct,
                                  loc.text('Tailscale 同账号直连'),
                                  '100.x.x.x:8787 / my-host',
                                  suffix: IconButton(
                                    tooltip: loc.text('直连'),
                                    onPressed: busy ? null : () => run(connectDirect),
                                    icon: const Icon(Icons.arrow_forward_rounded),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                info(loc.text('主机需开启直连。扫码或粘贴邀请需 Tailscale HTTPS。')),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => run(() => pairFrom(true)),
                                        icon: const Icon(
                                          Icons.qr_code_scanner,
                                          size: 17,
                                        ),
                                        label: Text(loc.text('扫码连接')),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => run(() => pairFrom(false)),
                                        icon: const Icon(
                                          Icons.content_paste_rounded,
                                          size: 17,
                                        ),
                                        label: Text(loc.text('粘贴邀请')),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: busy
                                      ? null
                                      : () => setState(() {
                                          manualExpanded = !manualExpanded;
                                          if (manualExpanded && !connected) {
                                            url.clear();
                                            token.clear();
                                          }
                                        }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                      horizontal: 4,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.tune_rounded,
                                          size: 17,
                                          color: p.secondary,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            loc.text('手动连接'),
                                            style: TextStyle(
                                              color: p.ink,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          manualExpanded
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                          size: 19,
                                          color: p.muted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                _expandSection(
                                  context,
                                  manualExpanded
                                      ? Container(
                                          margin: const EdgeInsets.only(top: 8),
                                          padding: const EdgeInsets.all(14),
                                          decoration: BoxDecoration(
                                            color: p.sidebar,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: p.hairline,
                                              width: 0.7,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              pair(
                                                field(
                                                  url,
                                                  loc.text('服务地址'),
                                                  'https://…',
                                                ),
                                                field(
                                                  token,
                                                  loc.text('访问令牌'),
                                                  loc.text('粘贴主机令牌'),
                                                  hidden: !showToken,
                                                  suffix: reveal(
                                                    showToken,
                                                    () => setState(
                                                      () => showToken =
                                                          !showToken,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 14),
                                              Align(
                                                alignment:
                                                    Alignment.centerRight,
                                                child: FilledButton(
                                                  onPressed: busy
                                                      ? null
                                                      : () => run(connect),
                                                  child: Text(
                                                    loc.text('验证并连接'),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      : null,
                                ),
                                if (others.isNotEmpty) ...[
                                  const Divider(height: 28),
                                  Text(
                                    loc.text('其他主机'),
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  for (final host in others)
                                    ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(
                                        Icons.dns_outlined,
                                        size: 18,
                                        color: p.accent,
                                      ),
                                      title: Text(
                                        host,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.ink,
                                          fontSize: 14,
                                        ),
                                      ),
                                      onTap: busy
                                          ? null
                                          : () => run(() => switchTo(host)),
                                      trailing: IconButton(
                                        tooltip: loc.text('移除主机'),
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                          size: 18,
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
                                ],
                                if (!connected) ...[
                                  const Divider(height: 24),
                                  _styles(p),
                                  if (widget.updateController != null) ...[
                                    const Divider(height: 20),
                                    _updateTile(p, widget.updateController!),
                                  ],
                                ],
                              ] else if (!models && !busy) ...[
                                TextButton(
                                  onPressed: refreshSettings,
                                  child: Text(loc.text('重新加载配置')),
                                ),
                              ] else if (models) ...[
                                roleRow(true),
                                const Divider(height: 24),
                                roleRow(false),
                                const SizedBox(height: 16),
                                info(loc.text('两项可选不同服务商，也可以使用同一模型。')),
                                if (draft['contentLanguage'] == 'zh' || draft['contentLanguage'] == 'en') ...[
                                  const Divider(height: 24),
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(loc.text('主机内容语言')),
                                    subtitle: Text(
                                      Uri.tryParse(c.config.baseUrl)?.host ?? '',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: DropdownButton<String>(
                                      value: draft['contentLanguage'],
                                      onChanged: busy ? null : changeContentLanguage,
                                      items: [
                                        for (final language in AppLocalizations.languages)
                                          DropdownMenuItem(value: language.language.key, child: Text(language.nativeName)),
                                      ],
                                    ),
                                  ),
                                  info(loc.text('适用于本主机的初筛、翻译和定时研究。选择后立即保存，对所有设备生效。')),
                                ] else ...[
                                  info(loc.text('升级主机后可设置内容语言。旧版主机仅支持翻译成中文。')),
                                  const SizedBox(height: 12),
                                ],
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
                                  loc.text(dirty ? '有未保存的更改' : '设置已同步'),
                                ),
                              ),
                              FilledButton(
                                onPressed: busy || !dirty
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
              );
        return PopScope(
          canPop: widget.modelRoute || !widget.active || !canReturn,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && canReturn && (!busy || modelsOpen)) goBack();
          },
          child: ClipRect(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 290),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              transitionBuilder: (child, animation) {
                const depths = {'settings': 0, 'models': 1, 'hosts': 1};
                final depth = depths[(child.key as ValueKey<String>).value]!;
                final base = depth < depths[page]! || depth == 0;
                return IgnorePointer(
                  ignoring: child.key != ValueKey(page),
                  child: FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: Offset(base ? -.12 : .32, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                );
              },
              child: KeyedSubtree(key: ValueKey(page), child: body),
            ),
          ),
        );
      },
    );
  }

  Widget _styles(AppPalette p) {
    Widget sample(AppThemeMode mode) {
      final palette = AppPalette.forMode(mode);
      final selected = widget.themeMode == mode;
      return Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: tr(context, mode.label),
          child: InkResponse(
            onTap: () => widget.onThemeModeChanged?.call(mode),
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            radius: 20,
            child: SizedBox.square(
              dimension: 40,
              child: Center(
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.canvas,
                    border: Border.all(
                      color: selected ? p.ink : p.ink.withValues(alpha: .18),
                      width: selected ? 1.4 : 0.9,
                    ),
                  ),
                  child: selected
                      ? Icon(Icons.check_rounded, color: palette.ink, size: 15)
                      : null,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr(context, '界面风格'),
                style: TextStyle(
                  color: p.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            for (final mode in AppThemeMode.values) sample(mode),
          ],
        ),
      ),
    );
  }

  Widget _languageTile(AppPalette p) {
    final loc = l10n(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      minTileHeight: 46,
      title: Text(
        loc.text('界面语言'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: p.ink,
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            loc.languageOptionLabel(widget.language),
            style: TextStyle(color: p.secondary, fontSize: 13),
          ),
          const SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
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
    Widget group(String name) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 20),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
          child: Semantics(
            header: true,
            child: Text(
              loc.text(name),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.muted,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
      ],
    );
    Widget entry(String name, VoidCallback open, {Widget? end, String? note}) =>
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          minTileHeight: 46,
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.ink,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          trailing:
              end ??
              Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
          subtitle: note == null
              ? null
              : Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12.5),
                ),
          onTap: open,
        );
    return Scaffold(
      appBar: ReadingHeader(loc.text('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        children: [
          ListTile(
            leading: const BookMark(size: 30),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 4,
            ),
            title: Text(
              loc.text('关于我'),
              style: TextStyle(
                color: p.ink,
                fontSize: 16.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              loc.text('个人背景与阅读偏好'),
              style: TextStyle(color: p.muted, fontSize: 12.5),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: p.muted,
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ProfilePage(c)),
            ),
          ),
          group('阅读体验'),
          entry(loc.text('阅读排版'), () => readingPanel(context)),
          _styles(p),
          if (widget.onLanguageChanged != null) _languageTile(p),
          group('个人资料库'),
          entry(loc.text('我的收藏'), () => library(context, c)),
          Tooltip(
            message: loc.text('运行统计'),
            child: entry(loc.text('运行统计'), () => statistics(context, c)),
          ),
          group('系统'),
          entry(
            loc.text('主机管理'),
            manageHosts,
            end: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 7,
                  color: c.homeError == null ? p.emerald : p.coral,
                ),
                const SizedBox(width: 6),
                Text(
                  loc.text(c.homeError == null ? '已连接' : '同步失败'),
                  style: TextStyle(
                    color: c.homeError == null ? p.emerald : p.coral,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
              ],
            ),
          ),
          entry(loc.text('模型设置'), () {
            setState(() => modelsOpen = true);
            refreshSettings();
          }, note: dirty ? loc.text('有未保存的更改') : null),
          if (widget.updateController != null) ...[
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

  String _hostVersion = '';
  String _versionHost = '';

  Future<void> _readHostVersion() async {
    if (!c.isConfigured) return;
    final host = c.config.baseUrl;
    final token = c.token;
    var version = '';
    try {
      final data = await c.callHost('config');
      final raw = data['hostVersion'];
      if (raw is String && raw.length < 64 && parseSemver(raw) != null) {
        version = normalizeVersion(raw);
      }
    } catch (_) {}
    if (mounted && host == c.config.baseUrl && token == c.token) {
      setState(() {
        _versionHost = host;
        _hostVersion = version;
      });
    }
  }

  Future<void> _handleUpdateTap(UpdateController u) async {
    unawaited(_readHostVersion());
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
        res.error != null ? loc.message(res.error!) : loc.text('检查更新失败，请稍后再试'),
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _updateTile(AppPalette p, UpdateController u) {
    final loc = l10n(context);
    return ListenableBuilder(
      listenable: u,
      builder: (_, _) {
        final latest = u.result?.latestVersion;
        final hostVersion = _versionHost == c.config.baseUrl ? _hostVersion : '';
        final hostUpdate = hostVersion.isNotEmpty && latest != null &&
            (!isPrereleaseVersion(latest) || isPrereleaseVersion(hostVersion)) &&
            compareSemver(latest, hostVersion) > 0;
        final trailing = u.checking
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : u.hasUnignoredUpdate
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 7, color: p.amber),
                  const SizedBox(width: 6),
                  Text(
                    loc.text('有新版'),
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'v${u.currentVersion}',
                    style: TextStyle(color: p.secondary, fontSize: 13),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 18, color: p.muted),
                ],
              );
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          minTileHeight: 46,
          title: Text(
            loc.text('版本更新'),
            style: TextStyle(
              color: p.ink,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          subtitle: Text([
            if (u.hasUpdate || u.checking) _updateSubtitle(context, u),
            if (c.isConfigured)
              hostVersion.isEmpty
                  ? loc.text('主机版本未知')
                  : loc.text('主机 v{0}', [hostVersion]) +
                      (hostUpdate ? ' · ${loc.text('有新版')}' : ''),
          ].join('\n'), style: TextStyle(color: p.muted, fontSize: 12.5)),
          trailing: trailing,
          onTap: () => _handleUpdateTap(u),
        );
      },
    );
  }
}

// Keep the newest reply visible while the keyboard or composer changes height.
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
  String effort = 'auto', model = '', engine = '';
  Map<String, dynamic> _hostConfig = const {};
  String currentThread = 'main';
  final _reviews = <String, String>{};
  Map<String, dynamic>? _approval;
  bool _deciding = false;
  String get _review => _reviews[currentThread] ?? 'ask';

  Future<void> _chooseReview() async {
    final thread = currentThread;
    final host = c.config.baseUrl;
    final token = c.token;
    final loc = l10n(context);
    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(loc.text('命令审批')),
        children: [
          for (final entry in const {
            'ask': '逐次询问', 'deny': '自动拒绝', 'auto': '自动审批',
          }.entries)
            ListTile(
              leading: Icon(_review == entry.key
                  ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              title: Text(loc.text(entry.value)),
              onTap: () => Navigator.pop(ctx, entry.key),
            ),
        ],
      ),
    );
    if (!mounted || mode == null) return;
    if (mode == 'auto' && await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.text('自动审批')),
        content: Text(loc.text('自动审批会允许执行命令和修改文件，仅对本对话之后手动发送的消息生效。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(loc.text('取消'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(loc.text('自动审批'))),
        ],
      ),
    ) != true) {
      return;
    }
    if (mounted && thread == currentThread && token == c.token && host == c.config.baseUrl) {
      setState(() => _reviews[thread] = mode);
    }
  }

  Future<void> _reviewRequest() async {
    final req = _approval;
    if (req == null || _deciding) return;
    final thread = currentThread;
    final host = c.config.baseUrl;
    final token = c.token;
    final loc = l10n(context);
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(loc.text(req['title'].toString())),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(Uri.tryParse(host)?.authority ?? host),
            const SizedBox(height: 12),
            SelectableText(req['detail'].toString()),
            const SizedBox(height: 16),
            Text(loc.text('两分钟内未响应将自动拒绝。')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(loc.text('拒绝'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(loc.text('允许一次'))),
        ],
      ),
    );
    bool sameChat() => mounted && c.token == token &&
        host == c.config.baseUrl && currentThread == thread;
    if (!mounted || allow == null || !sameChat()) return;
    if (_approval?['id'] != req['id'] || _deciding) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(loc.text('请求已失效'))));
      return;
    }
    setState(() => _deciding = true);
    try {
      await c.callHost('approval', {'thread': thread, 'id': req['id'], 'allow': allow});
      if (sameChat() && _approval?['id'] == req['id']) {
        setState(() => _approval = null);
      }
    } catch (e) {
      if (mounted && sameChat()) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(loc.message(e.toString()))));
      }
    } finally {
      if (sameChat()) {
        setState(() => _deciding = false);
        unawaited(load());
      }
    }
  }

  bool _threadPinned = false;
  ChatThreadDirectory directory = ChatThreadDirectory.empty;
  int _threadSeq = 0;
  bool _threadActionBusy = false;
  final Map<String, String> _drafts = {};
  final Set<Object> _expandedUsages = {};
  Object? _copiedTurnKey;
  Timer? _copyTimer;

  static String _newThreadId() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  ChatThreadEntry _homeEntry(AppLocalizations loc) {
    final mainId = directory.main;
    for (final item in directory.threads) {
      if (item.thread == mainId) return item;
    }
    return ChatThreadEntry(thread: mainId, title: loc.text('主会话'));
  }

  ChatThreadEntry? _activeEntry() {
    for (final item in directory.threads) {
      if (item.thread == currentThread) return item;
    }
    return null;
  }

  String _threadLabel(ChatThreadEntry entry, AppLocalizations loc) =>
      entry.displayLabel(
        mainId: directory.main,
        mainLabel: loc.text('主会话'),
        newLabel: loc.text('新会话'),
      );

  String _currentThreadTitle(AppLocalizations loc) {
    if (currentThread == directory.main) {
      return _threadLabel(_homeEntry(loc), loc);
    }
    final active = _activeEntry();
    if (active != null) return _threadLabel(active, loc);
    return loc.text('新会话');
  }

  Future<void> _loadThreads() async {
    if (!widget.active || !c.isConfigured) return;
    final token = c.token;
    final seq = ++_threadSeq;
    try {
      final raw = await c.callHost('threads');
      if (!mounted || token != c.token || seq != _threadSeq) return;
      if (raw['threads'] is! List && raw['main'] is! String) return;
      final next = ChatThreadDirectory.fromJson(raw);
      final deletedCurrent = next.deleted.any((t) => t.thread == currentThread);
      final shouldFollowMain =
          !_threadPinned &&
          currentThread == 'main' &&
          next.main != 'main' &&
          turns.isEmpty;
      setState(() {
        directory = next;
      });
      if (deletedCurrent || shouldFollowMain) {
        _selectThread(next.main, pin: false);
      }
    } catch (_) {
      // Keep chat usable if an older host does not expose /v1/control/threads.
    }
  }

  void _selectThread(String nextThread, {bool pin = true}) {
    if (nextThread == currentThread) return;
    final curDraft = input.text.trim();
    if (curDraft.isNotEmpty) {
      _drafts[currentThread] = input.text;
    } else {
      _drafts.remove(currentThread);
    }
    setState(() {
      currentThread = nextThread;
      _approval = null;
      _deciding = sending = false;
      if (pin) _threadPinned = true;
      turns = [];
      error = '';
      _expandedTools.clear();
      _expandedUsages.clear();
      sequence++;
      loading = false;
    });
    final restored = _drafts[nextThread] ?? '';
    input.value = TextEditingValue(
      text: restored,
      selection: TextSelection.collapsed(offset: restored.length),
    );
    unawaited(load());
  }

  void _createNewThread() {
    focus.unfocus();
    _selectThread(_newThreadId());
  }

  Future<bool> _runThreadAction(
    ChatThreadEntry entry,
    String action, {
    String? title,
  }) async {
    if (_threadActionBusy || !c.isConfigured) return false;
    final loc = l10n(context);
    setState(() => _threadActionBusy = true);
    try {
      final raw = await c.callHost('thread', {
        'thread': entry.thread,
        'action': action,
        'title': ?title,
      });
      if (!mounted) return false;
      final next = (raw['threads'] is List || raw['main'] is String)
          ? ChatThreadDirectory.fromJson(raw)
          : directory;
      setState(() {
        _threadSeq++;
        directory = next;
      });
      if (action == 'delete') {
        if (entry.thread == currentThread) {
          _selectThread(next.main);
        }
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              persist: false,
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 84),
              content: Text(loc.text('会话已移至最近删除')),
              action: SnackBarAction(
                label: loc.text('撤销'),
                onPressed: () {
                  if (mounted) unawaited(_runThreadAction(entry, 'restore'));
                },
              ),
            ),
          );
      } else if (action == 'primary') {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(loc.text('已设为主会话，后续唤醒将在这里显示'))),
          );
      } else if (action == 'restore') {
        _selectThread(entry.thread);
      } else if (action == 'purge') {
        _drafts.remove(entry.thread);
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(uiMessage(context, e.toString()))),
          );
      }
      return false;
    } finally {
      if (mounted) setState(() => _threadActionBusy = false);
    }
  }

  Future<bool> _promptRenameThread(ChatThreadEntry entry) async {
    final loc = l10n(context);
    final initial = _threadLabel(entry, loc);
    final submitted = await showDialog<String>(
      context: context,
      builder: (_) => _RenameThreadDialog(
        initialName: initial.length > 80 ? initial.substring(0, 80) : initial,
      ),
    );
    if (!mounted || submitted == null || submitted.isEmpty) return false;
    return _runThreadAction(entry, 'rename', title: submitted);
  }

  Future<bool> _confirmPurgeThread(ChatThreadEntry entry) async {
    final loc = l10n(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return AlertDialog(
          title: Text(loc.text('永久删除这段记录？')),
          content: Text(loc.text('永久删除后将无法恢复，该会话的所有记录与上下文也会清除。')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(loc.text('取消')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(loc.text('永久删除'), style: TextStyle(color: p.coral)),
            ),
          ],
        );
      },
    );
    if (!mounted || ok != true) return false;
    return _runThreadAction(entry, 'purge');
  }

  Future<void> _showCurrentThreadOptions() async {
    focus.unfocus();
    final loc = l10n(context);
    final isMain = currentThread == directory.main;
    final entry = isMain
        ? _homeEntry(loc)
        : (_activeEntry() ??
              ChatThreadEntry(thread: currentThread, title: loc.text('新会话')));
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  _threadLabel(entry, loc),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              const Divider(height: 0.7),
              if (!isMain)
                ListTile(
                  leading: Icon(Icons.home_outlined, color: p.secondary),
                  title: Text(loc.text('设为主会话')),
                  onTap: () => Navigator.pop(ctx, 'primary'),
                )
              else
                ListTile(
                  leading: Icon(Icons.home_rounded, color: p.accent),
                  title: Text(
                    loc.text('主会话 · 接收自动唤醒'),
                    style: TextStyle(color: p.secondary, fontSize: 14),
                  ),
                ),
              ListTile(
                leading: Icon(Icons.edit_outlined, color: p.secondary),
                title: Text(loc.text('重命名')),
                onTap: () => Navigator.pop(ctx, 'rename'),
              ),
              if (!isMain)
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: p.coral),
                  title: Text(
                    loc.text('删除会话'),
                    style: TextStyle(color: p.coral),
                  ),
                  onTap: () => Navigator.pop(ctx, 'delete'),
                ),
              if (directory.deleted.isNotEmpty)
                ListTile(
                  leading: Icon(
                    Icons.restore_from_trash_outlined,
                    color: p.secondary,
                  ),
                  title: Text(
                    loc.text('最近删除 · {0}', [directory.deleted.length]),
                  ),
                  onTap: () => Navigator.pop(ctx, 'deleted'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    if (choice == 'primary') {
      await _runThreadAction(entry, 'primary');
    } else if (choice == 'rename') {
      await _promptRenameThread(entry);
    } else if (choice == 'delete') {
      await _runThreadAction(entry, 'delete');
    } else if (choice == 'deleted') {
      await _showThreadsSheet(showDeletedInitially: true);
    }
  }

  Future<void> _showThreadsSheet({bool showDeletedInitially = false}) async {
    focus.unfocus();
    unawaited(_loadThreads());
    var search = '';
    var showDeleted = showDeletedInitially;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, updateSheet) {
          final p = AppPalette.of(ctx);
          final loc = l10n(ctx);
          final mainId = directory.main;
          final home = _homeEntry(loc);
          final active = _activeEntry();
          final others = <ChatThreadEntry>[
            ...directory.threads.where((t) => t.thread != mainId),
            for (final d in _drafts.entries)
              if (d.key != mainId &&
                  !directory.threads.any((t) => t.thread == d.key) &&
                  !directory.deleted.any((t) => t.thread == d.key))
                ChatThreadEntry(
                  thread: d.key,
                  title: loc.text('草稿：{0}', [d.value.trim()]),
                ),
          ];
          if (currentThread != mainId &&
              active == null &&
              !directory.deleted.any((t) => t.thread == currentThread) &&
              !others.any((t) => t.thread == currentThread)) {
            others.insert(
              0,
              ChatThreadEntry(thread: currentThread, title: loc.text('新会话')),
            );
          }
          final q = search.trim().toLowerCase();
          final filtered = q.isEmpty
              ? others
              : others
                    .where(
                      (t) => _threadLabel(t, loc).toLowerCase().contains(q),
                    )
                    .toList();

          Widget threadRow(ChatThreadEntry item, {bool isMain = false}) {
            final isCurrent = item.thread == currentThread;
            final label = _threadLabel(item, loc);
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              leading: Icon(
                isMain
                    ? Icons.home_outlined
                    : Icons.chat_bubble_outline_rounded,
                size: 18,
                color: isCurrent ? p.accent : p.muted,
              ),
              title: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isCurrent ? p.accent : p.ink,
                  fontSize: 14.5,
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              subtitle: isMain
                  ? Text(
                      label == loc.text('主会话')
                          ? loc.text('自动唤醒记录')
                          : loc.text('主会话 · 自动唤醒记录'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.muted),
                    )
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isCurrent)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: p.accent,
                      ),
                    ),
                  PopupMenuButton<String>(
                    tooltip: loc.text('会话操作'),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 18,
                      color: p.muted,
                    ),
                    onSelected: (action) async {
                      if (action == 'rename') {
                        final ok = await _promptRenameThread(item);
                        if (ok && ctx.mounted) updateSheet(() {});
                      } else if (action == 'primary') {
                        final ok = await _runThreadAction(item, 'primary');
                        if (ok && ctx.mounted) updateSheet(() {});
                      } else if (action == 'delete') {
                        final ok = await _runThreadAction(item, 'delete');
                        if (ok && ctx.mounted) updateSheet(() {});
                      }
                    },
                    itemBuilder: (_) => [
                      if (!isMain)
                        PopupMenuItem<String>(
                          value: 'primary',
                          child: Text(loc.text('设为主会话')),
                        ),
                      PopupMenuItem<String>(
                        value: 'rename',
                        child: Text(loc.text('重命名')),
                      ),
                      if (!isMain)
                        PopupMenuItem<String>(
                          value: 'delete',
                          child: Text(
                            loc.text('删除会话'),
                            style: TextStyle(color: p.coral),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              onTap: () {
                Navigator.pop(ctx);
                _selectThread(item.thread);
              },
            );
          }

          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              loc.text('会话列表'),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _createNewThread();
                            },
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(loc.text('新建会话')),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 0.7),
                    if (others.length > 5)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            style: TextStyle(fontSize: 13.5, color: p.ink),
                            decoration: InputDecoration(
                              hintText: loc.text('搜索会话'),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 17,
                                color: p.muted,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                            onChanged: (v) => updateSheet(() => search = v),
                          ),
                        ),
                      ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          threadRow(home, isMain: true),
                          for (final item in filtered) threadRow(item),
                          if (q.isNotEmpty && filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 20,
                              ),
                              child: Text(
                                loc.text('没有匹配的会话'),
                                style: TextStyle(color: p.muted, fontSize: 13),
                              ),
                            ),
                          if (directory.deleted.isNotEmpty) ...[
                            const Divider(height: 12),
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              leading: Icon(
                                Icons.delete_sweep_outlined,
                                size: 18,
                                color: p.muted,
                              ),
                              title: Text(
                                loc.text('最近删除 · {0}', [
                                  directory.deleted.length,
                                ]),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: p.secondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              trailing: Icon(
                                showDeleted
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 18,
                                color: p.muted,
                              ),
                              onTap: () =>
                                  updateSheet(() => showDeleted = !showDeleted),
                            ),
                            if (showDeleted)
                              for (final item in directory.deleted)
                                ListTile(
                                  dense: true,
                                  contentPadding: const EdgeInsets.fromLTRB(
                                    24,
                                    0,
                                    8,
                                    0,
                                  ),
                                  title: Text(
                                    _threadLabel(item, loc),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: loc.text('恢复会话'),
                                        icon: Icon(
                                          Icons.undo_rounded,
                                          size: 18,
                                          color: p.secondary,
                                        ),
                                        onPressed: () async {
                                          final ok = await _runThreadAction(
                                            item,
                                            'restore',
                                          );
                                          if (ok && ctx.mounted) {
                                            Navigator.pop(ctx);
                                          }
                                        },
                                      ),
                                      IconButton(
                                        tooltip: loc.text('永久删除'),
                                        icon: Icon(
                                          Icons.delete_forever_outlined,
                                          size: 18,
                                          color: p.coral,
                                        ),
                                        onPressed: () async {
                                          final ok = await _confirmPurgeThread(
                                            item,
                                          );
                                          if (ok && ctx.mounted) {
                                            updateSheet(() {});
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                          const SizedBox(height: 8),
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
    );
  }

  void latest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  Future<void> _openModelSettings() async {
    focus.unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsTab(controller: c, modelRoute: true),
      ),
    );
    if (mounted) await _loadEfforts();
  }

  Future<void> chooseModel() async {
    focus.unfocus();
    final loc = l10n(context);
    var cfg = Map<String, dynamic>.from(_hostConfig);
    if (cfg.isEmpty) {
      try {
        cfg = Map<String, dynamic>.from(await c.callHost('config'));
        if (mounted) {
          _hostConfig = cfg;
          engine = (cfg['engine'] ?? '').toString();
          if (cfg['agent'] is String) model = cfg['agent'] as String;
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final currentEngine = (cfg['engine'] ?? engine).toString();
    final currentEndpoint = (cfg['endpoint'] ?? '').toString();
    final currentTriage = (cfg['triage'] ?? '').toString();

    final futureModels = () async {
      try {
        final data = currentEngine.isNotEmpty && currentEngine != 'api'
            ? await c.modelCatalog('native', {
                'engine': currentEngine,
                'nativeId': cfg['nativeId'] ?? '',
              })
            : await c.modelCatalog('models', {
                'role': 'agent',
                'endpoint': currentEndpoint,
                'key': '',
              });
        final list = <String>[];
        if (data['models'] is List) {
          list.addAll((data['models'] as List).whereType<String>());
        } else if (data['efforts'] is Map) {
          list.addAll((data['efforts'] as Map).keys.whereType<String>());
        }
        if (model.isNotEmpty && !list.contains(model)) {
          list.insert(0, model);
        }
        return list;
      } catch (_) {
        return model.isNotEmpty ? <String>[model] : <String>[];
      }
    }();

    var search = '';
    final picked = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final p = AppPalette.of(ctx);
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              loc.text('选择模型'),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                            ),
                          ),
                          if (currentEngine.isNotEmpty)
                            Text(
                              loc.engineLabel(currentEngine),
                              style: TextStyle(fontSize: 12, color: p.muted),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 0.7),
                    Flexible(
                      child: FutureBuilder<List<String>>(
                        future: futureModels,
                        builder: (ctx, snap) {
                          if (snap.connectionState == ConnectionState.waiting) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                            );
                          }
                          final all = snap.data ?? const <String>[];
                          final filtered = search.isEmpty
                              ? all
                              : all
                                    .where(
                                      (m) => m.toLowerCase().contains(search),
                                    )
                                    .toList();
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (all.length > 7)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    10,
                                    16,
                                    6,
                                  ),
                                  child: SizedBox(
                                    height: 36,
                                    child: TextField(
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: p.ink,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: loc.text('搜索模型'),
                                        prefixIcon: Icon(
                                          Icons.search_rounded,
                                          size: 17,
                                          color: p.muted,
                                        ),
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                      ),
                                      onChanged: (v) => update(
                                        () => search = v.trim().toLowerCase(),
                                      ),
                                    ),
                                  ),
                                ),
                              if (filtered.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                    horizontal: 20,
                                  ),
                                  child: Text(
                                    loc.text('暂无可选模型'),
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                )
                              else
                                Flexible(
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: filtered.length,
                                    itemBuilder: (_, i) {
                                      final m = filtered[i];
                                      final selected = m == model;
                                      return ListTile(
                                        dense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 20,
                                            ),
                                        title: Text(
                                          m,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: selected ? p.accent : p.ink,
                                            fontSize: 14.5,
                                            fontWeight: selected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                        ),
                                        trailing: selected
                                            ? Icon(
                                                Icons.check_rounded,
                                                size: 18,
                                                color: p.accent,
                                              )
                                            : null,
                                        onTap: () => Navigator.pop(ctx, m),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    const Divider(height: 0.7),
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      leading: Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: p.muted,
                      ),
                      title: Text(
                        loc.text('模型设置'),
                        style: TextStyle(color: p.secondary, fontSize: 13.5),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: p.muted,
                      ),
                      onTap: () => Navigator.pop(ctx, '__settings__'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || picked == null) return;
    if (picked == '__settings__') {
      await _openModelSettings();
      return;
    }
    if (picked == model) return;
    try {
      await c.callHost('save', {
        'engine': currentEngine.isEmpty ? 'opencode' : currentEngine,
        'agent': picked,
        'nativeId': cfg['nativeId'] ?? '',
        'triage': currentTriage,
        'endpoint': currentEndpoint,
        'key': '',
        'clearKey': false,
      });
      if (!mounted) return;
      setState(() {
        model = picked;
        effort = 'auto';
        _nativeEfforts = const [];
      });
      await _loadEfforts();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(uiMessage(context, e.toString()))),
        );
      }
    }
  }

  Future<void> chooseEffort(Map<String, String> levels) async {
    focus.unfocus();
    final loc = l10n(context);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  loc.text('思考强度'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              const Divider(height: 0.7),
              for (final item in levels.entries)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(
                    item.value,
                    style: TextStyle(
                      color: effort == item.key ? p.accent : p.ink,
                      fontSize: 14.5,
                      fontWeight: effort == item.key
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  trailing: effort == item.key
                      ? Icon(Icons.check_rounded, size: 18, color: p.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, item.key),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (mounted && picked != null) {
      setState(() => effort = picked);
    }
  }

  List<String> _nativeEfforts = const [];
  int _catalogRequest = 0;

  Future<void> _loadEfforts() async {
    final request = ++_catalogRequest;
    if (!widget.active || !c.isConfigured) return;
    try {
      final config = await c.callHost('config');
      if (!mounted || request != _catalogRequest) return;
      _hostConfig = Map<String, dynamic>.from(config);
      final agent = config['agent'];
      setState(() {
        if (model != agent) {
          effort = 'auto';
          _nativeEfforts = const [];
        }
        model = agent is String ? agent : '';
        engine = (config['engine'] ?? '').toString();
      });
      final levels = <String>[];
      if (config['engine'] == 'codex' && agent is String && agent.isNotEmpty) {
        final catalog = await c.modelCatalog('native', {
          'engine': 'codex',
          'nativeId': config['nativeId'] ?? '',
        });
        final values = catalog['efforts']?[agent];
        if (values is List) levels.addAll(values.whereType<String>());
      }
      if (!mounted || request != _catalogRequest) return;
      setState(() {
        _nativeEfforts = levels;
        if (levels.isNotEmpty && !levels.contains(effort)) effort = 'auto';
      });
    } catch (_) {
      // Chat history should remain available when a CLI is offline.
    }
  }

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
    if (widget.active && !oldWidget.active) {
      latest();
      unawaited(load());
      unawaited(_loadThreads());
      unawaited(_loadEfforts());
    }
  }

  String lastUrl = "";
  void check() {
    if (lastToken != c.token || lastUrl != c.config.baseUrl) {
      lastUrl = c.config.baseUrl;
      model = '';
      effort = 'auto';
      _nativeEfforts = const [];
      currentThread = 'main';
      _approval = null;
      _deciding = false;
      _reviews.clear();
      _threadPinned = false;
      directory = ChatThreadDirectory.empty;
      _threadSeq++;
      _drafts.clear();
      unawaited(_loadEfforts());
      unawaited(_loadThreads());
      input.clear();
      _expandedTools.clear();
      _expandedUsages.clear();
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
    _copyTimer?.cancel();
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
            _expandSection(
              context,
              expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(11, 0, 11, 9),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Divider(height: 1, color: p.hairline),
                          const SizedBox(height: 6),
                          for (final t in tools)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 2.5,
                              ),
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
                                    'error' ||
                                    'failed' ||
                                    'interrupted' => p.coral,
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
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _copyButton(Object key, String value, {bool prompt = false}) {
    final copied = _copiedTurnKey == key;
    final p = AppPalette.of(context);
    return IconButton(
      tooltip: tr(
        context,
        copied
            ? '已复制'
            : prompt
            ? '复制消息'
            : '复制回复',
      ),
      icon: Icon(copied ? Icons.check_rounded : Icons.copy_rounded),
      iconSize: 15,
      color: copied ? p.emerald : p.muted,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      padding: const EdgeInsets.all(6),
      onPressed: () => _copyMessage(key, value),
    );
  }

  Future<void> _copyMessage(Object turnKey, String reply) async {
    try {
      await Clipboard.setData(ClipboardData(text: reply));
      if (!mounted) return;
      setState(() => _copiedTurnKey = turnKey);
      _copyTimer?.cancel();
      _copyTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted && _copiedTurnKey == turnKey) {
          setState(() => _copiedTurnKey = null);
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr(context, '复制失败，请重试'))));
      }
    }
  }

  static int? _readPositiveInt(Object? raw) {
    if (raw is int) return raw > 0 ? raw : null;
    if (raw is num) {
      final v = raw.toInt();
      return v > 0 ? v : null;
    }
    if (raw is String) {
      final v = int.tryParse(raw.trim());
      return v != null && v > 0 ? v : null;
    }
    return null;
  }

  Widget _buildTurnMeta(
    BuildContext context,
    AppPalette p,
    Object turnKey,
    dynamic activity,
    String reply,
    String status,
  ) {
    final loc = l10n(context);
    final isEn = loc.locale.languageCode == 'en';
    final act = activity is Map ? activity : const <String, dynamic>{};
    final startedMs = _readPositiveInt(act['started']);
    final elapsedMs = _readPositiveInt(act['elapsed']);
    final turnModel = (act['model'] ?? '').toString().trim();
    final usage = ChatTurnUsage.tryParse(act['usage']);
    final showCopy = reply.isNotEmpty && !_isActiveStatus(status);
    final timeLabel = startedMs != null ? formatTurnStartedTime(startedMs) : '';
    final elapsedLabel = elapsedMs != null
        ? loc.text('耗时 {0}', [formatElapsedMs(elapsedMs, english: isEn)])
        : '';

    if (!showCopy &&
        timeLabel.isEmpty &&
        elapsedLabel.isEmpty &&
        turnModel.isEmpty &&
        usage == null) {
      return const SizedBox(height: 18);
    }

    final expanded = usage != null && _expandedUsages.contains(turnKey);

    Widget detailRow(String label, String value, {bool emphasize = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: emphasize ? p.ink : p.secondary,
                  fontWeight: emphasize ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        );

    final tokenPrefix = usage == null
        ? ''
        : usage.threadTotal
        ? '${loc.text('线程累计')} '
        : usage.estimated
        ? '~'
        : '';
    final tokenSummary = usage == null
        ? ''
        : '$tokenPrefix${formatCompactTokens(usage.effectiveTotalTokens)} tokens';

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (showCopy) _copyButton(turnKey, reply),
              if (timeLabel.isNotEmpty)
                Text(
                  timeLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: p.muted,
                  ),
                ),
              if (elapsedLabel.isNotEmpty)
                Text(
                  elapsedLabel,
                  style: TextStyle(fontSize: 11.5, color: p.muted),
                ),
              if (turnModel.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    turnModel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.muted),
                  ),
                ),
              if (usage != null && tokenSummary.isNotEmpty)
                Semantics(
                  button: true,
                  expanded: expanded,
                  label: loc.text('用量明细'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() {
                      if (expanded) {
                        _expandedUsages.remove(turnKey);
                      } else {
                        _expandedUsages.add(turnKey);
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: expanded ? p.accentSoft : p.sidebar,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: expanded
                              ? p.accent.withValues(alpha: .35)
                              : p.hairline,
                          width: 0.7,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              tokenSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                color: expanded ? p.accent : p.secondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            expanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 14,
                            color: expanded ? p.accent : p.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          _expandSection(
            context,
            expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.sidebar,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.hairline, width: 0.8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (usage.hasTokens)
                            detailRow(
                              usage.threadTotal
                                  ? '${loc.text('总消耗')} (${loc.text('线程累计')})'
                                  : usage.estimated
                                  ? '${loc.text('总消耗')} (${loc.text('估算')})'
                                  : loc.text('总消耗'),
                              '${formatIntComma(usage.effectiveTotalTokens)} tokens',
                              emphasize: true,
                            ),
                          if (usage.hasTokens) ...[
                            detailRow(
                              loc.text('输入'),
                              formatIntComma(usage.inputTokens),
                            ),
                            detailRow(
                              loc.text('输出'),
                              formatIntComma(usage.outputTokens),
                            ),
                            detailRow(
                              loc.text('命中缓存'),
                              formatIntComma(usage.cacheHitTokens),
                            ),
                            detailRow(
                              loc.text('未命中缓存'),
                              formatIntComma(usage.cacheMissTokens),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : null,
          ),
        ],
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
    final threadId = currentThread;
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
                'thread': threadId,
                'effort': effort,
                'review': _review == 'auto' ? 'auto' : _review == 'ask',
                'text': widget.article == null
                    ? text
                    : '[${widget.article}] $text',
              }
            : {'thread': threadId},
      );
      if (!mounted ||
          token != c.token ||
          id != sequence ||
          threadId != currentThread) {
        return;
      }
      final next = payload['turns'] is List
          ? payload['turns'] as List
          : const [];
      if (send && input.text.trim() == text) {
        input.clear();
        _drafts.remove(threadId);
      }
      if (send) {
        unawaited(_loadThreads());
      }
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
      final pending = payload['approval'];
      final approval = pending is Map<String, dynamic> &&
          pending['id'] is String && pending['detail'] is String &&
          pending['title'] is String ? pending : null;
      if (send || approval?['id'] != _approval?['id'] ||
          jsonEncode(next) != jsonEncode(turns) || error.isNotEmpty) {
        final follow =
            send || !scroll.hasClients || scroll.position.extentBefore < 48;
        setState(() {
          _approval = approval;
          turns = next;
          error = '';
        });
        if (follow) latest();
      }
    } catch (e) {
      if (mounted && id == sequence && threadId == currentThread) {
        setState(() => error = e.toString());
      }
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
    final labels = {
      'low': loc.text('低'),
      'medium': loc.text('中'),
      'high': loc.text('高'),
    };
    final levels = {
      'auto': loc.text('自动'),
      for (final id in _nativeEfforts.isNotEmpty ? _nativeEfforts : labels.keys)
        if (id != 'auto') id: labels[id] ?? id,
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
          titleWidget: article == null && c.isConfigured
              ? Tooltip(
                  message: loc.text('历史会话'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _showThreadsSheet,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            currentThread == directory.main
                                ? Icons.home_outlined
                                : Icons.history_rounded,
                            size: 18,
                            color: p.secondary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _currentThreadTitle(loc),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 17.5,
                                color: p.ink,
                                letterSpacing: -.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 19,
                            color: p.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : null,
          actions: [
            if (article == null && c.isConfigured && !canStop) ...[
              IconButton(
                tooltip: loc.text('新建会话'),
                onPressed: sending ? null : _createNewThread,
                icon: const Icon(Icons.edit_note_rounded, size: 22),
              ),
              IconButton(
                tooltip: loc.text('会话操作'),
                onPressed: sending || _threadActionBusy
                    ? null
                    : _showCurrentThreadOptions,
                icon: const Icon(Icons.more_horiz_rounded, size: 21),
              ),
            ],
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
                                  reverse: true,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 12,
                                  ),
                                  itemCount: turns.length,
                                  itemBuilder: (_, index) {
                                    final i = turns.length - 1 - index;
                                    final row = turns[i];
                                    final mine = row['source'] == 'user';
                                    final prompt = (row['prompt'] ?? '')
                                        .toString();
                                    final status = (row['status'] ?? '')
                                        .toString();
                                    final reply = loc.systemReply(
                                      (row['reply'] ?? '').toString().trim(),
                                      row['activity'],
                                    );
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
                                        Row(
                                          mainAxisAlignment: mine
                                              ? MainAxisAlignment.end
                                              : MainAxisAlignment.start,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            if (mine && prompt.isNotEmpty)
                                              _copyButton(
                                                (
                                                  currentThread,
                                                  row['id'] ?? i,
                                                  'prompt',
                                                ),
                                                prompt,
                                                prompt: true,
                                              ),
                                            Flexible(
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: mine
                                                      ? p.accentSoft
                                                      : p.surface,
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 15,
                                                      vertical: 11,
                                                    ),
                                                child: Text(
                                                  prompt,
                                                  style: TextStyle(
                                                    color: p.ink,
                                                    fontSize: 15,
                                                    height: 1.55,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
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
                                                  padding:
                                                      const EdgeInsets.only(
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
                                            bottom: 8,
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
                                        _buildTurnMeta(
                                          context,
                                          p,
                                          row['id'] ?? i,
                                          row['activity'],
                                          reply,
                                          status,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                      ),
                      if (c.isConfigured && _approval != null)
                        TextButton.icon(
                          onPressed: _deciding ? null : _reviewRequest,
                          icon: const Icon(Icons.shield_outlined, size: 18),
                          label: Text(loc.text('查看待审批操作')),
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
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Tooltip(
                                            message: loc.text('选择模型'),
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              onTap: chooseModel,
                                              child: Container(
                                                height: 34,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                    ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.smart_toy_outlined,
                                                      size: 14,
                                                      color: p.muted,
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Flexible(
                                                      child: Text(
                                                        model.isEmpty
                                                            ? loc.text('选择模型')
                                                            : model,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: p.secondary,
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 1),
                                                    Icon(
                                                      Icons
                                                          .keyboard_arrow_down_rounded,
                                                      size: 15,
                                                      color: p.muted,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Tooltip(
                                          message: loc.text('思考强度'),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            onTap: () => chooseEffort(levels),
                                            child: Container(
                                              height: 34,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                  ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.psychology_outlined,
                                                    size: 15,
                                                    color: p.muted,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    levels[effort] ?? effort,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: p.secondary,
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 1),
                                                  Icon(
                                                    Icons
                                                        .keyboard_arrow_down_rounded,
                                                    size: 15,
                                                    color: p.muted,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: loc.text('命令审批'),
                                    onPressed: _chooseReview,
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 19,
                                    color: _review == 'auto' ? p.coral : p.secondary,
                                    icon: Icon(_review == 'ask'
                                        ? Icons.shield_outlined
                                        : _review == 'auto'
                                        ? Icons.verified_user_outlined
                                        : Icons.block),
                                  ),
                                  ValueListenableBuilder(
                                    valueListenable: input,
                                    builder: (_, value, _) {
                                      final enabled =
                                          !sending &&
                                          value.text.trim().isNotEmpty;
                                      return Tooltip(
                                        message: loc.text('发送'),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          onTap: enabled
                                              ? () => load('send')
                                              : null,
                                          child: Container(
                                            width: 32,
                                            height: 32,
                                            decoration: BoxDecoration(
                                              color: enabled
                                                  ? p.accent
                                                  : p.surfaceElevated,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.arrow_upward_rounded,
                                              size: 18,
                                              color: enabled
                                                  ? (p.isDark
                                                        ? const Color(
                                                            0xFF191918,
                                                          )
                                                        : Colors.white)
                                                  : p.muted.withValues(
                                                      alpha: .6,
                                                    ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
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

class _RenameThreadDialog extends StatefulWidget {
  const _RenameThreadDialog({required this.initialName});
  final String initialName;

  @override
  State<_RenameThreadDialog> createState() => _RenameThreadDialogState();
}

class _RenameThreadDialogState extends State<_RenameThreadDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final loc = l10n(context);
    return AlertDialog(
      title: Text(loc.text('重命名会话')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        decoration: InputDecoration(hintText: loc.text('会话名称')),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.text('取消')),
        ),
        FilledButton(onPressed: _submit, child: Text(loc.text('保存'))),
      ],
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr(context, '复制失败，请重试'))));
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
