import {
  Cpu,
  ShieldCheck,
  ShieldOff,
  ShieldQuestion,
  Brain,
} from "lucide-react";
import { Modal, useDismiss } from "./Appearance";
import { Choice } from "./Choice";
import { scopeKey } from "./shared";
import { ThreadPicker, type Directory } from "./ThreadPicker";
import { TurnRail } from "./TurnRail";
import { useEffect, useRef, useState } from "react";
import {
  ArrowUp,
  ArrowDown,
  ArrowUpRight,
  Clock3,
  Radio,
  Timer,
  Check,
  Copy,
  Maximize2,
  Minimize2,
  Paperclip,
  Square,
  SquarePen,
  X,
  FileText,
  ChevronDown,
} from "lucide-react";
import { control, Config, Markdown, message, engines } from "./shared";
import {
  modelCacheKey,
  modelCatalogCache,
  NATIVE_DEFAULT_MODEL,
} from "./modelConfig";
import { RunningTime, WorkItem, WorkLog, duration } from "./WorkLog";
import {
  compactTokens,
  formatTurnTime,
  summarizeUsage,
  type TurnUsage,
} from "./usageFormat";
import { localReply, splitAttachments, type SystemNote } from "./systemNotes";
import { t as translate, useI18n, type I18nKey } from "./i18n";

const APPROVAL_TITLE_KEYS: Record<string, I18nKey> = {
  请求本轮权限: "chat.approval.title.permissions",
  访问网络: "chat.approval.title.network",
  修改文件: "chat.approval.title.files",
  执行命令: "chat.approval.title.command",
  执行操作: "chat.approval.title.action",
};

