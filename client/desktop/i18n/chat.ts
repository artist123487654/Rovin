export const chatZh = {
  "chat.title": "对话",

  // Attachments & image preview
  "chat.attachment.preview": "预览 {name}",
  "chat.attachment.remove": "移除 {name}",
  "chat.attachment.imagePreview": "图片预览",
  "chat.attachment.closePreview": "关闭预览",
  "chat.attachment.fallback": "附件",

  // Wake triggers
  "chat.wake.radar": "初筛唤醒",
  "chat.wake.event": "事件唤醒",
  "chat.wake.schedule": "定时唤醒",

  // Reply header & turn states
  "chat.byline.tip": "查看或编辑 ME.md",
  "chat.status.running": "处理中",
  "chat.status.queued": "等待中",
  "chat.status.failed": "请求失败",
  "chat.status.cancelled": "已停止",
  "chat.status.interrupted": "已中断",
  "chat.turn.interruptedNote": "任务已中断，可重新发送继续。",

  // Reply metadata & copy
  "chat.meta.tokensTip": "输入 {prompt} · 输出 {completion}",
  "chat.meta.tokens": "{count} tokens",
  "chat.copy.reply": "复制回复",
  "chat.copy.copied": "已复制",
  "chat.copy.failed": "复制失败",

  // Header & navigation
  "chat.draft.prefix": "草稿 · ",
  "chat.action.jumpLatest": "回到最新消息",
  "chat.action.newChat": "新建会话",
  "chat.action.sideBySide": "并排阅读",
  "chat.action.expand": "展开对话",
  "chat.action.close": "关闭对话",
  "chat.action.earlierMessages": "更早的消息",

  // Welcome empty state & starter prompts
  "chat.welcome.reading": "一起读这篇报道",
  "chat.welcome.default": "今天想了解什么？",
  "chat.prompt.reading1": "梳理这篇报道的关键信息",
  "chat.prompt.reading2": "有哪些值得核实的细节？",
  "chat.prompt.reading3": "查找其他来源的不同看法",
  "chat.prompt.default1": "今天有哪些值得关注的变化？",
  "chat.prompt.default2": "帮我找一条可能漏掉的消息",
  "chat.prompt.default3": "最近追踪的事情有新进展吗？",

  // Approval card
  "chat.approval.autoDenyHint": "两分钟后自动拒绝",
  "chat.approval.deny": "拒绝",
  "chat.approval.allowTurn": "允许本轮权限",
  "chat.approval.allowOnce": "仅允许此次",
  "chat.approval.title.permissions": "请求本轮权限",
  "chat.approval.title.network": "访问网络",
  "chat.approval.title.files": "修改文件",
  "chat.approval.title.command": "执行命令",
  "chat.approval.title.action": "执行操作",

  // Quotes & composer
  "chat.quote.allOpen": "引用全部已打开的 {count} 篇",
  "chat.quote.countOne": "引用 {count} 篇",
  "chat.quote.countMany": "引用 {count} 篇",
  "chat.quote.remove": "{title} · 移除引用",
  "chat.composer.attachmentsLabel": "引用和附件",
  "chat.composer.inputLabel": "输入消息",
  "chat.composer.placeholderQuoted": "针对引用的内容提问…",
  "chat.composer.placeholder": "提问或添加资料…",
  "chat.composer.attach": "添加文件",
  "chat.composer.modelTip": "{engine} · 更改模型",
  "chat.composer.selectModel": "选择模型",
  "chat.engine.api": "API 密钥 · OpenCode",

  // Thinking effort
  "chat.effort.label": "思考强度",
  "chat.effort.auto": "自动",
  "chat.effort.low": "低",
  "chat.effort.medium": "中",
  "chat.effort.high": "高",

  // Command approval policy
  "chat.policy.label": "命令审批",
  "chat.policy.buttonTip": "命令审批 · {mode}",
  "chat.policy.popoverTitle": "命令审批 · 当前会话",
  "chat.policy.ask": "逐次询问",
  "chat.policy.auto": "自动审批",
  "chat.policy.deny": "自动拒绝",
  "chat.policy.note":
    "自动审批会放行工具请求，包括执行命令和修改文件。仅对本会话接下来手动发送的消息生效，后台唤醒不授权。",

  // Send / stop & validation errors
  "chat.send.label": "发送",
  "chat.stop.label": "停止",
  "chat.stop.stopping": "正在停止…",
  "chat.stop.stoppingAria": "正在停止",
  "chat.error.unsupportedFile": "支持图片、PDF、TXT、MD、HTML、CSV、JSON",
  "chat.error.attachmentLimit": "最多 8 个附件，合计不超过 25 MB",
  "chat.error.selectModel": "请先选择对话模型",

  // WorkLog summary, states, timing
  "worklog.summary.one": "调用了 {count} 次工具",
  "worklog.summary.many": "调用了 {count} 次工具",
  "worklog.summary.failed": "{count} 次失败",
  "worklog.summary.interrupted": "{count} 次中断",
  "worklog.summary.stopped": "{count} 次停止",
  "worklog.state.running": "进行中",
  "worklog.state.failed": "失败",
  "worklog.state.interrupted": "已中断",
  "worklog.state.done": "完成",
  "worklog.state.cancelled": "已停止",
  "worklog.state.queued": "等待中",
  "worklog.repeatCount": "{count} 次",
  "worklog.runIndex": "第 {index} 次",
  "worklog.ms": "{ms} 毫秒",
  "worklog.sec": "{s} 秒",
  "worklog.minSec": "{m} 分 {s} 秒",

  // WorkLog radar operations
  "worklog.op.triage-list": "查看初筛结果",
  "worklog.op.read": "阅读报道",
  "worklog.op.related": "查找相关报道",
  "worklog.op.latest": "浏览最新消息",
  "worklog.op.brief": "查看简报",
  "worklog.op.review": "审阅报道",
  "worklog.op.--help": "查看工具说明",
  "worklog.op.search": "搜索报道",
  "worklog.op.sources": "查看来源",
  "worklog.op.fetch": "拉取信息源",
  "worklog.op.unread": "查看未读消息",
  "worklog.op.trending": "查看热门话题",
  "worklog.op.stats": "查看统计",
  "worklog.op.interests": "查看兴趣偏好",
  "worklog.op.triage": "运行初筛",
  "worklog.op.triage-stats": "查看初筛统计",
  "worklog.op.triage-config": "查看初筛配置",
  "worklog.op.fallback": "运行情报工具",

  // WorkLog general tools
  "worklog.tool.readFile": "读取文件",
  "worklog.tool.writeFile": "写入文件",
  "worklog.tool.editFile": "编辑文件",
  "worklog.tool.findFiles": "查找文件",
  "worklog.tool.searchContent": "查找内容",
  "worklog.tool.listDir": "查看目录",
  "worklog.tool.webSearch": "搜索网页",
  "worklog.tool.webFetch": "读取网页",
  "worklog.tool.runCommand": "执行命令",
  "worklog.tool.runtime": "管理定时任务",
} as const;

