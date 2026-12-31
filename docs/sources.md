# 信源管理指南

Rovin 支持三类信息来源：**RSS / Atom 订阅**、**公开 JSON 接口** 和 **本地文章导入**。

日常添加或开关订阅可以直接告诉研究 Agent（例如「帮我订阅这个博客的 RSS」），也可以按以下命令行步骤在主机上精确操作（`radar` 的调用环境配置见 [命令行速查](guide.md#6-命令行速查供进阶用户与-agent-使用)）。

> 提示：发现、试读、添加与抓取命令都会向目标站点发起网络请求。

---

## 1. 订阅 RSS / Atom 网站

按「查重 → 发现/试读 → 添加 → 抓取验证」四步操作：

```text
# 1. 先查重（包含已停用来源；若已存在可直接 radar source enable SOURCE_ID）
radar sources --match example.org

# 2. 若只有网站首页地址，先自动发现订阅链接
radar source discover https://example.org

# 3. 试读订阅，确认条目数 > 0 且标题正常
radar source test https://example.org/feed.xml

# 4. 正式添加订阅并记下返回的 SOURCE_ID
radar source add https://example.org/feed.xml --name "项目动态" --category releases
```

添加后会自动随下一轮采集拉取；如需立刻抓取验证：

```text
radar fetch --source SOURCE_ID --force
radar latest --source SOURCE_ID --limit 3
```

### 日常维护

| 操作 | 命令 |
| --- | --- |
| 修改显示名称 | `radar source update SOURCE_ID --name "新名称"` |
| 更换订阅地址 | 先试读并添加新源，确认入库后再 `radar source disable 旧ID`（保留历史文章） |
| 停用 / 启用来源 | `radar source disable SOURCE_ID` / `radar source enable SOURCE_ID` |
| 回退整份订阅表 | `radar source restore`（恢复到 `sources.previous.json`，操作前请先核对） |

---

## 2. 接入公开 JSON 接口

如果目标站点没有 RSS，但提供公开的 JSON 列表接口，只需写一份字段映射文件 `map.json`（UTF-8）：

- `title` 和 `url` 为必填字段；
- 可选映射 `id`、`summary`、`date`；
- 若 JSON 顶层本身就是数组，省略 `items` 字段即可；若列表在嵌套路径（如 `data.posts`）下，则填入对应路径。

示例 `map.json`：

```json
{"items": "data.posts", "title": "headline", "url": "link", "id": "id"}
```

试读并添加：

```text
radar source test https://api.example.org/posts --json-map map.json
radar source add https://api.example.org/posts --json-map map.json --name "项目公告"
```

> 字段映射仅支持直接路径取值。如果接口需要鉴权或复杂数据转换，请使用下方的「导入本地文章」。

---

## 3. 导入本地文章（自定义脚本接入）

如果你有自己的爬虫、监控脚本或内部系统，只需把数据整理成 UTF-8 JSON 数组（单次最大 5 MiB，支持 `--file -` 从标准输入读取），即可直接导入 Rovin：

示例 `items.json`：

```json
[
  {
    "title": "示例版本发布",
    "url": "https://example.org/releases/1",
    "id": "release-1",
    "summary": "新增离线阅读支持"
  }
]
```

预览并导入（为导入源指定一个未被现有订阅占用的 `SOURCE_ID`）：

```text
# 1. 先预览，核对有效条目数
radar import --source custom-demo --name "本地公告" --file items.json --dry-run

# 2. 正式入库
radar import --source custom-demo --name "本地公告" --file items.json --json

# 3. 核对入库结果
radar latest --source custom-demo --limit 3
```

**注意事项：**
- 缺少 `title` 或有效 `http(s)` 链接的条目会自动跳过；若全部无效则命令报错。
- 提供稳定的 `id` 可以在后续更新同一篇文章；省略时按归一化网址自动去重。
- 本地导入不会注册为周期订阅（`radar sources` 中不显示），但文章同样遵循统一的新闻保留期清理规则。
