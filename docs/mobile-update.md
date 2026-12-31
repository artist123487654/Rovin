# Android 版本更新与发布构建说明

## 更新检查机制

Rovin Android（`client/mobile`）接入 `https://github.com/artist123487654/Rovin` 的 GitHub 官方正式 Releases（`https://api.github.com/repos/artist123487654/Rovin/releases?per_page=20`）：

- **自动检查与节流**：应用启动首帧后及回到前台时触发静默检查，默认 6 小时节流窗口（记录在本地 `SharedPreferences`），并发请求自动去重；遇到 GitHub API 403/429 限流时解析 `Retry-After` / `X-RateLimit-Reset` 退避；自动检查失败后 5 分钟内不重复尝试。
- **语义版本与正式版过滤**：按 SemVer 2.0.0 规范解析与比较版本号（剥离 `v`/`V` 前缀与 `+build` 后缀），始终跳过 `draft`，默认跳过 `prerelease` 及预发布标签（仅当当前安装版自身为预发布版时纳入预发布）。当前安装版本通过 Android `PackageManager`（`yourradar/vault` 的 `appVersion` 方法）动态读取。
- **克制入口与手动检查**：
  - 仅在发现未忽略的新版本时，于首页顶部显示可单次关闭的单行提示条，并在底部「设置」图标右上角显示小圆点；无更新或离线时首页无提示。
  - 「设置 → 版本更新」（已连接与未连接模式均提供）展示当前版本与检查状态，支持随时手动检查（绕过 6 小时自动节流并重新呈现已忽略版本）、查看更新说明、忽略此版本或手动刷新。
- **离线容错**：8 秒超时、断网、DNS 失败或 Socket 异常均不抛未捕获错误；自动检查离线时保持静默且不覆盖已有有效更新缓存；手动检查返回简短离线提示。GitHub 仓库尚无公开正式发布（HTTP 404）时平静视为已是最新版本。
- **安全边界（不执行任意下载代码）**：下载与发布页链接严格限定为 HTTPS 且仅允许 `github.com/artist123487654/Rovin/releases...` 及 GitHub 官方 Release 资产域名（`objects.githubusercontent.com` / `release-assets.githubusercontent.com`），仅通过 `url_launcher` 外部系统浏览器打开，不申请 `REQUEST_INSTALL_PACKAGES`，不内置下载器或自动执行任何下载代码。
- **多 ABI 资产选择**：优先选择明确标注通用包（`universal` / `fat` / `all`）或唯一非特定 ABI 的通用 APK；当 Release 仅提供多 ABI 分包（如 `arm64-v8a` / `armeabi-v7a` / `x86_64`）、单个特定 ABI 包或多个难以区分的 APK 时，不再盲选首包，统一回退打开 GitHub 官方 Release 页面由用户自行选择。

## 正式签名与本地构建

`client/mobile/android/app/build.gradle.kts` 支持本地测试签名与正式发布签名两种模式：

- 本地开发使用 `flutter build apk --debug`。正式版包名为 `dev.rovin.rovin`，调试版另加 `.debug`。旧实验包 `dev.yourradar.yourradar` 可并存，新包需重新配对。
- **正式发布签名**：按优先级读取环境变量或 `client/mobile/android/key.properties`（已被 `.gitignore` 忽略，请勿提交凭据文件）：
  - 环境变量：`ROVIN_ANDROID_STORE_FILE`、`ROVIN_ANDROID_STORE_PASSWORD`、`ROVIN_ANDROID_KEY_ALIAS`、`ROVIN_ANDROID_KEY_PASSWORD`（兼容 `YOURRADAR_ANDROID_*` 前缀）。
  - `key.properties` 键名：`storeFile`、`storePassword`、`keyAlias`、`keyPassword`。
  - 仅提供部分字段、keystore 文件缺失，或构建 release 时缺少完整凭据时，Gradle 将直接报错中止，不会静默回退到调试签名。

## 已知限制

- 若目标 GitHub 仓库尚未发布公开正式 Release（接口返回 404），联网检查将平静报告已是最新版本；有新版本的弹窗、多 ABI 选包与外部跳转会在首个公开正式 Release 发布后生效。
- 正式公开发行前须使用独立的正式发布签名证书构建 APK，并保持后续升级沿用同一签名且递增 `versionCode`。
