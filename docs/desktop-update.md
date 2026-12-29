# Windows 桌面端版本更新检查

Rovin（原 YourRadar）Windows 桌面端在保持源码部署为主与单色报刊风格的前提下，接入了 `github.com/artist123487654/Rovin` 正式 GitHub Releases 的版本检查能力。

## 机制说明

1. **检查目标与语义版本（SemVer 2.0.0）**
   - 查询 `https://api.github.com/repos/artist123487654/Rovin/releases?per_page=20`。
   - 默认只比较**正式 Release**：自动忽略 `draft`、非语义化标签及 `prerelease`（仅当本地版本本身为预发布版时才纳入预发布比较）。
   - 当前版本从 `client/desktop/package.json` 读取（`1.7.0`，与 Android 发布版本对齐），避免开发/源码模式下误读 Electron 版本号。
   - Electron 主进程通过 `net.fetch` 沿用系统代理配置，并设置 8 秒超时与 `credentials: "omit"`。

2. **启动自动检查与缓存节流**
   - 窗口加载后约 0.8 秒发起一次非阻塞后台检查，不弹出阻塞窗口、不影响离线或正常阅读。
   - 状态持久化在 Electron `userData` 目录下的 `update-check.json`（不写入项目源码目录）。
   - **节流窗口**：常规结果（发现新版本、已是最新、暂无正式发布、已忽略）缓存 **6 小时**；离线或请求错误退避 **15 分钟**；并发检查自动合并去重；升级版本后缓存自动失效。
   - 手动检查绕过本地 TTL 节流，并支持携带 `If-None-Match`（ETag）在 `304 Not Modified` 时复用缓存以节省 GitHub API 配额。

3. **安全与源码部署边界**
   - **无静默下载或执行远端代码**：所有更新入口按钮仅通过系统浏览器打开官方 Release 页面。
   - `sanitizeReleaseUrl` 严格校验链接必须为 `https://github.com/artist123487654/Rovin/releases` 及其子路径，异常链接统一回退至官方 Releases 列表页。
   - 源码更新方式：查看 Release 说明后执行 `git pull`，在 `client/desktop` 运行 `npm ci && npm run build`，升级后重启主机与桌面端。
   - 本地隔离测试支持 `YOURRADAR_UPDATE_API` 覆盖，但仅接受回环地址（`127.0.0.1` / `localhost` / `[::1]`），其余地址自动忽略。

4. **交互入口与兼容状态**
   - **顶栏入口**：启动自动检查发现未忽略的新版本时，顶部右侧出现单色胶囊按钮 `新版本 vX.Y.Z`，点击打开更新详情弹窗（含安全渲染后的 Release Notes、源码升级指引、忽略此版本、稍后提醒、前往 Release 页面）。
   - **设置 → 关于与更新**：独立于主机在线状态，随时可查看当前版本、上次检查时间与缓存状态，支持手动「检查更新」、查看/取消忽略新版本或直接打开 GitHub Releases。
   - **离线 / 无 Release / 故障**：启动阶段静默不打扰；手动检查时分别清晰提示「当前离线或无法连接 GitHub」「仓库暂未发布正式 GitHub Release」或具体 HTTP / 限流错误。

## 实现文件

- `client/desktop/update.cjs`：SemVer 解析比较、Release 筛选、URL 白名单、缓存节流、ETag 304 与状态持久化。
- `client/desktop/main.cjs` / `client/desktop/preload.cjs` / `client/desktop/shared.tsx`：主进程 IPC（`update`：`state` / `check` / `ignore` / `open`）与类型定义。
- `client/desktop/UpdateModal.tsx` / `client/desktop/Settings.tsx` / `client/desktop/app.tsx` / `client/desktop/desktop.css`：顶栏入口、更新弹窗与「设置 → 关于与更新」。
- `client/desktop/update.test.cjs`：Node 单元测试（SemVer、草稿/预发布过滤、URL 校验、404/空列表/离线/限流/304、缓存节流与忽略持久化）。
- `client/desktop/acceptance.cjs`：补齐 `update.cjs` 与 `package.json` 的隔离复制清单。

## 验证记录与限制

- **单元测试**：`cd client/desktop && node --test update.test.cjs`（5/5 通过）。
- **构建检查**：`cd client/desktop && npm run build`（`tsc --noEmit` 与 `vite build` 均通过）。
- **Electron Mock 实测**（隔离目录，本地回环模拟 GitHub API 并拦截 `shell.openExternal`）：
  - 启动自动检查跳过 draft `v1.7.0` 与 beta `v1.6.1-beta.1`，正确命中 `v1.6.0` 并展示顶栏入口与详情弹窗，校验跳转 URL 为官方 Release 页面。
  - 验证 6 小时 TTL 缓存命中、忽略版本持久化、手动检查绕过缓存并发送 `If-None-Match` 触发 `304`。
  - 验证 `404` / 空列表显示「暂无正式发布」、`HTTP 502` 显示失败提示、服务端关闭后显示「当前离线」，全过程无崩溃或错误条污染阅读页。
- **既有交互回归**：重跑 `node client/desktop/acceptance.cjs <临时目录>`，18 项交互与截图全部通过。
- **已知限制**：
  - 本次验证基于本地回环 mock 服务，尚未对线上真实发布后的 `github.com/artist123487654/Rovin` Release（仓库当前可能尚未发布正式 tag）执行端到端下载升级演练。
  - 未接入安装包自动下载、校验和原地覆盖升级；Windows 源码部署仍需手动拉取源码并重新构建，升级后需重启常驻主机与桌面端。
  - 未登录状态下受 GitHub API 匿名速率限制（每小时约 60 次/IP），依赖 6 小时缓存节流与 ETag 缓解。
