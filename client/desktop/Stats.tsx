import { Choice, Calendar } from "./Choice";
import { useEffect, useRef, useState } from "react";
import { ChevronDown, ChevronLeft, ChevronRight, Search } from "lucide-react";
import { api, message, control } from "./shared";
import { useI18n } from "./i18n";

type Counts = {
  fetched: number;
  kept: number;
  selected: number;
  selected_kept: number;
  pending: number;
};
type Source = Counts & {
  id: string;
  name: string;
  last_fetch_at?: string;
  consecutive_errors?: number;
};
export type Report = Counts & {
  sources: Source[];
  fetched_groups: number;
  kept_groups: number;
  selected_groups: number;
  selected_kept_groups: number;
  pending_groups: number;
  prompt_tokens: number;
  completion_tokens: number;
  cached_tokens: number;
  cost_cny: number;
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
    pending: s.pending_groups,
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
                <div>
                  <span>{t("stats.metricPending")}</span>
                  <strong>{formatNumber(c.pending)}</strong>
                </div>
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
            <details className="usage">
              <summary>
                {t("stats.usageSummary", {
                  tokens: formatNumber(s.prompt_tokens + s.completion_tokens),
                  ok: s.batches_ok,
                  failed: s.batches_failed,
                })}{" "}
                <ChevronDown className="fold-arrow" />
              </summary>
              <p>
                {t("stats.usageDetail", {
                  prompt: s.prompt_tokens,
                  cached: s.cached_tokens,
                  completion: s.completion_tokens,
                })}
              </p>
              <p>
                {s.cost_cny
                  ? t("stats.costEstimate", { cost: s.cost_cny })
                  : t("stats.noCostEstimate")}
              </p>
            </details>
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
                    <span>
                      {t("stats.sourcePending")}{" "}
                      <b>{formatNumber(row.pending)}</b>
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
