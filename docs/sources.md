# 来源管理与 Agent 自定义导入

Rovin（YourRadar）提供三层低耦合来源接入方式，Core 始终只处理声明式数据，不执行用户脚本：

1. **RSS / Atom 订阅**：`radar source discover / test / add URL`，写入 `YOURRADAR_HOME/sources.json`，由 `radar fetch` 按统一间隔定时拉取。
2. **公开 JSON 接口**：`radar source test / add URL --json-map map.json`，通过声明式字段映射（`items`、`title`、`url`、`id`、`summary`、`date`）写入 `sources.json`，同样由 `radar fetch` 定时拉取。
3. **本地 JSON 导入（`radar import`）**：供 Agent 自写拉取器将结果直接入库，**无需修改 Core**。

## `radar import` 命令

```powershell
python yourradar.py radar import `
  --name "来源显示名" `
  --source custom-my-feed `
  --file items.json `
  [--category import] `
  [--dry-run] `
  [--json]
```

说明：
- `--file` 支持本地文件路径（上限 5 MiB）或 `-`（从标准输入读取）。
- 复用 `core/tools/radar/json_parser.py` 解析与 `IntelligenceDB.ingest_entries` 入库，自动完成 URL 归一化、HTML 清理、日期解析、重复跳过、修订记录（`item_revisions`）、跨源主题分组和 FTS5 索引更新。
- `--dry-run` 仅做格式、条目与来源隔离校验并预览，不创建也不修改 `radar.db`。

### 输入 JSON 数组格式

顶层必须是 JSON 数组，每个元素为对象：

```json
[
  {
    "title": "标题（必填）",
    "url": "https://example.org/post/1（必填，仅允许 http/https）",
    "id": "stable-id-1（可选，建议填写以支持按 ID 更新与修订记录）",
    "summary": "摘要文本，支持自动去 HTML 标签并截断至 1200 字（可选）",
    "date": "2026-12-29T08:00:00Z 或 RFC2822 / Unix 秒或毫秒时间戳（可选）"
  }
]
```

- 缺少 `title` 或 `url`（或 `url` 非 `http`/`https`，如 `javascript:`、`file:`）的条目会被跳过；若全部条目无效或顶层非数组，命令以退出码 `2` 失败。
- 未提供 `id` 时按归一化后的 `url` 去重；提供稳定 `id` 时，同一 `id` 的标题/摘要/链接变更会记录历史修订并更新主题组。

### 与 RSS 源的隔离保证

- **不写 `sources.json`，不写数据库 `sources` 表**：导入源不会被 `radar fetch`（包括后台定时采集或 `radar fetch --source ID --force`）自动发起网络请求。
- **禁止 ID 冲突**：若 `--source ID` 与 `sources.json` 或数据库 `sources` 表中已有来源重名（不区分大小写），`radar import` 会直接拒绝，防止污染既有订阅源。
- **不执行任何脚本**：`radar import` 只读取字节并解析 JSON，传入 `.py`/`.sh` 等脚本文件会直接因非法 JSON 失败。

## Agent 自写拉取器示例

Agent 可在工作区 `workspace/tools/custom/` 下自行编写拉取脚本，输出标准 JSON 数组后通过 `radar import` 校验并入库，再按需配合 `radar triage` / `runtime signal`：

```powershell
# 1. 拉取器生成本地 JSON（示例：保存为临时文件或直接输出到 stdout）
python workspace/tools/custom/my_fetcher.py > items.json

# 2. 先预览校验（不写库）
radar import --name "自定义采集器" --source custom-demo --file items.json --dry-run

# 3. 正式入库（支持重复运行自动去重、按 id 记录更新）
radar import --name "自定义采集器" --source custom-demo --file items.json --json

# 4. 也可直接通过管道导入
python workspace/tools/custom/my_fetcher.py | radar import --name "自定义采集器" --source custom-demo --file -

# 5. 查询已入库内容（与 RSS 条目共用检索、阅读、初筛与发布链路）
radar latest --source custom-demo
radar search "关键词" --source custom-demo
```

## 已知限制

- `radar import` 导入的来源仅存在于 `items` 表，不写入 `sources.json` 和 `sources` 表，因此不会出现在 `radar sources` 定时源健康列表中，也不受 `radar source enable/disable` 管理；若需周期执行自定义拉取器，需由 Agent 或外部调度器自行触发脚本并调用 `radar import`。
- 导入条目仍遵循 `radar prune` 的统一保留天数策略。
- 单个导入文件/标准输入上限为 5 MiB，且仅支持顶层扁平 JSON 数组（如需嵌套路径映射，公开 HTTP 接口可使用 `radar source add --json-map`，或由拉取器先转换为上述扁平数组）。

## 查询订阅和故障

使用 `radar sources --match python pypi.org` 按来源名、URL 或 ID 查找任一关键词，包括已停用的来源。用 `radar sources --failing-only` 查看连续错误。遇到源地址变更先试读，按需停用旧源并保留历史。
