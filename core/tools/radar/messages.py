"""API error catalog. Keep codes stable even for clients reading legacy sentences."""

# Never pass source articles, agent replies or user text through this catalog.
_ERRORS = {
    "direct_failed": ("无法开启直连，请检查 Tailscale 登录、设备归属和端口。",
                      "Could not start direct access. Check your Tailscale login, device owner and port."),
    "profile_size": ("内容请控制在 64 KB 内。", "Keep your profile under 64 KB."),
    "profile_conflict": ("这份资料已在别处修改，请先复制草稿，再重新打开。", "Your profile changed on another device. Copy your draft before reopening it."),
    "agent_missing": ("请先在设置中选择 Agent 模型。", "Choose an agent model in Settings first."),
    "agent_connection": ("请先设置研究与对话的 API 连接。", "Configure the research and chat API first."),
    "schedule_conflict": ("设置已被其他设备或 Agent 修改，请重新读取。", "Settings changed elsewhere. Reload and try again."),
    "schedule_range": ("请检查各项间隔与保留天数。", "Check the intervals and retention period."),
    "schedule_write": ("无法更新 TRIAGE_CONFIG.json，请检查格式和写入权限。", "Check the format and write permissions of TRIAGE_CONFIG.json."),
    "managed_connection": ("共享连接已由主机环境变量管理。", "Host environment variables manage this connection."),
    "key_conflict": ("不能同时保存和移除密钥。", "Choose either save or remove key."),
    "endpoint_missing": ("请先填写 API 地址。", "Enter an API URL first."),
    "credentials_missing": ("请先填写 API 地址和密钥。", "Enter the API URL and key first."),
    "invite_expired": ("邀请已失效，请重新生成。", "The invite expired. Generate another on the host."),
    "host_only": ("仅限本机操作", "This action is only available on the host."),
    "host_required": ("请从主机操作", "Perform this action on the host."),
    "invalid_request": ("参数有误，请检查地址、模型与输入。", "Check the address, model and input."),
    "service_failed": ("请求失败，请检查主机和服务商连接后重试。", "Check the host and provider connection and try again."),
    "source_timeout": ("主机访问原文网站超时，请稍后重试或打开原文。", "The source website timed out. Try again later or open the original."),
    "fetch_failed": ("未能从原文网页提取到正文（可能受付费墙、JS 渲染或反爬限制）", "Could not extract the article. Try opening the original."),
    "no_content": ("暂无可翻译的正文或摘要，请先拉取正文", "Fetch the article before translating it."),
    "translation_connection": ("服务端未配置 初筛模型连接", "Configure the screening model on the host first."),
    "translation_empty": ("翻译模型返回为空", "The translation model returned no text."),
    "translation_invalid": ("翻译未返回有效内容", "The translation was empty. Try again."),
    "translation_incomplete": ("译文不完整，请重试。", "The translation was incomplete. Try again."),
    "article_changed": ("原文已更新，请重试。", "The article changed. Try again."),
}
class TranslationError(RuntimeError):
    def __init__(self, code):
        self.code = code
        super().__init__(_ERRORS[code][0])


def news_error(code, category=None):
    return {"error": category or code, "errorCode": code, "message": _ERRORS[code][0]}


def service_error(code):
    """Retain a readable fallback for pre-0.1.4 clients."""
    return {"errorCode": code, "error": _ERRORS[code][0]}


_LEGACY = {pair[0]: code for code, pair in _ERRORS.items()}


def localize_response(payload, accept_language):
    if not isinstance(payload, dict) or not payload.get("error"):
        return payload
    field = "message" if payload.get("message") else "error"
    value = payload[field]
    if not isinstance(value, str):
        return payload
    code = payload.get("errorCode") or _LEGACY.get(value)
    if code not in _ERRORS:
        return payload
    english = accept_language.strip().lower().startswith("en")
    return {**payload, "errorCode": code, field: _ERRORS[code][int(english)]}
