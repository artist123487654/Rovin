import { duration, RunningTime, WorkLog, type WorkItem } from "./WorkLog";
import { Choice, Calendar } from "./Choice";
import { useEffect, useRef, useState } from "react";
import { ChevronDown, ChevronLeft, ChevronRight, Search } from "lucide-react";
import { api, message, control } from "./shared";
import { t as translate, useI18n } from "./i18n";
import { localReply, type SystemNote } from "./systemNotes";
import { NATIVE_DEFAULT_MODEL } from "./modelConfig";

type Counts = {
  fetched: number;
  kept: number;
  selected: number;
  selected_kept: number;
};
type Source = Counts & {
  id: string;
  name: string;
  last_fetch_at?: string;
  consecutive_errors?: number;
};
type TokenGroup = { tokens?: number; prompt_tokens?: number; completion_tokens?: number; cached_tokens?: number };
type TokenGroups = Partial<Record<"automatic" | "chat" | "screening", TokenGroup>>;
export type Report = Counts & {
  research?: TokenGroups;
  month_to_date?: TokenGroups;
  sources: Source[];
  fetched_groups: number;
  kept_groups: number;
  selected_groups: number;
  selected_kept_groups: number;
  prompt_tokens: number;
  completion_tokens: number;
  cached_tokens: number;
  scanned_groups?: number;
  batches_ok: number;
  batches_failed: number;
};
const rate = (s: Counts) => (s.fetched ? s.selected / s.fetched : 0);
function moveDate(date: string, days: number) {
  return new Date(Date.parse(date) + days * 86400000)
    .toISOString()
    .slice(0, 10);
}
const percent = (n: number, d: number) =>
  !d
    ? "—"
    : n > 0 && n / d < 0.001
      ? "<0.1%"
      : n < d && n / d > 0.999
        ? ">99.9%"
        : ((100 * n) / d).toFixed(1) + "%";
const metrics = ["fetched", "kept", "selected"] as const;
type Day = { date: string; values: number[] };
function Distribution({
  counts: c,
  overview = false,
}: {
  counts: Counts;
  overview?: boolean;
}) {
  const { t, isEn, formatNumber } = useI18n();
  // A selected item can also be in the initial selection. Count it only once in the strip.
  const segments = [
    { label: t("stats.segSelected"), count: c.selected },
    {
      label: t("stats.segKeptOnly"),
      count: Math.max(0, c.kept - c.selected_kept),
    },
    {
      label: t("stats.segOther"),
      count: Math.max(0, c.fetched - c.kept - c.selected + c.selected_kept),
    },
  ];

  const unit = overview ? t("stats.unitGroups") : t("stats.unitItems");
  const description = c.fetched
    ? segments
        .map(({ label, count }) =>
          t("stats.distPart", {
            label,
            count: formatNumber(count),
            unit,
            pct: percent(count, c.fetched),
          }),
        )
        .join(isEn ? ", " : "，")
    : t("stats.noFetchDay");
  return (
    <>
      <div
        className="distribution"
        role="img"
        title={description}
        aria-label={description}
        data-empty={!c.fetched}
      >
        {segments.map(
          ({ label, count }, i) =>
            count > 0 && (
              <i key={label} className={"part" + i} style={{ flex: count }} />
            ),
        )}
      </div>
      {overview && (
        <div className="distribution-key">
          {segments.map(({ label, count }, i) => (
            <span
              className={"part" + i}
              key={label}
              title={t("stats.distKeyTip", { count: formatNumber(count) })}
            >
              {label} <b>{percent(count, c.fetched)}</b>
            </span>
          ))}
          <small>{t("stats.dedupedNote")}</small>
        </div>
      )}
    </>
  );
}