function Attachment({ file, remove }: { file: File; remove: () => void }) {
  const { t } = useI18n();
  const [src, setSrc] = useState(""),
    [preview, show] = useState(false);
  useEffect(() => {
    if (!/\.(png|jpe?g|webp|gif)$/i.test(file.name)) {
      setSrc("");
      return;
    }
    const u = URL.createObjectURL(file);
    setSrc(u);
    return () => URL.revokeObjectURL(u);
  }, [file]);
  return (
    <div className={"attached" + (src ? " photo" : "")} title={file.name}>
      {src ? (
        <button
          title={t("chat.attachment.preview", { name: file.name })}
          onClick={() => show(true)}
        >
          <img src={src} alt={file.name} />
        </button>
      ) : (
        <>
          <Paperclip />
          <b>{file.name}</b>
        </>
      )}
      <button
        title={t("chat.attachment.remove", { name: file.name })}
        onClick={remove}
      >
        <X />
      </button>
      {preview && (
        <Modal
          label={t("chat.attachment.imagePreview")}
          close={() => show(false)}
        >
          <header>
            <b>{file.name}</b>
            <span className="grow" />
            <button
              title={t("chat.attachment.closePreview")}
              onClick={() => show(false)}
            >
              <X />
            </button>
          </header>
          <img className="photo-preview" src={src} alt={file.name} />
        </Modal>
      )}
    </div>
  );
}
interface Turn {
  id: number;
  source: string;
  status: string;
  prompt: string;
  reply: string;
  activity?: {
    systemNotes?: SystemNote[];
    started: number;
    retry?: { count: number; http?: string };
    elapsed?: number;
    tools: Record<string, WorkItem>;
    model: string;
    usage?: TurnUsage;
  };
}
function citationTitle(q: string) {
  return (
    q.match(/^\[新闻 #\d+ · (.+)，可用 radar read \d+ 查阅\]$/)?.[1] ||
    q.match(/^\[机会 \d+ · (.+?)\] /)?.[1] ||
    q.match(
      /^\[(?:Story|News) #\d+ · (.+?)(?:,|，)\s*use radar read \d+.*\]$/i,
    )?.[1] ||
    q.match(/^\[Opportunity \d+ · (.+?)\] /i)?.[1] ||
    q
  );
}
function CopyMessage({
  text,
  prompt = false,
}: {
  text: string;
  prompt?: boolean;
}) {
  const { t } = useI18n();
  const [status, setStatus] = useState<"idle" | "copied" | "failed">("idle");
  useEffect(() => {
    if (status === "idle") return;
    const timer = window.setTimeout(() => setStatus("idle"), 1600);
    return () => window.clearTimeout(timer);
  }, [status]);
  const label =
    status === "idle"
      ? t(prompt ? "chat.copy.prompt" : "chat.copy.reply")
      : t(status === "copied" ? "chat.copy.copied" : "chat.copy.failed");
  return (
    <button
      className="copy"
      title={label}
      aria-label={label}
      onClick={async () => {
        try {
          await window.radar.copy(text);
          setStatus("copied");
        } catch {
          setStatus("failed");
        }
      }}
    >
      {status === "copied" ? <Check /> : <Copy />}
      {status !== "idle" && (!prompt || status === "failed") && label}
    </button>
  );
}

function Reply({ row, profile }: { row: Turn; profile: () => void }) {
  const { t, locale, isEn, formatNumber } = useI18n();
  const a = row.activity;
  const model = a?.model === NATIVE_DEFAULT_MODEL ? t("settings.models.nativeDefault") : a?.model;
  const tools = Object.values(a?.tools || {});
  const usageInfo = summarizeUsage(a?.usage);
  const usageTip =
    usageInfo &&
    t(
      "chat.meta.tokensTip",
      {
        total: formatNumber(usageInfo.total),
        prompt: usageInfo.prompt == null ? "—" : formatNumber(usageInfo.prompt),
        cached: usageInfo.cached == null ? "—" : formatNumber(usageInfo.cached),
        completion:
          usageInfo.completion == null
            ? "—"
            : formatNumber(usageInfo.completion),
      },
    );
  const turnTime =
    row.status !== "running"
      ? formatTurnTime(a?.started, a?.elapsed, locale)
      : null;
  const [prompt, files] = splitAttachments(row.prompt);
  const reply = localReply(row.reply || "", a?.systemNotes,
    (key, language) => translate(key, undefined, language ?? locale));
  const lines = prompt.split("\n");
  const statusLabels: Record<string, string> = {
    queued: t("chat.status.queued"),
    failed: t("chat.status.failed"),
    cancelled: t("chat.status.cancelled"),
    interrupted: t("chat.status.interrupted"),
  };
  return (
    <section
      className="turn"
      data-question={row.source === "user" ? row.id : undefined}
    >
      {row.source === "user" ? (
        <div className="sent-message">
          {prompt && <CopyMessage text={prompt} prompt />}
          <div className="bubble">
            {lines.map((line, i) => {
              const label = citationTitle(line);
              return label === line ? (
                <span key={i}>
                  {i > 0 &&
                    citationTitle(lines[i - 1]) === lines[i - 1] &&
                    "\n"}
                  {line}
                </span>
              ) : (
                <span key={i} className="sent-reference" title={label}>
                  <FileText />
                  {label}
                </span>
              );
            })}
            {files?.split("\n").filter(Boolean).map((f) => (
              <small key={f}>
                <Paperclip />
                {f.split("/").at(-1)?.replace(/^\d+-/, "")}
              </small>
            ))}
          </div>
        </div>
      ) : (
        <details className="wake">
          <summary>
            {row.source === "radar" ? <Radio /> : <Clock3 />}
            {row.source === "radar"
              ? t("chat.wake.radar")
              : row.source === "event"
                ? t("chat.wake.event")
                : t("chat.wake.schedule")}
            <ChevronDown className="fold-arrow" />
          </summary>
          <div>{prompt}</div>
        </details>
      )}
      <div className="agent">
        <button
          className="byline"
          title={t("chat.byline.tip")}
          onClick={profile}
        >
          <img src="./swift.svg" alt="" />
          <strong>Rovin</strong>
        </button>
        {row.status === "running" ? (
          <span className="run-state" role="status">
            <i className="studio-working-dot" />
            {a?.retry ? [a.retry.http && "HTTP " + a.retry.http,
              t("stats.retrying", { count: a.retry.count })].filter(Boolean).join(" · ") : t("chat.status.running")}{" "}
            {a?.started && <RunningTime start={a.started} en={isEn} />}
          </span>
        ) : (
          <span
            className={
              row.status === "failed" || row.status === "interrupted"
                ? "issue"
                : ""
            }
          >
            {statusLabels[row.status]}
          </span>
        )}
      </div>
      {!!tools.length && <WorkLog items={tools} turnStatus={row.status} />}
      {row.status === "interrupted" && !row.reply?.trim() ? (
        <p className="turn-note">{t("chat.turn.interruptedNote")}</p>
      ) : (
        <Markdown text={reply} />
      )}
      {(a?.model || usageInfo || a?.elapsed || turnTime || row.reply) && (
        <div className="reply-meta">
          {a?.model && (
            <span className="turn-model" title={model}>
              {model}
            </span>
          )}
          {usageInfo && usageInfo.total > 0 && usageTip && (
            <span
              className="usage-detail"
              tabIndex={0}
              aria-label={usageTip}
              data-tip={usageTip}
            >
              {usageInfo.estimated ? "~" : ""}
              {t("chat.meta.tokens", { count: compactTokens(usageInfo.total) })}
            </span>
          )}
          {!!a?.elapsed && (
            <time>
              <Timer />
              {duration(a.elapsed, isEn)}
            </time>
          )}
          {turnTime && (
            <time title={turnTime.full}>
              <Clock3 />
              {turnTime.short}
            </time>
          )}
          {row.reply && <CopyMessage text={reply} />}
        </div>
      )}
    </section>
  );
}
type Props = {
  profile: () => void;
  cfg: Config;
  readingTitle?: string;
  citeCurrent: () => void;
  quote: string[];
  restoreQuotes: (q: string[]) => void;
  clear: (q?: string) => void;
  all: () => void;
  count: number;
  hasUnquoted: boolean;
  settings: () => void;
  expand: () => void;
  close: () => void;
  full: boolean;
  updated: () => void;
  visible: boolean;
};
export function StudioPanel({
  readingTitle,
  citeCurrent,
  cfg,
  profile,
  quote,
  restoreQuotes,
  clear,
  all,
  count,
  hasUnquoted,
  settings,
  expand,
  close,
  full,
  updated,
  visible,
}: Props) {
  const { t } = useI18n();
  const [thread, setThread] = useState(
    localStorage[scopeKey("thread")] || "main",
  );
  const [directory, setDirectory] = useState<Directory>({ threads: [] });
  const [away, setAway] = useState(false);
  const [switching, setSwitching] = useState(true);
  const directorySeq = useRef(0);
  const [rows, setRows] = useState<Turn[]>([]);
  const drafts = useRef(
    new Map<string, { draft: string; files: File[]; quote: string[] }>(),
  );
  const [effort, effortLevel] = useState("auto");
  const [instanceLabel, setInstanceLabel] = useState("");
  useEffect(() => {
    setInstanceLabel("");
    if (!cfg.nativeId || cfg.engine === "api") return;
    let live = true;
    control("agents").then(({ instances }) => {
      const match = instances?.find((item: { engine: string; id: string }) =>
        item.engine === cfg.engine && item.id === cfg.nativeId);
      if (live && match?.label) setInstanceLabel(match.label);
    }).catch(() => {});
    return () => { live = false; };
  }, [cfg.engine, cfg.nativeId]);
  const [nativeEfforts, setNativeEfforts] = useState<string[]>([]);
  useEffect(() => {
    effortLevel("auto");
    setNativeEfforts([]);
    if (cfg.engine !== "codex" || !cfg.agent) return;
    const cacheKey = modelCacheKey({
      scope: scopeKey("models"),
      role: "agent",
      engine: cfg.engine,
      nativeId: cfg.nativeId || "",
      endpoint: "",
      key: "",
      sameEndpoint: true,
      hasKey: false,
      clearKey: false,
    });
    const cached = modelCatalogCache.get(cacheKey);
    if (cached?.efforts) {
      const choices = cached.efforts[cfg.agent];
      if (Array.isArray(choices)) setNativeEfforts(choices);
      return;
    }
    let live = true;
    control("native", { engine: cfg.engine, nativeId: cfg.nativeId || "" })
      .then((data) => {
        if (Array.isArray(data?.models) && data.models.length) {
          modelCatalogCache.set(cacheKey, {
            models: data.models,
            efforts: data.efforts,
          });
        }
        const choices = data?.efforts?.[cfg.agent];
        if (live && Array.isArray(choices)) setNativeEfforts(choices);
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [cfg.engine, cfg.nativeId, cfg.agent, thread]);
  const effortNames: Record<string, string> = {
    low: t("chat.effort.low"),
    medium: t("chat.effort.medium"),
    high: t("chat.effort.high"),
  };
  const effortOptions = nativeEfforts.length
    ? nativeEfforts
    : Object.keys(effortNames);
  const [draft, setDraft] = useState("");
  const [files, setFiles] = useState<File[]>([]);
  const grouped = quote.length > 1;
  const policies = {
    ask: t("chat.policy.ask"),
    auto: t("chat.policy.auto"),
    deny: t("chat.policy.deny"),
  };
  type Review = keyof typeof policies;
  const [byThread, mode] = useState<Record<string, Review>>({});
  const reviewKey = scopeKey("review." + thread);
  const stored =
    localStorage.getItem(reviewKey) ?? localStorage.getItem(scopeKey("review"));
  const reviewMode: Review =
    byThread[thread] ??
    (stored === "auto" || stored === "deny" ? stored : "ask");
  const [approval, ask] = useState<{
    id: string;
    title: string;
    detail: string;
  }>();
  async function answer(allow: boolean) {
    if (!approval) return;
    try {
      await control("approval", { thread, id: approval.id, allow });
      ask(undefined);
    } catch (e) {
      setError(message(e));
    }
  }
  const [review, reviewing] = useState(false);
  const summaryButton = useRef<HTMLButtonElement>(null);
  useDismiss(
    review,
    ".composer .attachments,.composer .reference-count",
    () => reviewing(false),
    summaryButton,
  );
  useEffect(() => {
    if (!grouped || !visible) reviewing(false);
  }, [grouped, visible]);
  useEffect(() => {
    reviewing(false);
  }, [thread]);
  const [error, setError] = useState<string | { key: I18nKey }>("");
  const [pending, setPending] = useState(false);
  const [stopping, setStopping] = useState(false);
  const stopGuard = useRef<number | null>(null);
  const [more, setMore] = useState(false);
  const reachedStart = useRef(false);
  const [drag, setDrag] = useState(false);
  const stageRef = useRef<HTMLDivElement>(null);
  const list = useRef<HTMLDivElement>(null),
    input = useRef<HTMLTextAreaElement>(null),
    pick = useRef<HTMLInputElement>(null);
  const follow = useRef(true),
    seq = useRef(0);
  const busy = rows.some(
    (r) =>
      r.status === "running" || (r.status === "queued" && r.source === "user"),
  );
  const canSend = !!(draft.trim() || files.length || quote.length);

  const reload = async () => {
    const id = ++seq.current;
    try {
      const { turns, approval } = await control("history", { thread });
      if (id !== seq.current) return;
      ask(approval);
      setRows((old) => {
        const merged =
          turns.length === 60
            ? [...old.filter((t) => t.id < turns[0].id), ...turns]
            : turns;
        return JSON.stringify(merged) === JSON.stringify(old) ? old : merged;
      });
      if (turns.length < 60) reachedStart.current = true;
      setMore(!reachedStart.current);
    } catch (e) {
      if (id === seq.current) setError(message(e));
    } finally {
      if (id === seq.current) setSwitching(false);
    }
  };
  function loadThreads() {
    const n = ++directorySeq.current;
    control("threads")
      .then((data: Directory) => {
        if (n !== directorySeq.current) return;
        setDirectory(data);
        if (
          data.deleted?.some((t) => t.thread === thread) ||
          (!localStorage[scopeKey("thread")] &&
            thread === "main" &&
            data.main &&
            data.main !== "main")
        ) {
          select(data.main || "main");
        }
      })
      .catch((e) => setError(message(e)));
  }
  useEffect(() => {
    void reload();
    void loadThreads();
    const timer = setInterval(reload, busy ? 550 : 3000);
    return () => {
      ++seq.current;
      clearInterval(timer);
    };
  }, [thread, busy]);
  const last = rows.at(-1);
  useEffect(() => {
    if (last?.status === "done" || last?.status === "interrupted") updated();
  }, [last?.id, last?.status]);
  useEffect(() => {
    if (!busy) {
      if (stopGuard.current != null) {
        window.clearTimeout(stopGuard.current);
        stopGuard.current = null;
      }
      setStopping(false);
    }
  }, [busy, thread]);
  useEffect(
    () => () => {
      if (stopGuard.current != null) window.clearTimeout(stopGuard.current);
    },
    [],
  );
  useEffect(() => {
    const viewport = list.current;
    if (!visible || !viewport) return;
    const adjust = () => {
      if (follow.current) viewport.scrollTop = viewport.scrollHeight;
      setAway(
        viewport.scrollHeight - viewport.clientHeight - viewport.scrollTop >=
          50,
      );
    };
    const obs = new ResizeObserver(adjust);
    obs.observe(viewport);
    if (viewport.firstElementChild) obs.observe(viewport.firstElementChild);
    adjust();
    return () => obs.disconnect();
  }, [thread, visible]);
  useEffect(() => {
    if (visible && quote.length && (!review || !grouped))
      input.current?.focus();
  }, [quote, visible]);
  function select(id: string) {
    if (thread === id) return;
    ++directorySeq.current;
    ++seq.current;
    reachedStart.current = false;
    setMore(false);
    setSwitching(true);
    setAway(false);
    setRows([]);
    ask(undefined);
    setThread(id);
    localStorage[scopeKey("thread")] = id;
    follow.current = true;
    if (draft || files.length || quote.length)
      drafts.current.set(thread, { draft, files, quote });
    else drafts.current.delete(thread);
    setDraft(drafts.current.get(id)?.draft || "");
    setFiles(drafts.current.get(id)?.files || []);
    restoreQuotes(drafts.current.get(id)?.quote || []);
    setError("");
    requestAnimationFrame(() => {
      if (
        !stageRef.current
          ?.closest(".studio")
          ?.querySelector(".session-options, .thread-menu")
      )
        input.current?.focus({ preventScroll: true });
    });
  }
  function stage(add: File[]) {
    const next = [...files];
    for (const file of add) {
      if (
        !/\.(png|jpg|jpeg|gif|webp|pdf|md|txt|html?|csv|json)$/i.test(file.name)
      )
        return setError({ key: "chat.error.unsupportedFile" });
      if (
        !next.some(
          (f) =>
            f.name === file.name &&
            f.lastModified === file.lastModified &&
            f.size === file.size,
        )
      )
        next.push(file);
    }
    if (
      next.length > 8 ||
      next.reduce((sum, f) => sum + f.size, 0) > 25 * 1024 * 1024
    )
      return setError({ key: "chat.error.attachmentLimit" });
    setError("");
    setFiles(next);
    input.current?.focus();
  }
  async function send() {
    if (pending || busy || !canSend) return;
    if (!cfg.agent) {
      setError({ key: "chat.error.selectModel" });
      settings();
      return;
    }
    setPending(true);
    setError("");
    try {
      const attachments = await Promise.all(
        files.map(async (f) => ({
          name: f.name,
          bytes: new Uint8Array(await f.arrayBuffer()),
        })),
      );
      const text = [...quote, draft.trim()].filter(Boolean).join("\n");
      const { turns } = await window.radar.send({
        thread,
        text,
        effort,
        review: reviewMode === "auto" ? "auto" : reviewMode === "ask",
        files: attachments,
      });
      ++seq.current;
      follow.current = true;
      setRows((old) =>
        turns.length === 60
          ? [...old.filter((t) => t.id < turns[0].id), ...turns]
          : turns,
      );
      drafts.current.delete(thread);
      setDraft("");
      setFiles([]);
      clear();
      void loadThreads();
    } catch (e) {
      setError(message(e));
    } finally {
      setPending(false);
      if (document.activeElement === document.body)
        requestAnimationFrame(() => input.current?.focus());
    }
  }
  const older = async () => {
    try {
      const { turns } = await control("history", {
        thread,
        before: rows[0].id,
      });
      if (
        localStorage[scopeKey("thread")] &&
        localStorage[scopeKey("thread")] !== thread
      )
        return;
      const h = list.current!.scrollHeight;
      if (turns.length < 60) reachedStart.current = true;
      setMore(!reachedStart.current);
      setRows((prev) => [...turns, ...prev]);
      requestAnimationFrame(() => {
        if (list.current)
          list.current.scrollTop += list.current.scrollHeight - h;
      });
    } catch (e) {
      setError(message(e));
    }
  };
  return (
    <aside
      className={"studio " + (full ? "full " : "") + (drag ? "drag" : "")}
      hidden={!visible}
      onDragOver={(e) => {
        e.preventDefault();
        setDrag(true);
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node)) setDrag(false);
      }}
      onDrop={(e) => {
        e.preventDefault();
        setDrag(false);
        stage([...e.dataTransfer.files]);
      }}
    >
      <header>
        <ThreadPicker
          stage={stageRef}
          current={thread}
          directory={directory}
          disabled={pending}
          choose={select}
          load={loadThreads}
          apply={(data) => {
            ++directorySeq.current;
            setDirectory(data);
          }}
          forget={(id) => drafts.current.delete(id)}
          drafts={[...drafts.current.entries()]
            .filter(([id]) => id !== thread)
            .map(([thread, d]) => ({
              thread,
              title:
                t("chat.draft.prefix") +
                (d.draft || d.files[0]?.name || citationTitle(d.quote[0])),
            }))}
        />
        {away && (
          <button
            className="jump-latest"
            title={t("chat.action.jumpLatest")}
            aria-label={t("chat.action.jumpLatest")}
            onClick={() => {
              follow.current = true;
              setAway(false);
              if (list.current)
                list.current.scrollTop = list.current.scrollHeight;
            }}
          >
            <ArrowDown />
          </button>
        )}
        <button
          title={t("chat.action.newChat")}
          aria-label={t("chat.action.newChat")}
          disabled={pending}
          onClick={() => select(crypto.randomUUID().replaceAll("-", ""))}
        >
          <SquarePen />
        </button>
        <button
          title={full ? t("chat.action.sideBySide") : t("chat.action.expand")}
          aria-label={
            full ? t("chat.action.sideBySide") : t("chat.action.expand")
          }
          onClick={expand}
        >
          {full ? <Minimize2 /> : <Maximize2 />}
        </button>
        <button
          title={t("chat.action.close")}
          aria-label={t("chat.action.close")}
          onClick={close}
        >
          <X />
        </button>
      </header>
      <div ref={stageRef} className="message-stage">
        {full && visible && (
          <TurnRail
            view={list}
            jump={() => {
              follow.current = false;
            }}
            anchors={rows
              .filter((r) => r.source === "user")
              .map((r) => {
                const lines = splitAttachments(r.prompt)[0].split("\n").filter(Boolean);
                return {
                  id: r.id,
                  prompt: (
                    lines.find(
                      (l) => l === citationTitle(l),
                    ) ||
                    citationTitle(lines[0] || t("chat.attachment.fallback"))
                  ).slice(0, 180),
                };
              })}
          />
        )}
        <div
          className="messages"
          ref={list}
          onClickCapture={(e) => {
            const disclosure = (e.target as Element).closest("summary");
            if (disclosure) {
              follow.current = false;
              const view = e.currentTarget;
              requestAnimationFrame(() => {
                const room =
                  view.getBoundingClientRect().bottom -
                  disclosure.getBoundingClientRect().bottom;
                if (room < 65 && disclosure.parentElement?.hasAttribute("open"))
                  view.scrollTop += Math.min(100, view.clientHeight / 3);
              });
            }
          }}

          onScroll={(e) => {
            const l = e.currentTarget;
            follow.current = l.scrollHeight - l.scrollTop - l.clientHeight < 50;
            setAway(!follow.current);
          }}
        >
          <div key={thread} className="conversation">
            {more && rows.length > 0 && (
              <button onClick={older}>
                {t("chat.action.earlierMessages")}
              </button>
            )}
            {rows.map((row) => (
              <Reply key={row.id} row={row} profile={profile} />
            ))}
            {!switching && !rows.length && !draft.trim() && (
              <div className="welcome">
                <h2>
                  <img src="./swift.svg" alt="" />
                  {readingTitle
                    ? t("chat.welcome.reading")
                    : t("chat.welcome.default")}
                </h2>
                {readingTitle && (
                  <p className="reading-caption">{readingTitle}</p>
                )}
                {(readingTitle
                  ? [
                      t("chat.prompt.reading1"),
                      t("chat.prompt.reading2"),
                      t("chat.prompt.reading3"),
                    ]
                  : [
                      t("chat.prompt.default1"),
                      t("chat.prompt.default2"),
                      t("chat.prompt.default3"),
                    ]
                ).map((q) => (
                  <button
                    key={q}
                    onClick={() => {
                      if (readingTitle) citeCurrent();
                      setDraft(q);
                      input.current?.focus();
                    }}
                  >
                    {q} <ArrowUpRight />
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>
      </div>
      <div className="composeArea">
        {approval && (
          <section className="consent" role="alert">
            <strong>
              <ShieldCheck />
              {APPROVAL_TITLE_KEYS[approval.title]
                ? t(APPROVAL_TITLE_KEYS[approval.title])
                : approval.title}
            </strong>
            <pre key={approval.id} tabIndex={0}>
              {approval.detail}
            </pre>
            <div className="actions">
              <small>{t("chat.approval.autoDenyHint")}</small>
              <span className="grow" />
              <button onClick={() => answer(false)}>
                {t("chat.approval.deny")}
              </button>
              <button className="primary" onClick={() => answer(true)}>
                {approval.title.includes("本轮") ||
                /\bturn\b/i.test(approval.title)
                  ? t("chat.approval.allowTurn")
                  : t("chat.approval.allowOnce")}
              </button>
            </div>
          </section>
        )}
        {error && (
          <div className="error" onClick={() => setError("")}>
            {typeof error === "string" ? error : t(error.key)}
          </div>
        )}
        {count > 1 && hasUnquoted && !review && (
          <button className="compare" onClick={all}>
            {t("chat.quote.allOpen", { count })}
          </button>
        )}
        <div className="composer">
          {grouped && (
            <button
              className="reference-count"
              ref={summaryButton}
              aria-expanded={review}
              onClick={() => reviewing(!review)}
            >
              {quote.length ? <FileText /> : <Paperclip />}
              {[
                quote.length
                  ? t(
                      quote.length === 1
                        ? "chat.quote.countOne"
                        : "chat.quote.countMany",
                      { count: quote.length },
                    )
                  : "",
              ]
                .filter(Boolean)
                .join(" · ")}
              <ChevronDown className="fold-arrow" />
            </button>
          )}
          {quote.length > 0 && (!grouped || review) && (
            <div
              role="group"
              aria-label={t("chat.composer.attachmentsLabel")}
              className={"attachments" + (grouped ? " review-files" : "")}
            >
              {quote.map((q) => (
                <button
                  key={q}
                  title={t("chat.quote.remove", { title: citationTitle(q) })}
                  className="chip"
                  onClick={() => clear(q)}
                >
                  <FileText />
                  <b>{citationTitle(q)}</b>
                  <X />
                </button>
              ))}
            </div>
          )}
          {!!files.length && (
            <div className="file-tray">
              {files.map((f) => (
                <Attachment
                  key={f.name + ":" + f.lastModified + ":" + f.size}
                  file={f}
                  remove={() => setFiles(files.filter((x) => x !== f))}
                />
              ))}
            </div>
          )}
          <textarea
            ref={input}
            value={draft}
            disabled={pending}
            rows={2}
            aria-label={t("chat.composer.inputLabel")}
            placeholder={
              quote.length
                ? t("chat.composer.placeholderQuoted")
                : t("chat.composer.placeholder")
            }
            onChange={(e) => setDraft(e.target.value)}
            onPaste={(e) => {
              if (e.clipboardData.files.length) {
                e.preventDefault();
                stage([...e.clipboardData.files]);
              }
            }}
            onKeyDown={(e) => {
              if (e.nativeEvent.isComposing || e.keyCode === 229) return;
              if (e.key === "Escape") {
                e.preventDefault();
                e.currentTarget.blur();
                return;
              }
              if (e.key === "Enter" && !e.shiftKey) {
                e.preventDefault();
                void send();
              }
            }}
          />
          <div className="actions">
            <input
              hidden
              multiple
              type="file"
              ref={pick}
              accept=".pdf,.md,.txt,.html,.htm,.csv,.json,.jpg,.jpeg,.gif,.png,.webp"
              onChange={(e) => {
                stage([...(e.target.files || [])]);
                e.target.value = "";
              }}
            />
            <button
              title={t("chat.composer.attach")}
              aria-label={t("chat.composer.attach")}
              onClick={() => pick.current?.click()}
            >
              <Paperclip />
            </button>
            <button
              className="model"
              title={t("chat.composer.modelTip", {
                engine:
                  cfg.engine === "api"
                    ? t("chat.engine.api")
                    : instanceLabel || engines[cfg.engine] || cfg.engine,
              })}
              onClick={settings}
            >
              <Cpu />
              <b>
                {cfg.agent === NATIVE_DEFAULT_MODEL
                  ? t("settings.models.nativeDefault")
                  : cfg.agent || t("chat.composer.selectModel")}
              </b>
              <ChevronDown />
            </button>
            <Choice
              heading
              icon={<Brain />}
              label={t("chat.effort.label")}
              value={effort}
              change={effortLevel}
              options={[
                { id: "auto", name: t("chat.effort.auto") },
                ...effortOptions
                  .filter((id) => id !== "auto")
                  .map((id) => ({ id, name: effortNames[id] ?? id })),
              ]}
            />
            <Choice
              heading
              icon={reviewMode === "auto" ? <ShieldCheck /> : reviewMode === "ask" ? <ShieldQuestion /> : <ShieldOff />}
              label={t("chat.policy.label")}
              note={t("chat.policy.note")}
              value={reviewMode}
              change={(id) => {
                if (id !== "ask" && id !== "auto" && id !== "deny") return;
                mode((m) => ({ ...m, [thread]: id }));
                localStorage.setItem(reviewKey, id);
              }}
              options={Object.entries(policies).map(([id, name]) => ({ id, name }))}
            />
            <span className="grow" />
            {busy ? (
              <button
                className="send"
                disabled={stopping}
                title={
                  stopping ? t("chat.stop.stopping") : t("chat.stop.label")
                }
                aria-label={
                  stopping ? t("chat.stop.stoppingAria") : t("chat.stop.label")
                }
                onClick={() => {
                  if (stopping) return;
                  setStopping(true);
                  if (stopGuard.current != null)
                    window.clearTimeout(stopGuard.current);
                  stopGuard.current = window.setTimeout(() => {
                    stopGuard.current = null;
                    setStopping(false);
                  }, 5000);
                  control("stop", { thread })
                    .then(() => reload())
                    .catch((e) => {
                      if (stopGuard.current != null) {
                        window.clearTimeout(stopGuard.current);
                        stopGuard.current = null;
                      }
                      setStopping(false);
                      setError(message(e));
                    });
                }}
              >
                <Square />
              </button>
            ) : (
              <button
                className="send"
                disabled={!canSend || pending}
                title={t("chat.send.label")}
                aria-label={t("chat.send.label")}
                onClick={send}
              >
                <ArrowUp />
              </button>
            )}
          </div>
        </div>
      </div>
    </aside>
  );
}
