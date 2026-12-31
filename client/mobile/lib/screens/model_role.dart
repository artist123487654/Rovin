import 'package:material_ui/material_ui.dart';

import '../services/mobile_controller.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'personal.dart';

class ModelRoleSheet extends StatefulWidget {
  const ModelRoleSheet({
    super.key,
    required this.controller,
    required this.config,
    required this.screen,
  });
  final MobileController controller;
  final Map<String, dynamic> config;
  final bool screen;
  @override
  State<ModelRoleSheet> createState() => _ModelRoleState();
}

class _ModelRoleState extends State<ModelRoleSheet> {
  bool get screen => widget.screen;
  Map<String, dynamic> get cfg => widget.config;
  String get role => screen ? 'triage' : 'agent';
  String get urlField => screen ? 'triageEndpoint' : 'endpoint';
  String get keyField => screen ? 'triageKey' : 'key';
  String get clearField => screen ? 'clearTriageKey' : 'clearKey';
  bool get managed => cfg[screen ? 'triageManaged' : 'managed'] == true;
  bool get hasKey => cfg[screen ? 'triageHasKey' : 'hasKey'] == true;
  late final url = TextEditingController(text: cfg[urlField]);
  late final secret = TextEditingController(text: cfg[keyField] ?? '');
  late String model = cfg[role];
  late String engine = screen ? 'api' : cfg['engine'];
  late String instance = cfg['nativeId'] ?? '';
  late bool clear = cfg[clearField] == true;
  bool visible = false;
  late final instances = widget.controller
      .modelCatalog('agents', const {})
      .then((v) => (v['instances'] as List? ?? []).whereType<Map>().toList())
      .catchError((_) => <Map>[]);
  @override
  void dispose() {
    url.dispose();
    secret.dispose();
    super.dispose();
  }

  void changeEndpoint(String address) {
    setState(() {
      secret.clear();
      clear = false;
      model = '';
    });
  }