function TokenUsage({ stats: s }: { stats: Report }) {
  const { t, formatNumber } = useI18n();
  const n = (v?: number) => v == null ? "—" : formatNumber(v);
  const total = (v?: TokenGroup) => v?.tokens ??
    (v?.prompt_tokens == null || v.completion_tokens == null ? undefined : v.prompt_tokens + v.completion_tokens);
  return (
    <details className="usage">
      <summary>
        <b>{t("stats.tokenUsage")}</b>
        <span className="batch-info">
          <span>{t("stats.dayTotal")} {n((total(s) ?? 0) + (total(s.research?.automatic) ?? 0) + (total(s.research?.chat) ?? 0))}</span>
          {s.scanned_groups != null && <span>{t("stats.batch", {count:n(s.scanned_groups)})}</span>}
          <span>{t("stats.ok", {count:n(s.batches_ok)})}</span>
          <span className={s.batches_failed ? "error" : ""}>{t("stats.failedBatches", {count:n(s.batches_failed)})}</span>
        </span>
        <ChevronDown className="fold-arrow" />
      </summary>
      <div className="usage-grid">
        <table aria-label={t("stats.tokenUsage")}>
          <thead><tr>
            <th scope="col">{t("stats.category")}</th>
            <th scope="col">{t("stats.input")}</th>
            <th scope="col">{t("stats.hit")}</th>
            <th scope="col">{t("stats.miss")}</th>
            <th scope="col">{t("stats.output")}</th>
            <th scope="col">{t("stats.dayTotal")}</th>
            <th scope="col" title={t("stats.monthTip")}>{t("stats.monthTotal")}</th>
          </tr></thead>
          <tbody>
            {(["screening","automatic","chat"] as const).map(key => {
              const day = key === "screening" ? s : s.research?.[key];
              const month = s.month_to_date?.[key];
              if (!day && !month) return null;
              const input = day?.prompt_tokens, cached = day?.cached_tokens;
              return <tr key={key}>
                <th scope="row">{t(key === "screening" ? "stats.screen" : key === "automatic" ? "stats.auto" : "stats.chat")}</th>
                <td>{n(input)}</td>
                <td>{n(cached)}</td>
                <td>{n(input == null || cached == null ? undefined : Math.max(0, input - cached))}</td>
                <td>{n(day?.completion_tokens)}</td>
                <td><b>{n(total(day))}</b></td>
                <td>{n(total(month))}</td>
              </tr>;
            })}
          </tbody>
        </table>
      </div>
    </details>
  );
}

type BackgroundTurn = {
  id: number;
  source: string;
  status: string;
  prompt: string;
  reply: string;
  activity: {
    systemNotes?: SystemNote[];
    started?: number;
    elapsed?: number;
    model?: string;
    tools?: Record<string, WorkItem>;
    retry?: { count: number; http?: string };
  };
};

type ScreeningRun = {
  id: number;
  started_at: string;
  finished_at: string;
  model: string;
  scanned_groups: number;
  kept_groups: number;
  dropped_groups: number;
  urgent_groups: number;
  batches_ok: number;
  batches_failed: number;
  prompt_tokens: number;
  cached_tokens: number;
  completion_tokens: number;
  total_tokens: number;
  wake_triggered: number;
  failed: boolean;
  http: string | null;
};

type Task = { started: number } & (
  | { kind: "screen"; run: ScreeningRun; turn?: never }
  | { kind: "auto"; turn: BackgroundTurn; run?: never }
);
const taskDate: Intl.DateTimeFormatOptions = {
  timeZone: "Asia/Shanghai", month: "2-digit", day: "2-digit",
  hour: "2-digit", minute: "2-digit", hourCycle: "h23",
};
const activeTurn = (turn: BackgroundTurn) => ["queued", "running"].includes(turn.status);
const taskOrder = ({ turn, started }: Task) =>
  turn && activeTurn(turn) ? Number.MAX_SAFE_INTEGER : started;

