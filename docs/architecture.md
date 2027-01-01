# 接手 Rovin

> [English](architecture.en.md)

单用户主机服务多个阅读客户端。采集和初筛可以脱离 Agent 运行。主机把对话、定时和事件交给用户选择的原生 Agent。它可以读写 Markdown、研究网页、使用 CLI，也可以决定暂时没有值得发布的内容。

## 先看哪里

| 想改什么 | 入口 | 边界 |
| --- | --- | --- |
| 启动、初始化、后台采集 | `rovin.py`、`core/settings.py` | 用户目录和源码分离 |
| 订阅、入库、初筛、检索与发布 | `core/tools/radar/` | CLI、服务和定时采集复用相同的数据操作 |
| 消息、定时和事件 | `core/runtime/jobs.py` | 队列与运行状态，不编排研究步骤 |
| 原生 Agent | `core/harness/turn.ts`、`agents.ts` | 在工作区启动 CLI，传递会话、工具事件、审批和用量 |
| 主机与设备 | `server/host.py`、`server/tailnet.py` | 认证、直连与设备管理，移动快照与读写路由在 `core/tools/radar/mobile.py` |
| 阅读和交互 | `client/desktop`、`client/mobile` | Windows 使用 Electron，Android 使用 Flutter |

Agent 使用独立上下文。OpenCode API 模式通过短时本机凭据转发模型请求。原生模式沿用 CLI 登录与会话。新增工具先考虑原生能力，避免在主机里实现第二套搜索、规划或记忆系统。

## 文件的生命周期

Windows 源码部署双击 `Rovin.cmd`，命令行使用 `rovin.py`。`start.cmd` 和 `yourradar.py` 兼容原有启动方式。源码部署沿用 `YOURRADAR_HOME` 和 `.yourradar`。Windows 安装版有独立的启动器和数据目录，见[安装表](install.md)。

- `core/docs/`、`core/AGENTS.md`、`core/skills/` 是种子文件。初始化得到 `workspace/`，下次启动保留用户改动。更新内置 Skill 时，在 `rovin.py` 添加上一版原文的 SHA-256 指纹（UTF-8、换行统一 LF）。只升级识别出来的旧模板。
- `workspace/bin` 由启动器生成。Agent 在工作区调用 `radar` 和 `runtime`。开发时可以用 `python rovin.py radar ...` 或 `python rovin.py runtime ...` 调用同一入口。
- `radar.db` 保存新闻、修订、分组、初筛、阅读和发布结果。`runtime.db` 保存任务、队列、对话及原生会话绑定。主机的完整备份应包括两者和整个工作区。原生 CLI 登录及其外部历史可能需要单独迁移。
- 调整 [订阅与定时计划](guide.md) 通常无需改核心代码。自定义脚本留在工作区，运行权属于安装它的用户或 Agent。没有自动执行订阅内容的插件入口。

## 在隔离环境验证

在 Windows 的 PowerShell 中从仓库根目录开始。保持测试数据目录与生产目录分离。

```powershell
$env:YOURRADAR_HOME = Join-Path $env:TEMP ("rovin-test-" + [guid]::NewGuid())
python rovin.py init
python rovin.py radar sources --match BBC
python rovin.py runtime status
python -m unittest discover -s tests
node --test core/harness/opencode-runtime.test.ts client/desktop/update.test.cjs client/desktop/i18n.test.cjs
```

在 `client/desktop` 执行 `npm ci`、`npm run build`，再用 `node acceptance.cjs` 指定一个仓库外的截图目录。在 `client/mobile` 执行 `flutter pub get`、`flutter analyze` 和 `flutter test`。客户端需要实测重启、断线重连、升级以及同一条消息从两端查看的结果。

## 界面语言

两端的语言是设备偏好。仅翻译产品拥有的界面文字，保留新闻、模型 ID、命令输出、个人资料及来往消息。API 的枚举值和时间戳保持稳定，由客户端格式化。

- Windows 词典按阅读、设置、对话区分，位于 `client/desktop/i18n/`，通过 `node --test client/desktop/i18n.test.cjs` 校验。
- Android 参考 `client/mobile/lib/l10n/en.dart` 增加词典，在同目录 `app_localizations.dart` 注册语言和自称，核对 `AppLanguage` 的偏好读取、`supportedLocales` 和系统语言回退。日期、数量单位、错误文本与占位符集中处理。用 `flutter test test/l10n_test.dart` 验证即时切换和原文保留。较窄的底栏可以使用短标签。
- 新语种要在未连接、已连接、冷启动和主机切换后分别检查，覆盖小窗口、移动端大字号、时间与计数为 0、1 和多条的场景。

## 发布前




统一桌面 package.json 与锁文件、移动 pubspec 和正式标签的语义版本。Android 还需要递增构建号并沿用签名。先备份旧环境，验证升级和恢复，再创建与版本号对应的 GitHub Release（首发 `v0.1.0-beta` 标记为预发布）。个人调试签名的 APK 不用于公开发布。不要提交主机数据、令牌、证书或签名配置。

### 主机内容语言与升级

`core/language.py` 将内容语言保存在各主机的 `LANGUAGE.json`。已认证设备通过 `control/language` 显式修改。请求通过 `Accept-Language` 选择错误提示的语言，不影响共享主机。
数据库版本 7 增加标题译文元数据与按文章、目标语言、原文类型区分的缓存，读取时还需匹配原文指纹。保留旧中文字段，升级不触发翻译。