  Future<void> chooseModel() async {
    final native = engine != 'api';
    final args = <String, dynamic>{
      if (native) ...{
        'engine': engine,
        'nativeId': instance,
      } else ...{
        'role': role,
        'endpoint': url.text.trim(),
        'key': secret.text,
      },
    };
    Future<Map<String, dynamic>> load(bool fresh) => widget.controller
        .modelCatalog(native ? 'native' : 'models', args, refresh: fresh);
    var pending = load(false);
    var query = '';
    final pick = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (ctx, update) {
          final loc = l10n(ctx);
          void reload() => update(() => pending = load(true));
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: FractionallySizedBox(
              heightFactor: .76,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          loc.text(screen ? '初筛/翻译模型' : 'Agent 模型'),
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: loc.text('刷新'),
                        onPressed: reload,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: loc.text('搜索模型'),
                    ),
                    onChanged: (v) =>
                        update(() => query = v.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: FutureBuilder<Map<String, dynamic>>(
                      future: pending,
                      builder: (ctx, snap) {
                        if (snap.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final all = (snap.data?['models'] as List? ?? [])
                            .whereType<String>();
                        if (snap.hasError || all.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  snap.hasError
                                      ? loc.message(snap.error.toString())
                                      : loc.text('没有匹配的模型'),
                                ),
                                TextButton(
                                  onPressed: reload,
                                  child: Text(loc.text('重试')),
                                ),
                              ],
                            ),
                          );
                        }
                        final names = all
                            .where((n) => n.toLowerCase().contains(query))
                            .toList();
                        if (names.isEmpty) {
                          return Center(child: Text(loc.text('没有匹配的模型')));
                        }
                        return ListView.builder(
                          itemCount: names.length,
                          itemBuilder: (_, i) => ListTile(
                            title: Text(names[i]),
                            trailing: names[i] == model
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () => Navigator.pop(ctx, names[i]),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && pick != null) setState(() => model = pick);
  }

  Future<void> chooseEngine() async {
    final pick = await showModalBottomSheet<(String, String)>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => FutureBuilder<List<Map>>(
        future: instances,
        builder: (ctx, s) {
          final loc = l10n(ctx);
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                if (s.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(),
                for (final k in const [
                  'api',
                  'codex',
                  'opencode',
                  'claude',
                  'antigravity',
                  'cursor',
                ])
                  for (final item in <Map>[
                    {'id': '', 'label': loc.engineLabel(k)},
                    ...?(s.data?.where(
                      (m) => m['engine'] == k && m['id'] != '',
                    )),
                  ])
                    ListTile(
                      leading: Icon(
                        k == 'api'
                            ? Icons.key_outlined
                            : Icons.terminal_rounded,
                      ),
                      title: Text(item['label']),
                      trailing: engine == k && instance == item['id']
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () =>
                          Navigator.pop(ctx, (k, item['id'] as String)),
                    ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted || pick == null || pick == (engine, instance)) return;
    setState(() {
      engine = pick.$1;
      instance = pick.$2;
      model = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = l10n(context);
    final p = AppPalette.of(context);
    final current = url.text.trim().replaceFirst(RegExp(r'/+$'), '');
    final saved =
        hasKey &&
        current == cfg[screen ? 'savedTriageEndpoint' : 'savedEndpoint'];
    final provider = providers
        .where((o) => o.$3 == current && current.isNotEmpty)
        .firstOrNull;
    final invalid =
        engine == 'api' &&
        hasKey &&
        !saved &&
        !clear &&
        secret.text.trim().isEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.text(screen ? '初筛/翻译模型' : '研究与对话'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: invalid
                      ? null
                      : () => Navigator.pop(context, <String, dynamic>{
                          role: model,
                          if (!screen) ...{
                            'engine': engine,
                            'nativeId': instance,
                          },
                          if (engine == 'api') ...{
                            urlField: current,
                            keyField: secret.text,
                            clearField: clear,
                          },
                        }),
                  child: Text(loc.text('完成')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!screen)
              FutureBuilder<List<Map>>(
                future: instances,
                builder: (context, snap) {
                  final label = snap.data
                      ?.where(
                        (e) => e['engine'] == engine && e['id'] == instance,
                      )
                      .firstOrNull?['label'];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(loc.text('Agent 接入方式')),
                    subtitle: Text(
                      instance.isEmpty
                          ? loc.engineLabel(engine)
                          : label ?? loc.text('检查主机实例'),
                    ),
                    trailing: const Icon(Icons.expand_more),
                    onTap: chooseEngine,
                  );
                },
              ),
            if (engine == 'api') ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: !managed,
                leading: provider == null
                    ? const Icon(Icons.dns_outlined)
                    : providerLogo(context, provider.$1),
                title: Text(loc.text('选择服务商')),
                subtitle: provider == null
                    ? null
                    : Text(loc.providerName(provider.$1, provider.$2)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final address = await chooseProvider(context, url.text);
                  if (mounted && address != null && address != url.text) {
                    url.text = address;
                    changeEndpoint(address);
                  }
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: url,
                enabled: !managed,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(labelText: loc.text('API 地址')),
                onChanged: changeEndpoint,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: secret,
                enabled: !managed,
                obscureText: !visible,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(() => clear = false),
                decoration: InputDecoration(
                  labelText: 'API Key',
                  hintText: loc.text(
                    managed
                        ? '由主机管理'
                        : saved && !clear
                        ? '已保存 · 留空沿用'
                        : '输入密钥',
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      visible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () => setState(() => visible = !visible),
                  ),
                ),
              ),
              if (hasKey && !managed)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      clear = !clear;
                      secret.clear();
                    }),
                    child: Text(
                      loc.text(clear ? '将于保存后移除密钥 · 撤销' : '移除密钥'),
                      style: TextStyle(color: p.coral),
                    ),
                  ),
                ),
              if (invalid)
                Text(
                  loc.text('更换地址后请重新输入密钥'),
                  style: TextStyle(color: p.coral),
                ),
            ],
            const Divider(height: 26),
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: engine == 'api' && clear ? null : chooseModel,
              title: Text(loc.text('选择模型')),
              subtitle: model.isEmpty ? null : Text(model),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (model.isNotEmpty)
                    IconButton(
                      tooltip: loc.text('清空'),
                      icon: const Icon(Icons.close, size: 17),
                      onPressed: () => setState(() => model = ''),
                    ),
                  const Icon(Icons.expand_more),
                ],
              ),
            ),
            Text(
              loc.text(
                screen
                    ? '初筛和新闻翻译共用此模型。留空时仅采集。'
                    : engine == 'api'
                    ? '通过 OpenCode 使用此 API。'
                    : '使用主机上的原生登录。留空时暂停 Agent 执行。',
              ),
              style: TextStyle(fontSize: 13, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}