function recentTasks(turns: BackgroundTurn[], screenings: ScreeningRun[] = []) {
  const tasks: Task[] = [];
  for (const turn of turns.slice().reverse()) {
    tasks.push({ kind: "auto", started: turn.activity.started || 0, turn });
  }
  for (const run of screenings) {
    tasks.push({ kind: "screen", started: Date.parse(run.started_at) || 0, run });
  }
  return tasks.sort((a, b) => taskOrder(b) - taskOrder(a));
}

function ScreeningDetails({ run }: { run: ScreeningRun }) {
  const { t, formatNumber: n } = useI18n();
  return <div className="screening-details">
    <div>
      {t("stats.screenBreakdown", { dropped: n(run.dropped_groups), urgent: n(run.urgent_groups) })}
      {run.wake_triggered ? " · " + t("stats.wokeAgent") : null}
    </div>
    <div>
      {t("stats.ok", { count: n(run.batches_ok) })} · {" "}
      <span className={run.failed ? "error" : ""}>
        {t("stats.failedBatches", { count: n(run.batches_failed) })}
        {run.http && " · HTTP " + run.http}
      </span>
    </div>
    <div>{t("stats.runTokens", {
      input: n(run.prompt_tokens), cached: n(run.cached_tokens), output: n(run.completion_tokens),
      total: n(run.total_tokens || run.prompt_tokens + run.completion_tokens),
    })}</div>
  </div>;
}

