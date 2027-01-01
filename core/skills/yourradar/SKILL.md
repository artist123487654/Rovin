---
name: yourradar
description: Rovin 的新闻检索、私人简报、研究机会、信源和唤醒工具。
---

工作区就是当前目录。命令行可用 radar 和 runtime，Windows 下也可以用 radar.cmd 和 runtime.cmd。各子命令提供 --help。

## 接续研究

- docs/ME.md 记录个人背景和兴趣，docs/workdesk 存放研究笔记，都可以读写和整理。
- radar interests 查看独立的初筛兴趣摘要，--set "关注与排除项" 更新，--clear 清空。摘要会发给初筛模型，选取适合分享的内容。
- radar triage-list --brief 看新增候选，--all 查历史，--dropped 抽查漏报。系统自动记录上次成功唤醒时的候选版本。需要单独标记时可用 --consume-ids 2 14。

## 找证据

- radar latest --brief 和 radar search "关键词" --brief 查本地新闻库，--since 可按时间缩小范围。
- radar batch-read 12 34 56 批量取摘要，--full 包含正文。radar read 12 查看单篇，radar related 12 查关联。
- radar brief 查看当天简报，--date YYYY-MM-DD 查指定日期。radar opportunity --list 查看已有判断。

## 写给用户

radar brief --set "新进展" 按北京时间追加到当天。radar publish --file payload.json 可一次写入多项，也可只写其中一项。--file - 从标准输入读取，--dry-run 校验。

```json
{
  "brief": "想和你分享的新发现",
  "reviews": [{"group_id": 12, "decision": "selected", "why": "值得读的原因"}],
  "opportunities": [{
    "id": "stable-slug", "title": "一句话说清你的判断", "kind": "挑战",
    "thesis": "几条线索放在一起，可能怎样影响用户",
    "counter": "有什么相反的证据", "verify": "接下来看什么", "story_ids": [12, 34]
  }]
}
```

同一机会沿用原 ID，随证据更新。简报保留每次新增的内容，同一天相同正文只记一次。

## 调整观察范围

你可以自行搜索网页、寻找 RSS、编写和运行工具、分析数据，按研究需要建设和维护信源体系。

- radar sources --match 名称 域名 查订阅，--failing-only 查看故障。radar source test URL 试读，radar source add URL --name 名称 --category 分类 注册订阅。已知网站但缺少订阅地址时，也可用 radar source discover URL 查看页面里的订阅链接。试读和接入都可用 --json-map FILE 读取公开 JSON。
- 新订阅首次采集只收最近 24 小时发布的文章。无有效日期的按源顺序另取前 60 条不同条目。试读返回数不等于入库数。
- radar fetch --source ID --force 立即拉取。HTTP 429 会自动延迟重试，等待期间 --force 也不提前请求。不要因限流自行停用信源。radar source disable ID 停用并保留历史，enable ID 恢复，update ID 修改，restore 回退一次。
- tools/custom 可放自写工具。radar import --source custom-blog --name Blog --file posts.json 导入 JSON 数组，每条含 title、url，可带 id、summary、date。--dry-run 试读。
- 发现漏报、噪音或偏差时，可以自行调整初筛模型的提示词。radar triage-prompt 查看现有指引，--file prompt.md 或 --set "指引全文" 修改，下一轮初筛生效。--restore 回退上次修改，--reset 恢复默认。程序另行拼接兴趣摘要、短期关注和 JSON 输出格式。
- radar triage-config --set-fetch-interval 60 设置每 60 分钟采集一轮，拉完后统一初筛。--pause 暂停自动采集、初筛和新闻分析，--resume 恢复。分析方式与保留期见 --help。YOURRADAR_HOME 中的 TRIAGE_PROMPT.md、RADAR.json 和 TRIAGE_CONFIG.json 分别管理初筛提示、短期关注和运行配置。缩短保留期会清理旧闻。radar triage --dry-run 仍会调用模型。

## 安排跟进

你可以为任何后续工作安排唤醒。到点会开启新会话，在 --reason 里写清要做什么，必要时指向工作笔记。

- runtime wake --after 2h --reason "核对财报，见 docs/workdesk/财报.md" 安排一次任务，周期任务可用 --every 7d。
- runtime list 查看已有计划，runtime status 查看执行情况。已有任务可以用 runtime update ID --every 3d 改期，pause ID、resume ID、cancel ID 暂停、恢复、取消。
