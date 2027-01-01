/* Main-process i18n and response validation. Never display raw parse errors. */
let currentLocale = "en-US";

const MAIN_DICT = {
  "zh-CN": {
    localHost: "本机",
    attachmentPrompt: "请阅读附件，提炼重要信息。",
    attachmentHeading: "附件（工作区相对路径，按资料读取）",
    httpFailed: "主机请求失败（HTTP {status}），请检查连接。",
    incompleteData: "主机返回的数据不完整，请检查地址及主机版本。",
    profileOpenFailed: "无法打开个人资料",
    profileConflict: "资料已更新，请复制草稿后重新打开",
    profileTooLarge: "内容请控制在 64 KB 内",
    startViaCmd: "本地主机未运行，请在主机连接中选择主机",
    invalidRequest: "无效请求",
    connectTimeout: "连接主机超时，请检查网络。",
    connectFailed: "无法连接主机，请检查网络和主机运行状态。",
    tokenExpired: "主机令牌已失效，请重新添加主机",
    hostUnsupported: "该主机不支持此操作，请更新并重启 Rovin 主机。",
    readInterrupted: "读取中断，请检查主机连接。",
    tooManyFiles: "最多 8 个附件",
    filesTooLarge: "附件合计不能超过 25 MB",
    unsupportedFiles: "请选择支持的文件，合计不超过 25 MB",
    nothingToCopy: "没有可复制的内容",
    pairLocalOnly: "请回到本机配对",
    invalidInvite: "邀请地址无效",
    inviteExpired: "邀请已失效，请重新生成。",
    invalidWindow: "无效窗口",
    hostSwitched: "主机已切换",
    urlExample: "请填写完整地址，例如 https://主机名:8787",
    httpsRequired: "请填写 HTTPS 主机地址，本机回环可用 HTTP",
    hostsDecryptWarn: "无法解密主机列表，已回到本机。",
    safeStorageUnavailable: "系统安全存储不可用",
    hostBusy: "正在连接，请稍后再试",
    switchHostFirst: "请先切换主机",
    tokenRequired: "请填入主机访问令牌",
    hostAlreadyListed: "这台主机已在列表中",
    hostNotFound: "找不到主机",
    hostConnectFailed: "连接失败，请核对主机地址、HTTPS 证书和访问令牌。",
    unknownAction: "未知操作",
    directAddrInvalid: "请填写 Tailscale IP 或主机名，可附端口",
    tailscaleSignIn: "请先在这台设备登录个人 Tailscale 账号",
    directPeerNotUnique:
      "未找到唯一的同账号设备，请检查主机名或使用 Tailscale IP",
    directNoIpv4: "未找到 Tailscale IPv4 地址",
    directConnectFailed:
      "无法连接，请检查主机直连开关、端口与 Tailscale 访问规则",
    tailscaleMissing:
      "未检测到 Tailscale，请先安装并登录 Tailscale 后再开启共享。",
    tailscaleSameNet: "请先在两台设备登录同一个 Tailscale 网络。",
    restartForPairing: "请先重启 Rovin 主机以启用配对。",
    port8743InUse: "8743 端口已有服务，未更改配置。",
    serveStartFailed:
      "无法启动 Tailscale Serve，请确认已启用 HTTPS 和 Serve 权限。",
  },
  "en-US": {
    localHost: "This PC",
    attachmentPrompt: "Read the attachments and summarize the key points.",
    attachmentHeading: "Attachments (workspace-relative paths, read as reference material)",
    httpFailed: "Host request failed (HTTP {status}). Please check the connection.",
    incompleteData:
      "Host returned incomplete data. Please check the URL and host version.",
    profileOpenFailed: "Unable to open profile",
    profileConflict:
      "Profile was updated elsewhere. Copy your draft and reopen.",
    profileTooLarge: "Content must be 64 KB or smaller",
    startViaCmd: "Local host stopped. Select a host in Host Connections.",
    invalidRequest: "Invalid request",
    connectTimeout: "Connection to host timed out. Please check your network.",
    connectFailed:
      "Cannot connect to host. Please check your network and host status.",
    tokenExpired: "Host access token expired. Please add the host again.",
    hostUnsupported:
      "This host does not support this action. Please update and restart the Rovin host.",
    readInterrupted: "Connection interrupted while reading. Please check host.",
    tooManyFiles: "Up to 8 attachments allowed",
    filesTooLarge: "Total attachment size cannot exceed 25 MB",
    unsupportedFiles: "Please choose supported files totaling 25 MB or less",
    nothingToCopy: "Nothing to copy",
    pairLocalOnly: "Switch back to This PC to pair devices",
    invalidInvite: "Invalid invite link",
    inviteExpired: "Invite has expired. Please generate a new one.",
    invalidWindow: "Invalid window",
    hostSwitched: "Host has been switched",
    urlExample: "Enter a full URL, e.g. https://hostname:8787",
    httpsRequired: "Use an HTTPS URL (HTTP is only allowed for localhost)",
    hostsDecryptWarn:
      "Could not decrypt saved hosts. Switched back to This PC.",
    safeStorageUnavailable: "System secure storage is unavailable",
    hostBusy: "Connection in progress. Please try again shortly.",
    switchHostFirst: "Switch to another host first",
    tokenRequired: "Enter a valid host access token",
    hostAlreadyListed: "This host is already in the list",
    hostNotFound: "Host not found",
    hostConnectFailed:
      "Connection failed. Check the host URL, HTTPS certificate, and access token.",
    unknownAction: "Unknown action",
    directAddrInvalid:
      "Enter a Tailscale IP or hostname, optionally with a port",
    tailscaleSignIn:
      "Sign in to a personal Tailscale account on this device first",
    directPeerNotUnique:
      "Could not find a unique device on the same account. Check the hostname or use its Tailscale IP.",
    directNoIpv4: "No Tailscale IPv4 address found",
    directConnectFailed:
      "Unable to connect. Check host Direct settings, port, and Tailscale ACLs.",
    tailscaleMissing:
      "Tailscale not detected. Install and sign in to Tailscale before sharing.",
    tailscaleSameNet:
      "Sign in to the same Tailscale network on both devices first.",
    restartForPairing: "Restart the Rovin host to enable pairing.",
    port8743InUse: "Port 8743 is already in use; configuration unchanged.",
    serveStartFailed:
      "Could not start Tailscale Serve. Verify HTTPS and Serve permissions are enabled.",
  },
};