function BackgroundTasks({ rev }: { rev: number }) {
  const { t, isEn, formatDate, formatNumber } = useI18n();
  const [open, expand] = useState(false);
  const [rows, setRows] = useState<Task[]>();
  const [kind, filter] = useState<"all" | Task["kind"]>("all");
  const [limit, setLimit] = useState(8);
  const [error, fail] = useState("");
  const [stopping, stop] = useState<number>();
  const [refresh, reload] = useState(0);
  useEffect(() => {
    if (!open) return;
    let live = true;
    let timer: number;
    async function load() {
      try {
        const { turns, screenings } = await control("automation", { screenings: true });
        if (!live) return;
        setRows(recentTasks(turns, screenings));
        fail("");
        if (turns.some(activeTurn)) {
          timer = window.setTimeout(load, 2000);
        }
      } catch (e) {
        if (live) fail(message(e));
      }
    }
    void load();
    return () => { live = false; window.clearTimeout(timer); };
  }, [open, rev, refresh]);

  async function cancel(id: number) {
    stop(id);
    try {
      await control("automation", { stop: id });
      reload(n => n + 1);
    } catch (e) {
      fail(message(e));
    } finally {
      stop(undefined);
    }
  }

  const states: Record<string, string> = {
    done: t("stats.completed"), queued: t("chat.status.queued"),
    running: t("chat.status.running"), failed: t("chat.status.failed"),
    cancelled: t("chat.status.cancelled"), interrupted: t("chat.status.interrupted"),
  };
  const visible = rows?.filter(row => kind === "all" || row.kind === kind);
  return (
    <details className="usage background-tasks" onToggle={e => {
      if (e.target === e.currentTarget) expand(e.currentTarget.open);
    }}>
      <summary><b>{t("stats.jobs")}</b> <ChevronDown className="fold-arrow" /></summary>
      {error && <p className="error">{error} <button onClick={() => reload(n => n + 1)}>{t("common.retry")}</button></p>}
      {!error && !rows && <p>{t("common.loading")}</p>}
      {rows && (kind !== "all" || rows.some(row => row.kind === "screen")) &&
        <div className="job-filters" role="group" aria-label={t("stats.jobs")}>
          {(["all", "screen", "auto"] as const).map(value =>
            <button key={value} aria-pressed={kind === value} onClick={() => { filter(value); setLimit(8); }}>
              {t(value === "all" ? "stats.allTasks" : value === "screen" ? "stats.screen" : "stats.auto")}
            </button>)}
        </div>}
      {!error && visible?.length === 0 && <p>{t("stats.noJobs")}</p>}
      {open && visible?.slice(0, limit).map(({ kind, started, run, turn }) => {
        const activity = turn?.activity;
        const model = run?.model || (activity?.model === NATIVE_DEFAULT_MODEL
          ? t("settings.models.nativeDefault") : activity?.model);
        const elapsed = run ? Date.parse(run.finished_at) - started : activity?.elapsed;
        const tools = Object.values(activity?.tools || {});
        const running = turn?.status === "running";
        const retry = running && activity?.retry;
        const wake = turn && t(turn.source === "radar" ? "chat.wake.radar"
          : turn.source === "event" ? "chat.wake.event" : "chat.wake.schedule");
        let result: string;
        if (run) {
          result = t("stats.screenResult", {
            scanned: formatNumber(run.scanned_groups), kept: formatNumber(run.kept_groups),
          });
        } else if (retry) {
          result = [retry.http && "HTTP " + retry.http, t("stats.retrying", { count: retry.count })]
            .filter(Boolean).join(" · ");
        } else {
          result = [wake, states[turn.status]].join(" · ");
        }
        return <div className="job-row" key={kind + (run ?? turn).id}>
          <details>
            <summary>
              <time title={started ? formatDate(started, { ...taskDate, year: "numeric" }) : undefined}>
                {started ? formatDate(started, taskDate) : "—"}
              </time>
              <b>{t(run ? "stats.screen" : "stats.auto")}</b>
              <span className="job-result">
                {run?.failed ? <span className="error">{t(run.scanned_groups ? "stats.partialFailure" : "stats.screenFailed")}</span>
                  : <span className={turn?.status === "failed" ? "error" : ""}>{result}</span>}
              </span>
              <span className="job-model" title={model}>{model || "—"}</span>
              <span className="job-time">{running && started ? <RunningTime start={started} />
                : elapsed != null && elapsed >= 0 && started ? duration(elapsed,isEn) : "—"}</span>
              <ChevronDown className="fold-arrow" />
            </summary>
            {run && <>
              {run.failed && run.scanned_groups > 0 && <div>{result}</div>}
              <ScreeningDetails run={run} />
            </>}
            {turn && <>
              <p>{turn.prompt}</p>
              {tools.length > 0 && <WorkLog items={tools} turnStatus={turn.status} />}
              {turn.reply && <p className="job-reply">{localReply(turn.reply, turn.activity.systemNotes, (key, language) => translate(key, undefined, language))}</p>}
            </>}
          </details>
          {turn && activeTurn(turn) && <button disabled={stopping === turn.id} onClick={() => cancel(turn.id)}>
            {t(stopping === turn.id ? "chat.stop.stopping" : "chat.stop.label")}
          </button>}
        </div>;
      })}
      {visible && visible.length > limit && <button className="more-tasks" onClick={() => setLimit(limit + 8)}>
        {t("stats.moreTasks")}
      </button>}
    </details>
  );
}

