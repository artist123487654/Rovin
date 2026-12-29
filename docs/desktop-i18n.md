# Windows 桌面端国际化（i18n）维护说明

Rovin Windows 桌面端使用轻量、静态类型的 TypeScript 双语方案，默认简体中文（`zh-CN`），支持离线即时切换与本机持久化，不改动新闻正文、助手回复或 `ME.md` 等用户内容。

## 模块结构

- `client/desktop/i18n.ts`：语言注册表 `LOCALES`、类型推导（`Locale` / `I18nKey`）、`normalizeLocale`、`getLocale`、`setLocale`、`t(key, vars?)`、`useI18n()` 及本地化日期/数字格式化。
- `client/desktop/i18n/common.ts`：主壳、导航、新闻阅读、运行统计、个人资料、主机管理、通用控件与会话选择词典。
- `client/desktop/i18n/settings.ts`：设置面板与版本更新弹窗词典。
- `client/desktop/i18n/chat.ts`：对话侧栏与工具工作记录词典。
- `client/desktop/response.cjs`：Electron 主进程轻量词典（`mt` / `setMainLocale`），由渲染进程通过 `window.radar.setLocale` 同步，用于本地化主进程 IPC 错误提示。

## 核心机制

1. **语言注册表与持久化**
   - `LOCALES` 以语言自称定义支持列表：`[{ locale: "zh-CN", label: "简体中文" }, { locale: "en-US", label: "English" }] as const`。
   - `Locale` 联合类型与 `normalizeLocale` 均从 `LOCALES` 自动推导；首项为默认语言（`zh-CN`）。
   - 语言偏好保存在 `localStorage` 的 `rovin.locale`（设备级，不随主机隔离）。切换时同步更新 `document.documentElement.lang`、通知所有 `useI18n()` 订阅者并同步至主进程。
2. **回退与插值**
   - `t(key, vars?)` 查找顺序：`DICT[locale][key] ?? DICT["zh-CN"][key] ?? key`。
   - 动态参数使用 `{name}` 占位符，编译期通过 `Record<keyof typeof *Zh, string>` 强制中英文键集合一致。
3. **内容边界**
   - 仅翻译界面文案、提示、按钮、空状态与错误消息；不翻译新闻标题/摘要/正文、RSS 来源名、用户提问、助手回复及 `ME.md` 正文。

## 跨端核心术语约定

| 中文 | 英文 |
|---|---|
| 今日重点 | Highlights |
| 初筛新闻 | News Feed |
| 潜在机会 | Opportunities |
| 我的收藏 | Saved |
| 关于我 | About Me |
| 初筛模型 | Screening model |
| 对话模型 | Chat model |
| 运行统计 | Activity |
| 主机连接 | Hosts |

## 新增语言步骤

1. 在 `client/desktop/i18n.ts` 的 `LOCALES` 追加新条目（如 `{ locale: "ja-JP", label: "日本語" }`）。
2. 在 `client/desktop/i18n/{common,settings,chat}.ts` 新增对应词典并在 `i18n.ts` 的 `DICT` 挂载（TypeScript 会校验键完整）。
3. 在 `client/desktop/response.cjs` 的 `MAIN_DICT` 补充对应主进程错误词典，`setMainLocale` 会自动匹配已注册的语言。
4. 运行 `cd client/desktop && npm run build` 校验类型与打包，再通过隔离 Electron 验收核对布局。

在根目录运行 `node --test client/desktop/i18n.test.cjs`，检查跨模块重复键、语言键集合、动态参数和主进程地区代码回退。