function setMainLocale(next) {
  const lower = String(next || "").trim().toLowerCase();
  const locales = Object.keys(MAIN_DICT);
  currentLocale = locales.find(id => id.toLowerCase() === lower)
    ?? locales.find(id => id.split("-")[0] === lower.split("-")[0])
    ?? "en-US";
  return currentLocale;
}

function getMainLocale() {
  return currentLocale;
}

function mt(key, vars) {
  const table = MAIN_DICT[currentLocale] || MAIN_DICT["en-US"];
  const raw = table[key] ?? MAIN_DICT["en-US"][key] ?? String(key);
  if (!vars) return raw;
  return raw.replace(/\{([a-zA-Z0-9_]+)\}/g, (m, k) =>
    vars[k] === undefined ? m : String(vars[k]),
  );
}

// Compatibility for hosts predating Accept-Language support.
const legacyErrors = new Map([
  ["服务端未配置 初筛模型连接", "Configure a screening model on the host to translate articles."],
  ["暂无可翻译的正文或摘要，请先拉取正文", "There is no article or summary to translate. Fetch the full text first."],
  ["翻译未返回有效内容", "The translation was incomplete. Try again."],
  ["请先在设置中选择 Agent 模型。", "Select an agent model in Settings first."],
  ["请先设置研究与对话的 API 连接。", "Configure the research and chat API connection first."],
  ["内容请控制在 64 KB 内。", "Keep the profile under 64 KB."],
  ["这份资料已在别处修改，请先复制草稿，再重新打开。", "The profile changed elsewhere. Copy your draft and reopen the profile."],
  ["请求已失效", "This request expired."],
  ["会话不在最近删除中", "This chat is not in Recently Deleted."],
  ["会话已删除，请先恢复", "Restore this chat first."],
  ["名称应为 1 到 80 个字符", "Use a name between 1 and 80 characters."],
  ["请先把其他会话设为主会话", "Choose another primary chat first."],
  ["请先停止正在处理的会话", "Stop the active chat first."],
  ["参数有误，请检查地址、模型与输入。", "Check the address, model and input."],
  ["请求失败，请检查主机和服务商连接后重试。", "Check the host and provider connection, then try again."],
]);

function parseResponse(route, status, text) {
  let result;
  const invalid = new Error(
    status >= 400 ? mt("httpFailed", { status }) : mt("incompleteData"),
  );
  try {
    result = JSON.parse(text);
  } catch {
    throw invalid;
  }
  if (!result || typeof result !== "object") throw invalid;
  if (status >= 400 || result.error) {
    if (currentLocale === "en-US" && route.endsWith("/fetch-body")) {
      if (result.error === "source_timeout") throw Error("The source website timed out. Try again later or open the original.");
      if (result.error === "fetch_failed") throw Error("Could not extract the article. Try opening the original.");
    }
    const detail = result.message || result.error;
    if (typeof detail === "string")
      throw Error(currentLocale === "en-US" ? legacyErrors.get(detail) ?? detail : detail);
    throw invalid;
  }
  if (
    (route === "mobile" &&
      (!Array.isArray(result.stories) ||
        !Array.isArray(result.opportunities))) ||
    (route.startsWith("news?") && !Array.isArray(result.items))
  )
    throw invalid;
  return result;
}
module.exports = { parseResponse, mt, setMainLocale, getMainLocale };