export function Stats({
  today,
  current,
  rev,
}: {
  today: string;
  current: Report;
  rev: number;
}) {
  const { t, formatDateTime, formatNumber } = useI18n();
  const labels = [
    t("stats.metricFetched"),
    t("stats.metricKept"),
    t("stats.metricSelected"),
  ];
  const [date, pick] = useState(""),
    [snapshot, set] = useState<{ date: string; stats: Report }>();
  const [error, fail] = useState(""),
    [sort, order] = useState("count"),
    [q, search] = useState(""),
    [filter, show] = useState("all");
  const [index, go] = useState(0);
  const day = date || today;
  const s =
    day === today ? current : snapshot?.date === day ? snapshot.stats : null;
  const [metric, focus] = useState(0);
  const [week, series] = useState<Day[]>([]);
  const [weekError, warn] = useState(false);
  useEffect(() => {
    if (!day) return;
    let live = true;
    warn(false);
    control("week", { date: day })
      .then((v) => {
        if (live) series(v.days);
      })
      .catch(() => {
        if (live) {
          warn(true);
          series([]);
        }
      });
    return () => {
      live = false;
    };
  }, [day, rev]);
  const trend = week.at(-1)?.date === day ? week : [];
  const c = s && {
    fetched: s.fetched_groups,
    kept: s.kept_groups,
    selected: s.selected_groups,
    selected_kept: s.selected_kept_groups,
  };
  const sourceHead = useRef<HTMLDivElement>(null);
  function turnPage(page: number) {
    go(page);
    sourceHead.current?.scrollIntoView({ block: "start" });
  }
  const size = 10;
  const sources = (s?.sources || [])
    .filter(
      (row) =>
        (filter === "all" ||
          (filter === "fail" ? row.consecutive_errors : row.fetched)) &&
        row.name.toLowerCase().includes(q.trim().toLowerCase()),
    )
    .sort(
      (a, b) =>
        (sort === "rate"
          ? rate(b) - rate(a)
          : sort === "volume"
            ? b.fetched - a.fetched
            : 0) ||
        b.selected - a.selected ||
        b.kept - a.kept ||
        b.fetched - a.fetched ||
        a.name.localeCompare(b.name),
    );
  const pages = Math.ceil(sources.length / size);
  const page = Math.min(index, Math.max(0, pages - 1));
  function change(d: string) {
    if (d && d <= today && d >= "2025-01-01") {
      pick(d === today ? "" : d);
      go(0);
      fail("");
    }
  }
  useEffect(() => {
    let live = true;
    fail("");
    if (day && day !== today)
      api("mobile?date=" + day)
        .then((v) => {
          if (live) set(v);
        })
        .catch((e) => {
          if (live) fail(message(e));
        });
    return () => {
      live = false;
    };
  }, [day, today, rev]);
  return (
    <div className="scroll stats report">
      <article>
        <div className="actions day">
          <h2>{t("stats.title")}</h2>
          <small>UTC+8</small>
          <span className="grow" />
          <button
            title={t("stats.prevDay")}
            disabled={!day || day <= "2025-01-01"}
            onClick={() => change(moveDate(day, -1))}
          >
            <ChevronLeft />
          </button>
          <Calendar value={day} change={change} max={today} />
          <button
            title={t("stats.nextDay")}
            disabled={!day || day === today}
            onClick={() => change(moveDate(day, 1))}
          >
            <ChevronRight />
          </button>
          <button disabled={day === today} onClick={() => change(today)}>
            {t("stats.today")}
          </button>
        </div>
        {error && <p className="error">{error}</p>}
        {c && s?.sources ? (
          <>
            <section
              className="day-report"
              aria-label={t("stats.dayReportAria")}
            >
              <div className="metrics">
                {metrics.map((key, i) => (
                  <button
                    key={key}
                    className={"tone" + i}
                    aria-pressed={metric === i}
                    onClick={() => focus(i)}
                    title={t("stats.viewTrendTip", { metric: labels[i] })}
                  >
                    <span>{labels[i]}</span>
                    <strong>{formatNumber(c[key])}</strong>
                  </button>
                ))}
              </div>
              <Distribution counts={c} overview />
            </section>
            <section
              className="history-strip"
              aria-label={t("stats.weekTrendAria")}
            >
              <div>
                {t("stats.past7Days")} <b>{labels[metric]}</b>
              </div>
              <div className="report-week">
                {trend.map((d) => (
                  <button
                    key={d.date}
                    aria-current={d.date === day ? "date" : undefined}
                    disabled={d.date < "2025-01-01"}
                    onClick={() => change(d.date)}
                    title={t("stats.weekPointTip", {
                      date: d.date,
                      metric: labels[metric],
                      count: formatNumber(d.values[metric]),
                    })}
                  >
                    <small>{d.date.slice(5).replace("-", "/")}</small>
                    <strong>{formatNumber(d.values[metric])}</strong>
                  </button>
                ))}
                {!trend.length && (
                  <small>
                    {weekError
                      ? t("stats.weekUnavailable")
                      : t("stats.weekLoading")}
                  </small>
                )}
              </div>
            </section>
            <TokenUsage stats={s} />
            <BackgroundTasks rev={rev} />
            <div className="actions source-head" ref={sourceHead}>
              <h3>
                {t("stats.sourcesHeading")}{" "}
                <small>
                  {t("stats.sourcesUpdated", {
                    active: s.sources.filter((r) => r.fetched).length,
                    total: s.sources.length,
                  })}
                </small>
              </h3>
              <span className="grow" />
              <div className="actions report-filter">
                <Choice
                  label={t("stats.sortLabel")}
                  value={sort}
                  change={(v) => {
                    order(v);
                    go(0);
                  }}
                  options={[
                    { id: "count", name: t("stats.sortContribution") },
                    { id: "rate", name: t("stats.sortRate") },
                    { id: "volume", name: t("stats.sortVolume") },
                  ]}
                />
                <div className="field">
                  <Search />
                  <input
                    type="search"
                    spellCheck={false}
                    placeholder={t("stats.searchSources")}
                    value={q}
                    onChange={(e) => {
                      search(e.target.value);
                      go(0);
                    }}
                  />
                </div>
                <Choice
                  label={t("stats.filterLabel")}
                  value={filter}
                  change={(v) => {
                    show(v);
                    go(0);
                  }}
                  options={[
                    { id: "all", name: t("stats.filterAll") },
                    { id: "active", name: t("stats.filterActive") },
                    { id: "fail", name: t("stats.filterFail") },
                  ]}
                />
              </div>
            </div>
            {!sources.length && (
              <div className="empty">{t("stats.noMatchingSources")}</div>
            )}
            <ul className="rss-list" aria-label={t("stats.rssListAria")}>
              {sources.slice(page * size, page * size + size).map((row) => (
                <li key={row.id}>
                  <div className="rss-heading">
                    <h4>{row.name}</h4>
                    <small
                      title={
                        row.last_fetch_at
                          ? formatDateTime(row.last_fetch_at)
                          : undefined
                      }
                    >
                      {row.consecutive_errors
                        ? t("stats.consecutiveErrors", {
                            count: formatNumber(row.consecutive_errors),
                          })
                        : row.last_fetch_at
                          ? t("stats.lastFetchOk")
                          : t("stats.noFetchRecord")}
                    </small>
                  </div>
                  <Distribution counts={row} />
                  <div className="rss-counts">
                    <span>
                      {t("stats.sourceFetched")}{" "}
                      <b>{formatNumber(row.fetched)}</b>
                      {t("stats.sourceFetchedUnit")
                        ? " " + t("stats.sourceFetchedUnit")
                        : ""}
                    </span>
                    <span>
                      {t("stats.sourceKept")} <b>{formatNumber(row.kept)}</b>
                    </span>
                    <span
                      title={t("stats.featureRateTip", {
                        rate: percent(row.selected, row.fetched),
                      })}
                    >
                      {t("stats.sourceSelected")}{" "}
                      <b>{formatNumber(row.selected)}</b>
                    </span>
                  </div>
                </li>
              ))}
            </ul>
            {pages > 1 && (
              <div className="actions paging">
                <small>
                  {t("stats.totalSources", { count: sources.length })}
                </small>
                <span className="grow" />
                <button disabled={!page} onClick={() => turnPage(page - 1)}>
                  {t("common.prevPage")}
                </button>
                {page + 1} / {pages}
                <button
                  disabled={page + 1 >= pages}
                  onClick={() => turnPage(page + 1)}
                >
                  {t("common.nextPage")}
                </button>
              </div>
            )}
          </>
        ) : (
          !error && t("stats.loading")
        )}
      </article>
    </div>
  );
}
