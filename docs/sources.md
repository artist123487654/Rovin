# 管理来源

先按[配置指南](guide.md#运行命令前)选对主机。下文用 `radar` 表示该实例的命令。示例中的 `SITE_URL`、`FEED_URL`、`API_URL` 和 `SOURCE_ID` 都要换成实际值。发现、试读、添加和抓取都会访问对应网站。

## 订阅一个网站

1. 查重。用域名、名称或 ID 查询，结果包含停用项。已有同一订阅时直接复用，停用项按需执行 `radar source enable SOURCE_ID`。
2. 只有网页地址时先发现订阅，再用返回的 RSS 或 Atom 地址试读。已有订阅链接则直接试读。

```text
radar sources --match example.org
radar source discover SITE_URL
radar source test FEED_URL
```

3. 确认条目数大于零且首条标题符合预期。用户只要求试读时到此结束。需要订阅时再执行下面的命令，记下返回的 ID。

```text
radar source add FEED_URL --name "项目动态" --category releases
radar sources --match SOURCE_ID
```

4. 添加只保存来源。等下一轮自动采集，或在用户要求立即抓取时执行 `radar fetch --source SOURCE_ID --force`。用 `radar latest --source SOURCE_ID --limit 3` 查入库结果。

改名用 `radar source update SOURCE_ID --name "新名称"`。换网址时先试读并添加新源，确认入库后再用 `radar source disable SOURCE_ID` 停用旧源，保留历史。`radar source restore` 会把整份订阅表换回上次修改前的版本。先核对 `sources.previous.json`，避免覆盖其他修改。

## 订阅公开 JSON 接口

假设列表在 `data.posts`，每篇包含 `headline`、`link` 和 `id`。保存下面的 UTF-8 文件为 `map.json`，把字段换成实际路径。顶层就是数组时省略 `items`。`title` 和 `url` 必填，另可映射 `id`、`summary`、`date`。

```json
{"items":"data.posts","title":"headline","url":"link","id":"id"}
```

```text
radar source test API_URL --json-map map.json
radar source add API_URL --json-map map.json --name "项目公告"
```

映射只支持字段路径。试读结果和添加后的验收方法与 RSS 相同。需要鉴权或额外转换时，用下面的本地导入。

## 导入本地文章

让自定义拉取器输出 UTF-8 数组，存为 `items.json`。单次最多 5 MiB，`--file -` 可从标准输入读取。给导入源选一个未被订阅占用的 ID。

```json
[{"title":"示例版本发布","url":"https://example.org/releases/1","id":"release-1","summary":"新增离线阅读"}]
```

```text
radar import --source custom-demo --name "本地公告" --file items.json --dry-run
radar import --source custom-demo --name "本地公告" --file items.json --json
radar latest --source custom-demo --limit 3
```

第一行只预览。核对有效条数后再入库，最后查询标题。缺标题或有效 HTTP(S) 链接的条目会跳过，全部无效时命令失败。稳定 ID 便于修订同一篇文章，省略时按归一化网址去重。

导入不会注册周期订阅，`radar sources` 中看不到它。文章仍按统一保留期清理。需要定期运行拉取器时，另行安排执行和日志检查。