export const chatEn: Record<keyof typeof chatZh, string> = {
  "chat.title": "Chat",

  // Attachments & image preview
  "chat.attachment.preview": "Preview {name}",
  "chat.attachment.remove": "Remove {name}",
  "chat.attachment.imagePreview": "Image preview",
  "chat.attachment.closePreview": "Close preview",
  "chat.attachment.fallback": "Attachment",

  // Wake triggers
  "chat.wake.radar": "Screening wake",
  "chat.wake.event": "Event wake",
  "chat.wake.schedule": "Scheduled wake",

  // Reply header & turn states
  "chat.byline.tip": "View or edit ME.md",
  "chat.status.running": "Working",
  "chat.status.queued": "Queued",
  "chat.status.failed": "Request failed",
  "chat.status.cancelled": "Stopped",
  "chat.status.interrupted": "Interrupted",
  "chat.turn.interruptedNote": "Task interrupted. Send again to continue.",

  // Reply metadata & copy
  "chat.meta.tokensTip": "In {prompt} · Out {completion}",
  "chat.meta.tokens": "{count} tokens",
  "chat.copy.reply": "Copy reply",
  "chat.copy.copied": "Copied",
  "chat.copy.failed": "Copy failed",

  // Header & navigation
  "chat.draft.prefix": "Draft · ",
  "chat.action.jumpLatest": "Jump to latest",
  "chat.action.newChat": "New chat",
  "chat.action.sideBySide": "Side-by-side",
  "chat.action.expand": "Expand chat",
  "chat.action.close": "Close chat",
  "chat.action.earlierMessages": "Earlier messages",

  // Welcome empty state & starter prompts
  "chat.welcome.reading": "Read this story together",
  "chat.welcome.default": "What would you like to explore today?",
  "chat.prompt.reading1": "Summarize the key points of this story",
  "chat.prompt.reading2": "What details are worth fact-checking?",
  "chat.prompt.reading3": "Find other perspectives from different sources",
  "chat.prompt.default1": "What notable shifts happened today?",
  "chat.prompt.default2": "Find a story I might have missed",
  "chat.prompt.default3": "Any updates on topics I'm tracking?",

  // Approval card
  "chat.approval.autoDenyHint": "Auto-denies in 2m",
  "chat.approval.deny": "Deny",
  "chat.approval.allowTurn": "Allow this turn",
  "chat.approval.allowOnce": "Allow once",
  "chat.approval.title.permissions": "Request turn permissions",
  "chat.approval.title.network": "Network access",
  "chat.approval.title.files": "Modify files",
  "chat.approval.title.command": "Run command",
  "chat.approval.title.action": "Run action",

  // Quotes & composer
  "chat.quote.allOpen": "Quote all {count} open stories",
  "chat.quote.countOne": "{count} quoted",
  "chat.quote.countMany": "{count} quoted",
  "chat.quote.remove": "{title} · Remove quote",
  "chat.composer.attachmentsLabel": "Quotes and attachments",
  "chat.composer.inputLabel": "Message input",
  "chat.composer.placeholderQuoted": "Ask about the quoted items…",
  "chat.composer.placeholder": "Ask a question or attach files…",
  "chat.composer.attach": "Attach files",
  "chat.composer.modelTip": "{engine} · Change model",
  "chat.composer.selectModel": "Select model",
  "chat.engine.api": "API Key · OpenCode",

  // Thinking effort
  "chat.effort.label": "Thinking effort",
  "chat.effort.auto": "Auto",
  "chat.effort.low": "Low",
  "chat.effort.medium": "Medium",
  "chat.effort.high": "High",

  // Command approval policy
  "chat.policy.label": "Command approval",
  "chat.policy.buttonTip": "Command approval · {mode}",
  "chat.policy.popoverTitle": "Command approval · This chat",
  "chat.policy.ask": "Ask every time",
  "chat.policy.auto": "Auto-approve",
  "chat.policy.deny": "Auto-deny",
  "chat.policy.note":
    "Auto-approve allows tool requests, including running commands and modifying files. Applies only to future manual messages in this chat; background wakes remain unapproved.",

  // Send / stop & validation errors
  "chat.send.label": "Send",
  "chat.stop.label": "Stop",
  "chat.stop.stopping": "Stopping…",
  "chat.stop.stoppingAria": "Stopping",
  "chat.error.unsupportedFile": "Supported: images, PDF, TXT, MD, HTML, CSV, JSON",
  "chat.error.attachmentLimit": "Up to 8 attachments, 25 MB total",
  "chat.error.selectModel": "Please select a chat model first",

  // WorkLog summary, states, timing
  "worklog.summary.one": "Called {count} tool",
  "worklog.summary.many": "Called {count} tools",
  "worklog.summary.failed": "{count} failed",
  "worklog.summary.interrupted": "{count} interrupted",
  "worklog.summary.stopped": "{count} stopped",
  "worklog.state.running": "Running",
  "worklog.state.failed": "Failed",
  "worklog.state.interrupted": "Interrupted",
  "worklog.state.done": "Done",
  "worklog.state.cancelled": "Stopped",
  "worklog.state.queued": "Queued",
  "worklog.repeatCount": "×{count}",
  "worklog.runIndex": "Run #{index}",
  "worklog.ms": "{ms} ms",
  "worklog.sec": "{s} s",
  "worklog.minSec": "{m}m {s}s",

  // WorkLog radar operations
  "worklog.op.triage-list": "Check screening results",
  "worklog.op.read": "Read story",
  "worklog.op.related": "Find related stories",
  "worklog.op.latest": "Browse latest news",
  "worklog.op.brief": "View brief",
  "worklog.op.review": "Review story",
  "worklog.op.--help": "View tool help",
  "worklog.op.search": "Search stories",
  "worklog.op.sources": "View sources",
  "worklog.op.fetch": "Fetch feeds",
  "worklog.op.unread": "View unread news",
  "worklog.op.trending": "View trending topics",
  "worklog.op.stats": "View stats",
  "worklog.op.interests": "Check interests",
  "worklog.op.triage": "Run screening",
  "worklog.op.triage-stats": "View screening stats",
  "worklog.op.triage-config": "Check screening config",
  "worklog.op.fallback": "Run radar tool",

  // WorkLog general tools
  "worklog.tool.readFile": "Read file",
  "worklog.tool.writeFile": "Write file",
  "worklog.tool.editFile": "Edit file",
  "worklog.tool.findFiles": "Find files",
  "worklog.tool.searchContent": "Search content",
  "worklog.tool.listDir": "List directory",
  "worklog.tool.webSearch": "Search web",
  "worklog.tool.webFetch": "Fetch webpage",
  "worklog.tool.runCommand": "Run command",
  "worklog.tool.runtime": "Manage scheduled tasks",
};
