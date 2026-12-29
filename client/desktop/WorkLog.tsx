// Adapted from RedPen StudioPanel. Native activity only, no editor or child-session actions.
import { useEffect, useState } from "react";
import {
  Check,
  ChevronDown,
  Clock3,
  Layers3,
  LoaderCircle,
  CircleAlert,
  Square,
} from "lucide-react";
import { getLocale, t as translate, useI18n, type I18nKey } from "./i18n";

export interface WorkItem {
  id: string;
  name: string;
  status: string;
  summary: string;
  detail?: string;
  elapsedMs?: number;
}

export function duration(ms: number, isEn?: boolean) {
  const locale = isEn === undefined ? getLocale() : isEn ? "en-US" : "zh-CN";
  const seconds = Math.floor(ms / 1000);
  if (seconds < 60) {
    return translate("worklog.sec", { s: (ms / 1000).toFixed(1) }, locale);
  }
  return translate(
    "worklog.minSec",
    { m: Math.floor(seconds / 60), s: seconds % 60 },
    locale,
  );
}

export function RunningTime({ start, en }: { start: number; en?: boolean }) {
  const { isEn } = useI18n();
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, []);
  return (
    <span style={{ whiteSpace: "nowrap", fontVariantNumeric: "tabular-nums" }}>
      {duration(Math.max(0, now - start), en ?? isEn)}
    </span>
  );
}

// Keep native tool names and payloads available behind a readable description.
const operationKeys: Record<string, I18nKey> = {
  "triage-list": "worklog.op.triage-list",
  read: "worklog.op.read",
  related: "worklog.op.related",
  latest: "worklog.op.latest",
  brief: "worklog.op.brief",
  review: "worklog.op.review",
  "--help": "worklog.op.--help",
  search: "worklog.op.search",
  sources: "worklog.op.sources",
  fetch: "worklog.op.fetch",
  unread: "worklog.op.unread",
  trending: "worklog.op.trending",
  stats: "worklog.op.stats",
  interests: "worklog.op.interests",
  triage: "worklog.op.triage",
  "triage-stats": "worklog.op.triage-stats",
  "triage-config": "worklog.op.triage-config",
};

const toolKeys: Record<string, I18nKey> = {
  read: "worklog.tool.readFile",
  write: "worklog.tool.writeFile",
  edit: "worklog.tool.editFile",
  glob: "worklog.tool.findFiles",
  grep: "worklog.tool.searchContent",
  "get-content": "worklog.tool.readFile",
  "get-childitem": "worklog.tool.listDir",
  "select-string": "worklog.tool.searchContent",
  web_search: "worklog.tool.webSearch",
  websearch: "worklog.tool.webSearch",
  webfetch: "worklog.tool.webFetch",
  fetch: "worklog.tool.webFetch",
  bash: "worklog.tool.runCommand",
  shell: "worklog.tool.runCommand",
  exec_command: "worklog.tool.runCommand",
  powershell: "worklog.tool.runCommand",
};

function describe(item: WorkItem, t: (key: I18nKey) => string) {
  const name = item.name.trim();
  const match = name.match(/^radar(?:\.cmd)?\s+([\w-]+)(?:\s+(\d+))?/i);
  if (match) {
    const opKey = operationKeys[match[1].toLowerCase()] || "worklog.op.fallback";
    return t(opKey) + (match[2] ? " #" + match[2] : "");
  }
  const command = name.split(/\s/)[0].toLowerCase();
  if (toolKeys[command]) return t(toolKeys[command]);
  if (/^runtime(\.cmd)?$/i.test(command)) return t("worklog.tool.runtime");
  return name.length < 30 && !/[/\\;$]/.test(name)
    ? name
    : t("worklog.tool.runCommand");
}

export function effectiveToolStatus(
  toolStatus: string,
  turnStatus?: string,
): string {
  const active =
    toolStatus === "running" ||
    toolStatus === "pending" ||
    toolStatus === "queued";
  if (
    active &&
    turnStatus &&
    turnStatus !== "running" &&
    turnStatus !== "queued"
  ) {
    if (turnStatus === "interrupted") return "interrupted";
    if (turnStatus === "cancelled") return "cancelled";
    if (turnStatus === "failed") return "failed";
    if (turnStatus === "done") return "done";
  }
  return toolStatus;
}

