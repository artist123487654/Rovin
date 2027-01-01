"""Human-readable CLI labels. Structured JSON fields are locale independent."""

CLI_MESSAGES = {
    "published": {
        "en": 'Published: {0}Z',
        "zh": '发布: {0}Z',
    },
    "fetched": {
        "en": 'Fetched: {0}Z (publication time unknown)',
        "zh": '抓取: {0}Z (发布时间未知)',
    },
    "unknown_time": {
        "en": 'Time unknown',
        "zh": '时间未知',
    },
    "collected": {
        "en": 'Fetched {0}Z',
        "zh": '抓{0}Z',
    },
    "extra_sources": {
        "en": '{0}+{1} sources',
        "zh": '{0}+{1}源',
    },
    "source_counts": {
        "en": '[{0} sources/{1} items]',
        "zh": '[{0}源/{1}条]',
    },
    "excerpt": {
        "en": '    Summary: {0}',
        "zh": '    摘要: {0}',
    },
    "updated": {
        "en": ' (Updated)',
        "zh": ' (更新)',
    },
    "help_prompt": {
        "en": 'Inspect or edit screening instructions',
        "zh": '查看或调整下一轮初筛的筛选指引',
    },
    "help_text": {
        "en": 'New instructions',
        "zh": '新指引全文',
    },
    "help_file": {
        "en": 'UTF-8 file, or - for standard input',
        "zh": 'UTF-8 文本路径，- 表示标准输入',
    },
    "help_restore": {
        "en": 'Restore the previous instructions',
        "zh": '恢复上次修改前的指引',
    },
    "help_reset": {
        "en": 'Restore built-in instructions',
        "zh": '恢复产品默认指引',
    },
    "help_profile": {
        "en": 'Edit the screening profile without reading ME.md',
        "zh": '查看或更新可发给初筛模型的兴趣摘要，不读取 ME.md',
    },
    "help_set": {
        "en": 'Save non-private preferences, up to 1200 characters',
        "zh": '保存不含隐私的偏好，最多 1200 字',
    },
    "help_clear": {
        "en": 'Clear preferences',
        "zh": '清空兴趣摘要',
    },
    "help_screen": {
        "en": 'Run stateless model triage and activation checks',
        "zh": 'Run stateless 模型 triage and activation checks',
    },
    "no_previous": {
        "en": 'No previous instructions to restore',
        "zh": '还没有可以恢复的初筛指引',
    },
    "empty_prompt": {
        "en": 'Empty instructions. Use --reset for defaults',
        "zh": '指引为空，可用 --reset 恢复默认指引',
    },
    "profile_length": {
        "en": 'Use 1–1200 characters or --clear',
        "zh": '兴趣摘要需 1 至 1200 字，用 --clear 清空',
    },
    "empty_profile": {
        "en": 'Screening profile is empty',
        "zh": '未设置初筛兴趣摘要',
    },
    "fetch": {
        "en": 'Fetch complete: attempted={0} ok={1} 304={2} failed={3} not_due={4} disabled={5}',
        "zh": 'Fetch完成: attempted={0} ok={1} 304={2} failed={3} not_due={4} disabled={5}',
    },
    "import_stats": {
        "en": 'Imported: +{0} new, {1} updated, {2} new groups, {3} duplicates skipped, {4} excluded on first fetch',
        "zh": '入库统计: +{0} 新条目, {1} 更新, {2} 新主题组, {3} 重复跳过, {4} 首次采集规则过滤',
    },
    "retry": {
        "en": '  [429] {0} rate limited, retry after {1}',
        "zh": '  [429] {0} 限流中，{1} 起重试',
    },
    "latest": {
        "en": 'Latest stories ({0}/{1} groups):',
        "zh": '最新情报 ({0}/{1} 组):',
    },
    "unread": {
        "en": 'Unread stories [cursor={0} seq={1} max={2} order={3}] ({4}/{5} groups):',
        "zh": '未读情报 [cursor={0} seq={1} max={2} order={3}] ({4}/{5} 组):',
    },
    "marked": {
        "en": 'Marked {0} groups read, safe cursor seq={1}',
        "zh": '已标记 {0} 组已读，安全游标 seq={1}',
    },
    "search": {
        "en": "Search '{0}' ({1}/{2} groups):",
        "zh": "检索 '{0}' ({1}/{2} 组):",
    },
    "reset_cursor": {
        "en": 'Cursor reset {0} -> seq=0',
        "zh": '已重置游标 {0} -> seq=0',
    },
    "advance_cursor": {
        "en": 'Cursor advanced {0} -> seq={1}',
        "zh": '已推进游标 {0} -> seq={1}',
    },
    "set_cursor": {
        "en": 'Cursor set {0} -> seq={1}',
        "zh": '已设置游标 {0} -> seq={1}',
    },
    "group_info": {
        "en": '{0} | Updated: {1} | Sources: {2} | Items: {3}',
        "zh": '{0} | 更新: {1} | 来源数: {2} | 条目数: {3}',
    },
    "updated_tag": {
        "en": ' [Updated]',
        "zh": ' [更新]',
    },
    "title": {
        "en": 'Title: {0}',
        "zh": '标题: {0}',
    },
    "link": {
        "en": 'URL: {0}',
        "zh": '链接: {0}',
    },
    "summary": {
        "en": 'Summary: {0}',
        "zh": '摘要: {0}',
    },
    "body": {
        "en": '\nBody:\n{0}',
        "zh": '\n正文:\n{0}',
    },
    "revisions": {
        "en": '\nRevisions ({0}):',
        "zh": '\n历史版本 ({0}):',
    },
    "related": {
        "en": 'Stories related to #{0} “{1}” ({2}):',
        "zh": '与 #{0} 《{1}》 相关的主题 ({2}):',
    },
    "trending": {
        "en": 'Trending stories ({0}/{1} groups):',
        "zh": '热点主题 ({0}/{1} 组):',
    },
    "sources": {
        "en": 'Source status ({0}):',
        "zh": '信息源状态 ({0}):',
    },
    "retry_after": {
        "en": '429 retry after {0}',
        "zh": '429 等待至 {0}',
    },
    "library": {
        "en": 'Rovin library stats ({0}, {1} bytes)',
        "zh": 'Rovin 情报库统计 ({0}, {1} bytes)',
    },
    "counts": {
        "en": '  Items: {0} | Groups: {1} (Multi-source groups: {2})',
        "zh": '  条目: {0} | 主题组: {1} (多源组: {2})',
    },
    "activity": {
        "en": '  Last 24h: {0} | Last 7d: {1} (known publication times up to now)',
        "zh": '  近24h: {0} | 近7d: {1} (仅统计明确发布时间且≤当前)',
    },
    "unread_count": {
        "en": '  Unread({0}): {1} groups (cursor_seq={2}/{3})',
        "zh": '  未读({0}): {1} 组 (cursor_seq={2}/{3})',
    },
    "health": {
        "en": '  Sources: {0}/{1} enabled, {2} healthy, {3} failed',
        "zh": '  来源: {0}/{1} 启用, {2} 正常, {3} 异常',
    },
    "categories": {
        "en": '  Categories: {0}',
        "zh": '  分类: {0}',
    },
    "cleanup": {
        "en": '{0}Cleanup complete (Keep {1} days, cutoff={2}): items=-{3}, groups=-{4}, revisions=-{5}, read_marks=-{6}, updated_groups={7}',
        "zh": '{0}清理完成 (保留 {1} 天, cutoff={2}): items=-{3}, groups=-{4}, revisions=-{5}, read_marks=-{6}, updated_groups={7}',
    },
    "vacuum": {
        "en": '  Completed VACUUM: {0} -> {1} bytes',
        "zh": '  已执行 VACUUM: {0} -> {1} bytes',
    },
    "no_model": {
        "en": 'Screening skipped. Configure the screening model and credentials first.',
        "zh": '未配置 初筛模型或凭据，跳过本轮初筛。',
    },
    "screened": {
        "en": '{0}Screening complete ({1}): Scanned={2} Kept={3} ({4}) Dropped={5} Urgent={6} Failed batches={7}',
        "zh": '{0}初筛完成 ({1}): 扫描={2} 保留={3} ({4}) 丢弃={5} 紧急={6} 失败批次={7}',
    },
    "tokens": {
        "en": '  Usage: total={0} (in={1}, cached={2}, out={3})',
        "zh": '  用量: total={0} (in={1}, cached={2}, out={3})',
    },
    "brief": {
        "en": '  Brief: {0}',
        "zh": '  简报: {0}',
    },
    "wake": {
        "en": '  Agent notified ({0}): Pending {1} items',
        "zh": '  已触发激活 ({0}): 待看 {1} 条',
    },
    "dry_wake": {
        "en": '  [DRY-RUN] Would notify agent ({0}): Pending {1} items',
        "zh": '  [DRY-RUN] 将触发激活 ({0}): 待看 {1} 条',
    },
    "running": {
        "en": 'Running',
        "zh": '运行中',
    },
    "paused": {
        "en": 'Paused',
        "zh": '已暂停',
    },
    "on": {
        "en": 'On',
        "zh": '开启',
    },
    "off": {
        "en": 'Off',
        "zh": '关闭',
    },
    "intervals": {
        "en": 'Collection interval (min)={0} | Deep analysis (hours)={1} | Retention (days)={2}',
        "zh": '采集与初筛间隔（分钟）={0} | 深入分析={1} | 保留天数={2}',
    },
    "screening_settings": {
        "en": 'Screening settings ({0}) [{1} | Auto wake:{2}]:',
        "zh": '初筛工具配置 ({0}) [{1} | 自动唤醒:{2}]:',
    },
    "batch": {
        "en": '  Model={0} | Batch size={1} | Screens stories first collected today (UTC+8)',
        "zh": '  模型={0} | 每批={1} | 自动处理北京时间当天入库事件组',
    },
    "threshold": {
        "en": '  Wake threshold: New candidates>={0} items or {1}h | Cooldown={2}m | Urgent deduplication={3}h',
        "zh": '  激活阈值: 新增候选>={0}条 或 满{1}h | 常规冷却={2}m | 紧急去重={3}h',
    },
    "invalid_filters": {
        "en": 'Filters cannot be used with IDs or all items',
        "zh": '按 ID 或全部标记时不能附加过滤条件',
    },
    "consumed": {
        "en": 'Marked {0} candidates processed',
        "zh": '已标记 {0} 条候选为已处理',
    },
    "dropped": {
        "en": 'Dropped samples',
        "zh": '已丢弃样本',
    },
    "all_candidates": {
        "en": 'All candidates',
        "zh": '候选池(全部)',
    },
    "pending": {
        "en": 'Pending candidates',
        "zh": '待看精选候选',
    },
    "list_count": {
        "en": '{0} ({1}/{2} items):',
        "zh": '{0} ({1}/{2} 条):',
    },
    "radar": {
        "en": ' (Radar:{0})',
        "zh": ' (雷达:{0})',
    },
    "original": {
        "en": '      Original: {0}',
        "zh": '      原题: {0}',
    },
    "reason": {
        "en": '      Reason: {0}',
        "zh": '      理由: {0}',
    },
    "stats": {
        "en": 'Rovin screening stats (last {0} days) | Awaiting screening {1} groups',
        "zh": 'Rovin 初筛统计 (近 {0} 天) | 全库待初筛 {1} 组',
    },
    "runs": {
        "en": '  Runs={0} times (Successful batches={1}, Failed batches={2}) | Wakes={3} times',
        "zh": '  运行={0} 次 (成功批={1}, 失败批={2}) | 触发唤醒={3} 次',
    },
    "overview": {
        "en": '  Scanned={0} | Kept={1} ({2:.1f}%) | Dropped={3} | Urgent={4}',
        "zh": '  扫描={0} | 保留={1} ({2:.1f}%) | 丢弃={3} | 紧急={4}',
    },
    "queue": {
        "en": '  Pending candidates={0} (Urgent={1}) | Last wake={2}',
        "zh": '  当前待看候选={0} (紧急={1}) | 上次唤醒={2}',
    },
    "publish": {
        "en": '{0}Published: brief={1} | reviews={2} (selected={3}, rejected={4}) | opportunities=+{5}/-{6}',
        "zh": '{0}发布完成: brief={1} | reviews={2} (selected={3}, rejected={4}) | opportunities=+{5}/-{6}',
    },
    "brief_saved": {
        "en": 'Updated {0} Brief ({1} characters)',
        "zh": '已更新 {0} 简报 ({1} 字)',
    },
    "brief_info": {
        "en": '[{0} Brief | Updated: {1}]\n{2}',
        "zh": '[{0} 简报 | 更新: {1}]\n{2}',
    },
    "brief_empty": {
        "en": '[{0}] No brief yet',
        "zh": '[{0}] 暂无简报',
    },
    "marked_story": {
        "en": 'Marked #{0} -> {1}',
        "zh": '已标记 #{0} -> {1}',
    },
    "unreviewed": {
        "en": 'Retained for review ({0}/{1} items):',
        "zh": '初筛保留未审阅 ({0}/{1} 条):',
    },
    "consumed_tag": {
        "en": ' [consumed]',
        "zh": ' [已consume]',
    },
    "screen_reason": {
        "en": '      Screening reason: {0}',
        "zh": '      初筛理由: {0}',
    },
    "reviewed": {
        "en": 'Reviewed items ({0}/{1} items):',
        "zh": '已审阅条目 ({0}/{1} 条):',
    },
    "selection_reason": {
        "en": '      Selection reason: {0}',
        "zh": '      入选理由: {0}',
    },
    "opportunity_saved": {
        "en": 'Opportunities updated: upserted={0} deleted={1}',
        "zh": '机会更新完成: upserted={0} deleted={1}',
    },
    "tracked": {
        "en": 'Tracked opportunities ({0}/{1} items):',
        "zh": '持续追踪机会 ({0}/{1} 条):',
    },
    "thesis": {
        "en": '      Thesis: {0}',
        "zh": '      判断: {0}',
    },
    "counter": {
        "en": '      Counterevidence: {0}',
        "zh": '      反证: {0}',
    },
    "verify": {
        "en": '      Verification: {0}',
        "zh": '      验证: {0}',
    },
    "map_help": {
        "en": 'Public JSON field map for items/title/url/id/summary/date',
        "zh": '公开 JSON 接口的字段映射文件，支持 items/title/url/id/summary/date',
    },
    "map_usage": {
        "en": '--json-map requires test or add',
        "zh": '--json-map 仅可配合 test 或 add',
    },
    "source_required": {
        "en": 'A URL or ID is required',
        "zh": '需要 URL 或 ID',
    },
    "no_items": {
        "en": 'No valid items found',
        "zh": '未找到有效条目',
    },
    "disabled": {
        "en": ' (disabled, use enable to resume)',
        "zh": '（已禁用，可用 enable 启用）',
    },
    "duplicate": {
        "en": 'Source already exists: {0}{1}',
        "zh": '已有该来源：{0}{1}',
    },
    "unknown_source": {
        "en": 'Unknown source',
        "zh": '未知来源',
    },
    "conflict": {
        "en": 'Configuration changed. Try again.',
        "zh": '配置已发生变化，请重试',
    },
    "event_based": {
        "en": 'on new candidates',
        "zh": '按候选触发',
    },
    "forever": {
        "en": 'forever',
        "zh": '不清理',
    },
    "none": {
        "en": 'none',
        "zh": '无',
    },
    "updated_date": {
        "en": 'Updated ({0})',
        "zh": '更新({0})',
    },
    "unchanged": {
        "en": 'unchanged',
        "zh": '未变',
    },
}