export function WorkLog({
  items,
  turnStatus,
}: {
  items: WorkItem[];
  turnStatus?: string;
}) {
  const { t, isEn } = useI18n();
  const resolved = items.map((item) => ({
    ...item,
    status: effectiveToolStatus(item.status, turnStatus),
  }));
  const groups: WorkItem[][] = [];
  for (const item of resolved) {
    const prev = groups.at(-1);
    if (
      prev &&
      item.status === "done" &&
      prev[0].status === "done" &&
      item.name === prev[0].name &&
      item.summary === prev[0].summary
    )
      prev.push(item);
    else groups.push([item]);
  }
  const errors = resolved.filter(
    (entry) => entry.status === "error" || entry.status === "failed",
  ).length;
  const interruptedCount = resolved.filter(
    (entry) => entry.status === "interrupted",
  ).length;
  const cancelledCount = resolved.filter(
    (entry) => entry.status === "cancelled",
  ).length;
  const formatElapsed = (ms: number) =>
    ms < 1000 ? t("worklog.ms", { ms }) : duration(ms, isEn);

  return (
    <details className="activity">
      <summary>
        <Layers3 />
        <span>
          {t(
            resolved.length === 1
              ? "worklog.summary.one"
              : "worklog.summary.many",
            { count: resolved.length },
          )}
        </span>
        {errors > 0 && (
          <span className="issue">
            {t("worklog.summary.failed", { count: errors })}
          </span>
        )}
        {interruptedCount > 0 && (
          <span className="issue">
            {t("worklog.summary.interrupted", { count: interruptedCount })}
          </span>
        )}
        {cancelledCount > 0 && (
          <span className="step-state">
            {t("worklog.summary.stopped", { count: cancelledCount })}
          </span>
        )}
        <ChevronDown className="fold-arrow" />
      </summary>
      <div className="activity-list">
        {groups.map((group) => {
          const item = group[0],
            ms = group.reduce((sum, entry) => sum + (entry.elapsedMs || 0), 0);
          const failed = item.status === "error" || item.status === "failed";
          const interrupted = item.status === "interrupted";
          const cancelled = item.status === "cancelled";
          const running = item.status === "running";
          const state = running
            ? t("worklog.state.running")
            : failed
              ? t("worklog.state.failed")
              : interrupted
                ? t("worklog.state.interrupted")
                : item.status === "done"
                  ? t("worklog.state.done")
                  : cancelled
                    ? t("worklog.state.cancelled")
                    : t("worklog.state.queued");
          const Icon = running
            ? LoaderCircle
            : failed || interrupted
              ? CircleAlert
              : item.status === "done"
                ? Check
                : cancelled
                  ? Square
                  : Clock3;
          const label = describe(item, t);
          return (
            <details key={item.id} className="step">
              <summary>
                <Icon
                  className={
                    failed || interrupted
                      ? "issue"
                      : running
                        ? "working"
                        : "state"
                  }
                  aria-label={state}
                />
                <span className="step-name">{label}</span>
                {(failed || interrupted || cancelled) && (
                  <span
                    className={
                      "step-state" + (failed || interrupted ? " issue" : "")
                    }
                  >
                    {state}
                  </span>
                )}
                {group.length > 1 && (
                  <span>
                    {t("worklog.repeatCount", { count: group.length })}
                  </span>
                )}
                {ms > 0 && <time>{formatElapsed(ms)}</time>}
                <ChevronDown className="fold-arrow" />
              </summary>
              <div className="step-details">
                {group.map((entry, i) => (
                  <div key={entry.id}>
                    {group.length > 1 && (
                      <b>
                        {t("worklog.runIndex", { index: i + 1 })}
                        {entry.elapsedMs != null &&
                          " · " + formatElapsed(entry.elapsedMs)}
                      </b>
                    )}
                    <code>{entry.name}</code>
                    {entry.summary &&
                      entry.summary !== entry.name &&
                      entry.summary !== label && <p>{entry.summary}</p>}
                    {entry.detail &&
                      entry.detail !== entry.name &&
                      entry.detail !== entry.summary && <p>{entry.detail}</p>}
                  </div>
                ))}
              </div>
            </details>
          );
        })}
      </div>
    </details>
  );
}

export function cleanAssistantDisplayText(raw: string): string {
  return raw
    .replace(/:codex-file-citation\{[^}]*\}/g, "")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}
