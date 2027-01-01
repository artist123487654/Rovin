import {
  ArrowUpCircle,
  ArrowUpRight,
  UserRound,
  ChartNoAxesColumn,
  Copy,
  Check,
  ChevronDown,
  MessageCircle,
  Settings as SettingsIcon,
  Maximize2,
  Minimize2,
  Bookmark,
  BookOpen,
  ChevronLeft,
  ChevronRight,
  Ellipsis,
  ExternalLink,
  Languages,
  ListChecks,
  MessageSquarePlus,
  Minus,
  RefreshCw,
  Search,
  SlidersHorizontal,
  Square,
  Trash2,
  Undo2,
  X,
} from "lucide-react";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { Appearance, defaults, useDismiss } from "./Appearance";
import { Calendar, Choice } from "./Choice";
import { Profile } from "./Personal";
import { Settings } from "./Settings";
import { Stats, type Report } from "./Stats";
import { StudioPanel } from "./StudioPanel";
import { UpdateModal } from "./UpdateModal";
import { paneWidths, Side } from "./paneWidths";
import { isMultiBlockBrief } from "./usageFormat";
import {
  api,
  Config,
  control,
  Entry,
  type HostList,
  Markdown,
  message,
  scopeKey,
  title,
  type UpdateState,
} from "./shared";
import { contentLanguages, headline, readingMode, translation, translationRoute, type ReadingMode } from "./contentLanguage";
import { t as translate, getLocale, type Locale, useI18n } from "./i18n";
import "./tabs.css";
import "./style.css";
import "./edition.css";
import "./desktop.css";

function timestamp(s: Entry, locale: Locale = getLocale()) {
  const stamp = s.published_at || s.updated_at;
  if (!stamp) return "";
  const date = new Date(stamp);
  return date.toDateString() === new Date().toDateString()
    ? date.toLocaleTimeString(locale, { hour: "2-digit", minute: "2-digit" })
    : when(stamp, locale);
}
const when = (s?: string, locale: Locale = getLocale()) =>
  s
    ? new Date(s).toLocaleString(locale, {
        month: locale === "en-US" ? "short" : "numeric",
        day: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      })
    : "";
type Home = {
  brief: string;
  stories: Entry[];
  opportunities: Entry[];
  stats: Report;
  date: string;
};
const idOf = (s: Entry) => (s.thesis ? "o" : "n") + s.id;
function remember<T>(name: string, initial: T): [T, (v: T) => void] {
  const [value, set] = useState<T>(
    () => JSON.parse(localStorage.getItem(scopeKey(name)) || "null") ?? initial,
  );
  return [
    value,
    (v: T) => {
      set(v);
      localStorage.setItem(scopeKey(name), JSON.stringify(v));
    },
  ];
}
function summary(s: Entry) {
  const {
    id,
    title,
    title_zh,
    title_en,
    content_language,
    source_name,
    thesis,
    category,
    status,
    published_at,
    updated_at,
    why,
    summary,
    url,
    counter,
    verify,
  } = s;
  return {
    id,
    title,
    title_zh,
    title_en,
    content_language,
    source_name,
    thesis,
    category,
    status,
    published_at,
    updated_at,
    why,
    summary,
    url,
    counter,
    verify,
  };
}
function citationFor(s: Entry, displayed: string) {
  const fields = { id: s.id, title: displayed };
  return s.thesis
    ? translate("story.citeOpportunity", { ...fields, thesis: s.thesis.slice(0, 400) })
    : translate("story.cite", fields);
}
const blankHome: Home = {
  brief: "", date: "", stories: [], opportunities: [], stats: {} as Report,
};

function offsetDay(day: string, delta: number) {
  return new Date(Date.parse(day) + delta * 86400000).toISOString().slice(0, 10);
}

function App() {
  const { t, locale, isEn, formatNumber } = useI18n();
  const [todayHome, setHome] = useState<Home>(blankHome);
  const [archiveDay, setArchiveDay] = useState("");
  const [archive, setArchive] = useState<Home>();
  const [archiveError, setArchiveError] = useState("");
  const homeRequest = useRef(0);
  const [cfg, config] = useState<Config>({
    agent: "",
    engine: "opencode",
    nativeId: "",
    endpoint: "",
    triage: "",
    hasKey: false,
    managed: false,
  });
  const [personal, panel] = useState("");
  const [hosts, updateHosts] = useState<HostList>({
    current: "local",
    list: [],
    warning: "",
  });
  useEffect(() => {
    window.radar
      .hosts()
      .then(updateHosts)
      .catch((e) => fail(message(e)));
  }, []);
  const host = hosts.list.find((h) => h.id === hosts.current);
  const [newsList, setNewsList] = useState<Entry[]>([]);
  const preview = useRef("");
  const [focusMode, focusReading] = useState(false);
  const [about, displayProfile] = useState(false);
  const [spinning, spin] = useState(false);
  const [actions, itemMenu] = useState<{
    entry: Entry;
    x: number;
    y: number;
  } | null>(null);
  const [checked, check] = useState<string[] | null>(null);
  const [removed, notice] = useState<{
    entries: Entry[];
    marks: boolean;
  } | null>(null);
  const [processing, processItems] = useState(false);
  const [settings, showSettings] = useState(false);
  const [updateInfo, setUpdateInfo] = useState<UpdateState | null>(null);
  const [checkingUpdate, setCheckingUpdate] = useState(false);
  const [showUpdateModal, setShowUpdateModal] = useState(false);
  async function checkUpdate(manual = false) {
    if (manual) setCheckingUpdate(true);
    try {
      const res = await window.radar.update("check", { manual });
      setUpdateInfo(res);
    } catch (e) {
      if (manual) {
        setUpdateInfo((prev) => ({
          status: "error",
          currentVersion: prev?.currentVersion || "",
          releaseUrl:
            prev?.releaseUrl ||
            "https://github.com/artist123487654/Rovin/releases",
          checkedAt: Date.now(),
          error: message(e),
        }));
      }
    } finally {
      if (manual) setCheckingUpdate(false);
    }
  }
  async function ignoreUpdate(version: string | null) {
    try {
      const res = await window.radar.update("ignore", { version });
      setUpdateInfo(res);
      if (version) setShowUpdateModal(false);
    } catch {}
  }
  function openRelease(url?: string) {
    void window.radar.update("open", { url });
  }
  useEffect(() => {
    let live = true;
    window.radar
      .update("state")
      .then((res) => {
        if (live) setUpdateInfo(res);
      })
      .catch(() => {});
    const timer = setTimeout(() => {
      if (!live) return;
      window.radar
        .update("check", { manual: false })
        .then((res) => {
          if (live) setUpdateInfo(res);
        })
        .catch(() => {});
    }, 800);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, []);
  const [savedTabs, setTabs] = remember<Entry[]>("tabs", []);
  const [savedMarks, setMarks] = remember<Entry[]>("marks", []);
  const onHost = (entry: Entry) => cfg.contentLanguage
    ? { ...entry, content_language: cfg.contentLanguage } : entry;
  // Reader choices are per-tab and ephemeral. Never overwrite a stored original.
  const [readerTitles, setReaderTitles] = useState<Record<string, string>>({});
  const tabTitle = (s: Entry) => readerTitles[idOf(s)] || title(s);
  const citation = (s: Entry) => citationFor(s, tabTitle(s));
  const tabs = savedTabs.map(onHost);
  const marks = savedMarks.map(onHost);
  const [reading, change] = remember("reading", defaults);
  useEffect(() => {
    if (![552, 748, 960].includes(reading.width))
      change({
        ...reading,
        width: reading.width < 640 ? 552 : reading.width > 855 ? 960 : 748,
      });
  }, []);
  const [typeOpen, showType] = useState(false);
  const typeButton = useRef<HTMLButtonElement>(null);
  useDismiss(typeOpen, ".reading-menu", () => showType(false), typeButton);

  const [prefs, resize] = remember<Partial<Record<Side, number>>>(
    "paneWidths",
    {},
  );
  const [drag, setDrag] = useState<Partial<Record<Side, number>>>({});
  const [quick, isQuick] = useState(false);
  const [styleMode, theme] = remember<"paper" | "sand" | "night">(
    "styleMode", localStorage.getItem(scopeKey("night")) === "true" ? "night" : "paper",
  );
  const [right, dock] = remember("right", false);
  const [width, size] = useState(window.innerWidth),
    [full, expand] = useState(false);
  const [tab, activate] = remember("activeTab", ""),
    [page, go] = remember("section", 0);
  const [err, fail] = useState(""),
    [online, status] = useState(false);
  const [quote, reference] = useState<string[]>([]);
  const [rev, tick] = useState(0);
  const [context, menu] = useState<{ x: number; y: number; id: string } | null>(
    null,
  );

  const panes = paneWidths(width, false, right && !full, { ...prefs, ...drag });
  useDismiss(!!context, ".context", () => menu(null));
  const current = tabs.find((t) => idOf(t) === tab);
  const strip = useRef<HTMLDivElement>(null);
  const visibleTab = about || full ? "" : tab;
  const previousTab = useRef("");
  const focusTab = useRef(false);
  const today = todayHome.date;
  const editionPage = page === 0 || page === 2;
  const historical = !!archiveDay && archiveDay !== today && editionPage;
  const day = historical ? archiveDay : today;
  const yesterday = today && offsetDay(today, -1);
  const home = historical
    ? archive?.date === day ? archive : { ...blankHome, date: day }
    : todayHome;
  const nav = [
    !historical ? t("nav.frontPage") : day === yesterday ? t("edition.yesterday") : t("edition.past"),
    t("nav.newsWire"), t("nav.opportunities"), t("nav.saved"), t("nav.stats"),
  ];
  function chooseDay(value: string) {
    if (!value || value > today || value === day) return;
    select("");
    setArchiveError("");
    setArchiveDay(value === today ? "" : value);
  }
  useEffect(() => {
    if (!historical) return;
    let live = true;
    api("mobile?date=" + day).then((data) => {
      if (!live) return;
      if (data.date !== day) throw Error(t("edition.empty"));
      setArchive(data);
      setArchiveError("");
    }).catch(e => { if (live) setArchiveError(message(e)); });
    return () => { live = false; };
  }, [historical, day, rev]);
  const opportunities = home.opportunities.filter(
    (o) => !["dismissed", "archived"].includes(o.status || ""),
  );
  const openProfile = () => {
    displayProfile(true);
    expand(false);
    check(null);
  };
  function ask(s: Entry) {
    focusReading(false);
    dock(true);
    reference([...new Set([...quote, citation(s)])]);
  }
  function mark(s: Entry) {
    setMarks(
      marks.some((t) => idOf(t) === idOf(s))
        ? marks.filter((t) => idOf(t) !== idOf(s))
        : [summary(s), ...marks],
    );
  }
  function toggle(s: Entry) {
    const id = idOf(s);
    check(
      checked?.includes(id)
        ? checked.filter((k) => k !== id)
        : [...(checked || []), id],
    );
  }
  const actionTarget = useRef<HTMLElement | null>(null);
  const actionList = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (actions)
      actionList.current
        ?.querySelector("button")
        ?.focus({ preventScroll: true });
  }, [actions]);
  function showActions(s: Entry, e: React.MouseEvent) {
    const origin = e.currentTarget as HTMLElement;
    const anchor = origin.matches("button")
      ? origin
      : origin.querySelector<HTMLElement>(".result")!;
    actionTarget.current = anchor;
    const box = anchor.getBoundingClientRect();
    const byButton = e.type === "click" || (!e.clientX && !e.clientY);
    const x = byButton ? box.right - 192 : e.clientX;
    const y = byButton ? box.bottom + 4 : e.clientY;
    e.preventDefault();
    e.stopPropagation();
    menu(null);
    itemMenu({
      entry: s,
      x: Math.max(8, Math.min(x, innerWidth - 216)),
      y: Math.max(8, Math.min(y, innerHeight - 272)),
    });
  }
  useDismiss(!!actions, ".story-actions", () => itemMenu(null), actionTarget);
  useEffect(() => {
    if (!removed) return;
    const t = setTimeout(() => notice(null), 8500);
    return () => clearTimeout(t);
  }, [removed]);
  async function removeItems(entries: Entry[], isMarks: boolean, undo = false) {
    if (!entries.length || processing) return;
    processItems(true);
    try {
      if (isMarks) {
        const rest = marks.filter(
          (m) => !entries.some((t) => idOf(m) === idOf(t)),
        );
        setMarks(undo ? [...entries, ...rest] : rest);
      } else {
        await control("opportunities", {
          ids: entries.map((e) => String(e.id)),
          restore: undo,
        });
        refresh();
      }
      check(null);
      notice(undo ? null : { entries, marks: isMarks });
    } catch (e) {
      fail(message(e));
    } finally {
      processItems(false);
    }
  }
  function refresh(manual = false) {
    if (manual) spin(true);
    const request = ++homeRequest.current;
    api("mobile")
      .then((data) => {
        if (request !== homeRequest.current) return;
        setHome(data);
        status(true);
        fail("");
      })
      .catch((e) => {
        if (request !== homeRequest.current) return;
        fail(message(e));
        status(false);
        if (request === 1) {
          panel("hosts");
          showSettings(true);
        }
      })
      .finally(() => {
        if (manual) setTimeout(() => spin(false), 580);
      });
    tick((v) => v + 1);
  }
  function configure(quick = false) {
    panel("");
    isQuick(quick);
    showSettings(true);
    control("config")
      .then((c) => {
        config(c);
      })
      .catch((e) => {
        fail(message(e));
        if (!online) {
          panel("hosts");
          isQuick(false);
        }
      });
  }
  useEffect(() => {
    refresh();
    control("config")
      .then(config)
      .catch((e) => fail(message(e)));
    const onResize = () => size(window.innerWidth);
    const interval = setInterval(refresh, 60000);
    window.addEventListener("resize", onResize);
    return () => {
      clearInterval(interval);
      window.removeEventListener("resize", onResize);
    };
  }, []);
  function select(id: string) {
    preview.current = "";
    focusReading(false);
    displayProfile(false);
    check(null);
    activate(id);
    expand(false);
  }
  function visit(i: number) {
    if (i !== 0 && i !== 2) setArchiveDay("");
    go(i);
    select("");
    refresh();
  }
  function open(s: Entry, bg = false) {
    if (!tabs.some((t) => idOf(t) === idOf(s))) setTabs([...tabs, summary(s)]);
    if (!bg) select(idOf(s));
  }
  // J/K reuse the temporary reading tab, leaving explicitly opened articles intact.
  function advance(to?: Entry) {
    if (!to) return;
    const id = idOf(to);
    const rest = tabs.filter((t) => idOf(t) !== preview.current);
    const existing = rest.some((t) => idOf(t) === id);
    preview.current = existing ? "" : id;
    setTabs(existing ? rest : [...rest, summary(to)]);
    activate(id);
  }

  function close(id: string) {
    menu(null);
    const index = tabs.findIndex((t) => idOf(t) === id);
    if (index < 0) return;
    const rest = tabs.filter((t) => idOf(t) !== id);
    // Let the incoming title settle without moving the close hit target.
    const neighbor = strip.current?.children[index + 1];
    if (neighbor && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      neighbor.querySelector(".tab-title")?.animate(
        [
          { opacity: 0.55, translate: "6px 0" },
          { opacity: 1, translate: "none" },
        ],
        { duration: 140, easing: "ease-out" },
      );
    }
    setTabs(rest);
    if (id === preview.current) preview.current = "";
    if (tab === id) {
      activate(rest.length ? idOf(rest[Math.min(index, rest.length - 1)]) : "");
      if (!rest.length) focusReading(false);
    }
  }
  // Keep the active title and its close target together. Never scroll the page.
  useLayoutEffect(() => {
    const previous = previousTab.current;
    previousTab.current = focusMode ? "" : visibleTab;
    const row = strip.current;
    if (!row) return;
    const active = row.querySelector<HTMLElement>(".active");
    const updateEdges = () => {
      row.toggleAttribute("data-left", row.scrollLeft > 1);
      row.toggleAttribute(
        "data-right",
        row.scrollWidth - row.clientWidth - row.scrollLeft > 1,
      );
    };
    function reveal(smooth: boolean) {
      if (!row || !active || !row.clientWidth) return;
      const start = active.offsetLeft - row.scrollLeft;
      const end = start + active.offsetWidth - row.clientWidth;
      const delta = start < 16 ? start - 16 : end > -16 ? end + 16 : 0;
      // A quick reversal also cancels any unfinished scroll to the old tab.
      const animate =
        smooth &&
        delta &&
        Math.abs(delta) <= active.offsetWidth + 16 &&
        !matchMedia("(prefers-reduced-motion: reduce)").matches;
      row.scrollTo({
        left: row.scrollLeft + delta,
        behavior: animate ? "smooth" : "instant",
      });
    }
    if (focusTab.current) {
      active
        ?.querySelector<HTMLButtonElement>(".tab-title")
        ?.focus({ preventScroll: true });
      focusTab.current = false;
    }
    // Closing a background tab must not pull a manually scrolled strip back.
    if (previous !== visibleTab) reveal(!!previous);
    updateEdges();
    let width = row.clientWidth;
    const resizeObserver = new ResizeObserver(() => {
      if (row.clientWidth !== width) reveal(false);
      width = row.clientWidth;
      updateEdges();
    });
    resizeObserver.observe(row);
    row.addEventListener("scroll", updateEdges);
    return () => {
      resizeObserver.disconnect();
      row.removeEventListener("scroll", updateEdges);
    };
  }, [visibleTab, tabs.length, focusMode]);
  function switchTab(index: number) {
    const target = idOf(tabs[(index + tabs.length) % tabs.length]);
    focusTab.current =
      target !== visibleTab && !!document.activeElement?.matches(".tab-title");
    select(target);
  }
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (
        settings ||
        e.defaultPrevented ||
        document.querySelector("dialog[open]")
      )
        return;
      if (e.isComposing) return;
      if (e.key === "Escape") {
        if (about) displayProfile(false);
        else if (checked) check(null);
        else if (context) menu(null);
        else if (focusMode) focusReading(false);
        else if (full) expand(false);
        else select("");
        return;
      }
      if (
        current &&
        !about &&
        !full &&
        !actions &&
        !e.altKey &&
        !e.ctrlKey &&
        !e.metaKey &&
        !(e.target as Element)?.closest?.(
          "input,textarea,select,[contenteditable],.pickMenu,.studio",
        ) &&
        !typeOpen &&
        !context &&
        ["f", "j", "k"].includes(e.key)
      ) {
        e.preventDefault();
        if (!e.repeat) {
          if (e.key === "f") focusReading(!focusMode);
          else advance(e.key === "j" ? next : previous);
        }
        return;
      }
      if (!e.ctrlKey) return;
      if (e.key === "w" && about) {
        e.preventDefault();
        displayProfile(false);
        return;
      }
      if (e.key === "w" && tab) {
        e.preventDefault();
        close(tab);
      }
      if (e.key === "Tab" && tabs.length) {
        e.preventDefault();
        const index = tabs.findIndex((t) => idOf(t) === visibleTab);
        switchTab(e.shiftKey ? Math.max(index, 0) - 1 : index + 1);
      }
      if (e.key === "j") {
        e.preventDefault();
        if (focusMode) {
          focusReading(false);
          dock(true);
        } else dock(!right);
        expand(false);
      }
      if (e.key === "f") {
        e.preventDefault();
        visit(1);
        requestAnimationFrame(() =>
          document.querySelector<HTMLInputElement>("#query")?.focus(),
        );
      }
    }
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  });
  function divider(side: Side) {
    const left = side === "left",
      min = left ? 180 : 300,
      max = left ? panes.maxLeft : panes.maxRight;
    const bound = (w: number) => Math.max(min, Math.min(max, Math.round(w)));
    const reset = () => resize({ ...prefs, [side]: undefined });
    return (
      <div
        className="split"
        role="separator"
        tabIndex={0}
        aria-orientation="vertical"
        aria-label={left ? t("shell.navPane") : t("shell.assistantPane")}
        aria-valuemin={min}
        aria-valuemax={max}
        aria-valuenow={panes[side]}
        title={t("shell.resizeDividerTip")}
        onDoubleClick={reset}
        onKeyDown={(e) => {
          if (e.key === "Enter") reset();
          if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
          e.preventDefault();
          resize({
            ...prefs,
            [side]: bound(
              panes[side] + (left === (e.key === "ArrowRight") ? 16 : -16),
            ),
          });
        }}
        onPointerDown={(e) => {
          if (e.button !== 0 || !e.isPrimary) return;
          const start = e.clientX,
            initial = panes[side];
          const session = new AbortController();
          const options = { signal: session.signal };
          const position = (x: number) =>
            bound(initial + (x - start) * (left ? 1 : -1));
          const cancel = () => {
            session.abort();
            setDrag({});
          };
          e.currentTarget.setPointerCapture(e.pointerId);
          window.addEventListener(
            "pointermove",
            (ev) => {
              if (ev.pointerId === e.pointerId)
                setDrag({ [side]: position(ev.clientX) });
            },
            options,
          );
          window.addEventListener(
            "pointerup",
            (ev) => {
              if (ev.pointerId !== e.pointerId) return;
              const end = position(ev.clientX);
              if (initial !== end) resize({ ...prefs, [side]: end });
              cancel();
            },
            options,
          );
          window.addEventListener("pointercancel", cancel, options);
          window.addEventListener("blur", cancel, options);
        }}
      />
    );
  }
  function rows(
    entries: Entry[],
    variant?: "dossier" | "wire" | "compact" | "lead",
  ) {
    return entries.length ? (
      entries.map((s, idx) => (
        <div
          key={idOf(s)}
          className={
            "storyRow " +
            (variant ? variant + " " : "") +
            (checked?.includes(idOf(s)) ? "chosen" : "")
          }
          onContextMenu={(e) => showActions(s, e)}
        >
          {checked && (
            <input
              aria-label={t("story.selectItem", { title: title(s) })}
              type="checkbox"
              checked={checked.includes(idOf(s))}
              onChange={() => toggle(s)}
            />
          )}
          <button
            className="result"
            onKeyDown={(e) => {
              if (e.key === "ContextMenu" || (e.key === "F10" && e.shiftKey)) {
                e.preventDefault();
                e.currentTarget.dispatchEvent(
                  new MouseEvent("contextmenu", {
                    bubbles: true,
                    cancelable: true,
                  }),
                );
              }
            }}
            onClick={(e) =>
              checked ? toggle(s) : open(s, e.ctrlKey || e.metaKey)
            }
            onAuxClick={(e) => {
              if (e.button === 1) open(s, true);
            }}
          >
            <div className="story-body">
              {variant === "dossier" && entries.length > 1 && (
                <span className="dossier-num">
                  {String(idx + 1).padStart(2, "0")}
                </span>
              )}
              {variant !== "wire" && (
                <div className="kicker">
                  {marks.some((m) => idOf(m) === idOf(s)) && page !== 3 && (
                    <Bookmark
                      className="saved-icon"
                      aria-label={t("story.saved")}
                      fill="currentColor"
                    />
                  )}
                  {s.thesis ? (
                    <b>{s.category || t("story.defaultOpportunity")}</b>
                  ) : (
                    <b>
                      {s.source_name ||
                        s.sources?.[0]?.name ||
                        s.category ||
                        t("story.defaultFeatured")}
                    </b>
                  )}
                  {(s.published_at || s.updated_at) && (
                    <span>{timestamp(s, locale)}</span>
                  )}
                  {s.selected && <em>{t("story.badgeFeatured")}</em>}
                  {["high", "urgent"].includes(s.priority || "") && (
                    <em className={s.priority === "urgent" ? "urgent" : ""}>
                      {s.priority === "urgent"
                        ? t("story.badgeUrgent")
                        : t("story.badgeImportant")}
                    </em>
                  )}
                </div>
              )}
              <strong>{title(s)}</strong>
              {variant !== "compact" &&
                !(
                  variant === "lead" &&
                  home.brief &&
                  home.stories.length === 1
                ) &&
                (s.why || s.thesis || s.selected_why || (variant === "wire" && s.summary)) && (
                  <p className={variant === "wire" ? "wire-summary" : undefined}>
                    {s.why || s.thesis || s.selected_why || s.summary}
                  </p>
                )}
              {variant === "wire" && (
                <div className="wire-meta">
                  {marks.some((m) => idOf(m) === idOf(s)) && page !== 3 && (
                    <Bookmark
                      className="saved-icon"
                      aria-label={t("story.saved")}
                      fill="currentColor"
                    />
                  )}
                  {["high", "urgent"].includes(s.priority || "") && (
                    <span
                      className={
                        "wire-badge " +
                        (s.priority === "urgent" ? "urgent" : "high")
                      }
                    >
                      {s.priority === "urgent"
                        ? t("story.badgeUrgent")
                        : t("story.badgeImportant")}
                    </span>
                  )}
                  <span className="wire-source">
                    {s.source_name ||
                      s.sources?.[0]?.name ||
                      s.category ||
                      t("story.defaultFeatured")}
                  </span>
                  {(s.published_at || s.updated_at) && (
                    <time
                      className="wire-meta-time"
                      title={when(s.published_at || s.updated_at, locale)}
                    >
                      · {timestamp(s, locale)}
                    </time>
                  )}
                  {s.selected && (
                    <span className="wire-featured">
                      {t("story.badgeFeatured")}
                    </span>
                  )}
                </div>
              )}
              {variant === "dossier" && (s.counter || s.verify) && (
                <div className="dossier-meta">
                  {s.counter && <span>{t("story.counterpoint")}</span>}
                  {s.verify && <span>{t("story.verification")}</span>}
                </div>
              )}
            </div>
          </button>
          {!checked && (
            <button
              title={t("story.moreActions")}
              aria-label={t("story.moreActionsFor", { title: title(s) })}
              className="moreStory"
              onClick={(e) => showActions(s, e)}
            >
              <Ellipsis />
            </button>
          )}
        </div>
      ))
    ) : (
      <div className="empty">
        {page === 3 && <Bookmark />}
        {
          [
            t("empty.frontPage"),
            t("empty.newsWire"),
            historical ? t("edition.noOpportunities") : t("empty.opportunities"),
            t("empty.saved"),
          ][page]
        }
        {(page === 3 || page === 2) && (
          <button onClick={() => visit(1)}>
            {t("empty.browseNews")}
            <ChevronRight />
          </button>
        )}
      </div>
    );
  }
  function listToggle(
    items: Entry[],
    set: (items: Entry[]) => void,
    s: Entry,
    label: string,
    Icon: typeof Bookmark,
  ) {
    const has = items.some((tItem) => idOf(tItem) === idOf(s));
    return (
      <button
        title={has ? t("reader.unsave") : label}
        aria-pressed={has}
        className={has ? "active" : ""}
        onClick={() =>
          set(
            has
              ? items.filter((tItem) => idOf(tItem) !== idOf(s))
              : [summary(s), ...items],
          )
        }
      >
        <Icon />
      </button>
    );
  }
  const frontDate = home.date
    ? isEn
      ? new Date(home.date + "T12:00:00").toLocaleDateString("en-US", {
          weekday: "long",
          year: "numeric",
          month: "long",
          day: "numeric",
        })
      : new Date(home.date + "T12:00:00")
          .toLocaleDateString("zh-CN", {
            year: "numeric",
            month: "long",
            day: "numeric",
            weekday: "long",
          })
          .replace(/日(?=星期)/, "日 · ")
    : "";
  // Keep published stories distinct from the uncurated wire, even on a quiet day.
  const focused = focusMode && current && !about && !full;
  const counts = [
    home.stories.length,
    null,
    opportunities.length,
    marks.length,
  ];
  const activeSection = about || full ? -1 : page;
  const lead = home.stories[0];
  const related = home.stories.slice(1);
  const sequence =
    page === 0
      ? [...home.stories, ...opportunities.slice(0, 3)]
      : page === 1
        ? newsList
        : page === 2
          ? opportunities
          : page === 3
            ? marks
            : [];
  const position = sequence.findIndex((t) => idOf(t) === tab);
  const previous = sequence[position - 1],
    next = position >= 0 ? sequence[position + 1] : undefined;

  return (
    <div
      className={
        "app broadsheet-app " +
        (focused ? "focused " : "") +
        (styleMode === "night" ? "night " : styleMode === "sand" ? "sand " : "") +
        (Object.keys(drag).length ? "resizing" : "")
      }
      data-face={reading.face}
      style={
        {
          "--text-size": reading.size + "px",
          "--line-height": reading.line,
          "--measure": reading.width + "px",
        } as React.CSSProperties
      }
      onClick={(e) => {
        menu(null);
        const a = (e.target as Element).closest("a");
        if (a) {
          e.preventDefault();
          void window.radar.open(a.href);
        }
      }}
    >
      <div className="work">
        {/* Frameless top edition utility strip — concept-inspired right utility cluster */}
        <header className="edition-bar">
          <div className="edition-bar-inner">
            <div className="edition-bar-left">
              {editionPage && today && !about && !full ? (
                <div className="edition-picker">
                  <button title={t("stats.prevDay")} disabled={day <= "2025-01-01"}
                    onClick={() => chooseDay(offsetDay(day, -1))}><ChevronLeft /></button>
                  <Calendar value={day} max={today} change={chooseDay} display={frontDate} />
                  <button title={t("stats.nextDay")} disabled={!historical}
                    onClick={() => chooseDay(offsetDay(day, 1))}><ChevronRight /></button>
                  {historical && <button className="today" onClick={() => chooseDay(today)}>{t("calendar.today")}</button>}
                </div>
              ) : <span className="dateline">{frontDate || t("shell.datelineFallback")}</span>}
            </div>
            <span className="grow" />
            <div className="edition-bar-right">
              {updateInfo?.status === "update-available" &&
                updateInfo.latestVersion && (
                  <button
                    title={t("shell.updateTooltip", {
                      version: updateInfo.latestVersion,
                    })}
                    className="util-link update-pill"
                    onClick={() => setShowUpdateModal(true)}
                  >
                    <ArrowUpCircle />
                    <span>
                      {t("shell.updatePill", {
                        version: updateInfo.latestVersion,
                      })}
                    </span>
                  </button>
                )}
              <button
                title={t("shell.hostTooltip")}
                className="util-link host-pill"
                onClick={() => {
                  panel("hosts");
                  isQuick(false);
                  showSettings(true);
                }}
              >
                <i className={online ? "ok" : ""} />
                <span>
                  {!host || host.id === "local"
                    ? t("common.localHost")
                    : host.name}
                  {!online && t("shell.hostOfflineSuffix")}
                </span>
              </button>
              <button
                title={t("shell.refresh")}
                aria-label={t("shell.refresh")}
                disabled={spinning}
                aria-busy={spinning}
                className={"util-icon " + (spinning ? "spinning" : "")}
                onClick={() => refresh(true)}
              >
                <RefreshCw />
              </button>
              <span className="sep" aria-hidden="true" />
              <div className="reading-menu">
                <button
                  title={t("shell.typography")}
                  ref={typeButton}
                  aria-label={t("shell.typography")}
                  className="util-link"
                  aria-expanded={typeOpen}
                  onClick={() => showType(!typeOpen)}
                >
                  <span className="aa-glyph">Aa</span>
                </button>
                {typeOpen && (
                  <div className="typo-popover">
                    <Appearance reading={reading} change={change} />
                  </div>
                )}
              </div>
              <button
                title={t("shell.chatSidebarShortcut")}
                aria-label={t("shell.chatSidebar")}
                aria-pressed={right && !focused}
                className={"util-icon " + (right && !focused ? "active" : "")}
                onClick={() => {
                  if (focusMode) {
                    focusReading(false);
                    dock(true);
                  } else dock(!right);
                  expand(false);
                }}
              >
                <MessageCircle />
              </button>
              <button
                title={t("shell.settings")}
                aria-label={t("shell.settings")}
                className="util-icon"
                onClick={() => configure()}
              >
                <SettingsIcon />
              </button>
            </div>
          </div>
          <div className="win-controls">
            <button
              title={t("shell.minimize")}
              aria-label={t("shell.minimize")}
              onClick={() => void window.radar.win("minimize")}
            >
              <Minus />
            </button>
            <button
              title={t("shell.maximizeRestore")}
              aria-label={t("shell.maximize")}
              onClick={() => void window.radar.win("maximize")}
            >
              <Square />
            </button>
            <button
              className="win-close"
              title={t("common.close")}
              aria-label={t("common.close")}
              onClick={() => void window.radar.win("close")}
            >
              <X />
            </button>
          </div>
        </header>

        <div className="masthead-shell">
          <nav className="section-nav" aria-label={t("shell.primaryNav")}>
            <div className="wordmark-inline">
              <button title={t("shell.editMeTooltip")} onClick={openProfile}>
                <img src="./swift.svg" alt={t("shell.aboutMe")} />
              </button>
              <button
                onClick={() => { setArchiveDay(""); visit(0); }}
                title={t("shell.backToFrontPage")}
              >
                <img className="rovin-type" src="./rovin.svg" alt="Rovin" />
              </button>
            </div>
            <div className="section-links">
              {counts.map((count, i) => (
                <button
                  key={i}
                  className={activeSection === i ? "active" : ""}
                  aria-current={activeSection === i ? "page" : undefined}
                  onClick={() => visit(i)}
                >
                  {nav[i]}
                  {!!count && (
                    <span
                      className="nav-count"
                      title={formatNumber(count)}
                      aria-label={t("shell.navCountAria", { count })}
                    >
                      {count > 999 ? "999+" : count}
                    </span>
                  )}
                </button>
              ))}
              <button
                title={t("shell.aboutMeWithFile")}
                aria-label={t("shell.aboutMe")}
                aria-current={about ? "page" : undefined}
                className={"nav-icon " + (about ? "active" : "")}
                onClick={openProfile}
              >
                <UserRound />
              </button>
              <button
                title={t("nav.stats")}
                aria-label={t("nav.stats")}
                aria-current={activeSection === 4 ? "page" : undefined}
                className={"nav-icon " + (activeSection === 4 ? "active" : "")}
                onClick={() => visit(4)}
              >
                <ChartNoAxesColumn />
              </button>
            </div>
          </nav>
        </div>

        {/* Quiet Editorial Reading Ribbon (only when articles are open) */}
        {tabs.length > 0 && (
          <div className="reading-ribbon">
            <div className="reading-ribbon-inner">
              {current && !about && !full && (
                <button className="ribbon-back" onClick={() => select("")}>
                  <ChevronLeft />
                  {t("ribbon.backTo", { section: nav[page] })}
                </button>
              )}

              <div
                className="ribbon-strip"
                ref={strip}
                role="group"
                aria-label={t("ribbon.openArticles")}
                onWheel={(e) => {
                  if (e.deltaX || e.ctrlKey || e.shiftKey) return;
                  const row = e.currentTarget;
                  row.scrollLeft +=
                    e.deltaY *
                    (e.deltaMode === 1
                      ? 32
                      : e.deltaMode === 2
                        ? row.clientWidth
                        : 1);
                }}
              >
                {tabs.map((tabEntry, index) => {
                  const id = idOf(tabEntry);
                  return (
                    <div
                      key={id}
                      className={
                        "ribbon-item " + (id === visibleTab ? "active" : "")
                      }
                      title={tabTitle(tabEntry)}
                      onClick={(e) => {
                        if (id === visibleTab)
                          e.currentTarget.scrollIntoView({
                            block: "nearest",
                            inline: "nearest",
                          });
                        select(id);
                      }}
                      onMouseDown={(e) => {
                        if (e.button === 1) e.preventDefault();
                      }}
                      onAuxClick={(e) => {
                        if (e.button === 1) close(id);
                      }}
                      onContextMenu={(e) => {
                        e.preventDefault();
                        menu({
                          id,
                          x: Math.min(e.clientX, width - 170),
                          y: e.clientY,
                        });
                      }}
                    >
                      <button
                        className="tab-title"
                        aria-current={id === visibleTab ? "page" : undefined}
                        onKeyDown={(e) => {
                          if (e.altKey || e.ctrlKey || e.metaKey) return;
                          if (e.key === "Delete") {
                            e.preventDefault();
                            const target = e.currentTarget.parentElement!;
                            const next =
                              target.nextElementSibling ||
                              target.previousElementSibling;
                            next
                              ?.querySelector<HTMLButtonElement>(".tab-title")
                              ?.focus();
                            close(id);
                            return;
                          }
                          const destinations: Record<string, number> = {
                            ArrowLeft: index - 1,
                            ArrowRight: index + 1,
                            Home: 0,
                            End: tabs.length - 1,
                          };
                          const to = destinations[e.key];
                          if (to === undefined) return;
                          e.preventDefault();
                          switchTab(to);
                        }}
                      >
                        {tabTitle(tabEntry)}
                      </button>
                      <button
                        className="icon-btn"
                        title={t("common.close")}
                        aria-label={t("ribbon.closeArticle", {
                          title: tabTitle(tabEntry),
                        })}
                        onClick={(e) => {
                          e.stopPropagation();
                          close(id);
                        }}
                      >
                        <X />
                      </button>
                    </div>
                  );
                })}
              </div>
            </div>
          </div>
        )}

        {err && (
          <div className="error" role="alert">
            {err}{" "}
            <button onClick={() => refresh(true)} disabled={spinning}>
              {t("common.retry")}
            </button>
          </div>
        )}
        <div className="panes">
          <main hidden={full}>
            <section
              className={"column edition page" + page}
              hidden={!!current || about}
            >
              {page !== 0 && page !== 4 && (
                <header className="mast">
                  <h2>{nav[page]}</h2>
                  <span className="grow" />
                  {(page === 2 || page === 3) &&
                    (page === 3 ? marks : opportunities).length > 0 && (
                      <button
                        title={t("batch.manage")}
                        className={checked ? "active" : ""}
                        onClick={() => check(checked ? null : [])}
                      >
                        <ListChecks />
                        {checked ? t("common.cancel") : t("batch.manage")}
                      </button>
                    )}
                </header>
              )}
              {checked && (page === 2 || page === 3) && (
                <div className="multi">
                  <span>
                    {t("batch.selectedCount", { count: checked.length })}
                  </span>
                  <button
                    onClick={() =>
                      check(
                        checked.length ===
                          (page === 3 ? marks : opportunities).length
                          ? []
                          : (page === 3 ? marks : opportunities).map(idOf),
                      )
                    }
                  >
                    {t("batch.toggleAll")}
                  </button>
                  <span className="grow" />
                  <button
                    disabled={!checked.length || processing}
                    className="danger"
                    onClick={() =>
                      removeItems(
                        (page === 3 ? marks : opportunities).filter((e) =>
                          checked.includes(idOf(e)),
                        ),
                        page === 3,
                      )
                    }
                  >
                    <Trash2 />
                    {page === 3
                      ? t("batch.unsave")
                      : t("batch.deleteOpportunities")}
                  </button>
                </div>
              )}
              {page === 4 ? (
                <Stats current={todayHome.stats} today={today} rev={rev} />
              ) : page === 1 ? (
                <News rows={rows} rev={rev} setNewsList={setNewsList} />
              ) : (
                <div key={page + ":" + day} className="scroll">
                  {historical && archive?.date !== day ? (
                    <div className="empty">
                      {archiveError || t("common.loading")}
                      {archiveError && <button onClick={() => refresh(true)}>{t("common.retry")}</button>}
                    </div>
                  ) : page === 0 ? (
                    !home.brief?.trim() &&
                    !home.stories.length &&
                    !opportunities.length ? (
                      <div className="empty broadsheet-empty">
                        {historical ? t("edition.empty") : t("front.emptyBroadsheet")}
                      </div>
                    ) : (
                      <div className="broadsheet solo">
                        <div className="front-main">
                          {lead && (
                            <div className="lead">{rows([lead], "lead")}</div>
                          )}
                          {home.brief?.trim() && (
                            <section
                              className={
                                "editor-note" +
                                (home.stories.length === 1 ? " standfirst" : "") +
                                (isMultiBlockBrief(home.brief) ? " multi" : "")
                              }
                            >
                              <h2>
                                {!historical
                                  ? t("front.dailyBrief")
                                  : day === yesterday
                                    ? t("edition.yesterdayBrief")
                                    : t("edition.brief")}
                              </h2>
                              <Markdown text={home.brief} />
                            </section>
                          )}
                          {related.length > 0 && (
                            <div className="secondary">{rows(related)}</div>
                          )}
                          {opportunities.length > 0 && (
                            <section className="front-section front-opps">
                              <button onClick={() => visit(2)}>
                                {t("front.opportunityWatch")} <ArrowUpRight />
                              </button>
                              {rows(opportunities.slice(0, 3))}
                            </section>
                          )}
                        </div>
                      </div>
                    )
                  ) : (
                    <article
                      className={
                        page === 2
                          ? "dossier-wrap"
                          : page === 3
                            ? "saved-wrap"
                            : ""
                      }
                    >
                      {page === 2 && (
                        <div
                          className={
                            "dossier-grid " +
                            (opportunities.length === 1 ? "single" : "")
                          }
                        >
                          {rows(opportunities, "dossier")}
                        </div>
                      )}
                      {page === 3 && rows(marks)}
                    </article>
                  )}
                </div>
              )}
            </section>
            <Profile active={about} close={() => displayProfile(false)} />
            {tabs.map((tabEntry) => (
              <Reader
                key={idOf(tabEntry) + "." + (cfg.contentLanguage || "")}
                entry={tabEntry}
                publishTitle={setReaderTitles}
                active={!about && tab === idOf(tabEntry)}
                jump={advance}
                adjacent={tab === idOf(tabEntry) ? { previous, next } : {}}
                focused={!!focused}
                back={() => select("")}
                tools={
                  <>
                    <button
                      title={
                        focused
                          ? t("reader.exitFocus")
                          : t("reader.enterFocus")
                      }
                      onClick={() => focusReading(!focused)}
                    >
                      {focused ? <Minimize2 /> : <Maximize2 />}
                    </button>
                    {listToggle(
                      marks,
                      setMarks,
                      tabEntry,
                      t("reader.save"),
                      Bookmark,
                    )}
                    <button
                      title={t("reader.askRovin")}
                      className="ask-subtle"
                      onClick={() => ask(tabEntry)}
                    >
                      <MessageSquarePlus />
                    </button>
                  </>
                }
              />
            ))}
          </main>
          {!focused && !full && right && divider("right")}
          <div
            hidden={!right || !!focused}
            style={{ width: full ? "100%" : panes.right }}
            className="chatwrap"
          >
            <StudioPanel
              profile={openProfile}
              visible={right && !focused}
              readingTitle={
                current && !about && !full ? tabTitle(current) : undefined
              }
              citeCurrent={() => {
                if (current) ask(current);
              }}
              cfg={cfg}
              quote={quote}
              restoreQuotes={reference}
              count={tabs.length}
              hasUnquoted={tabs.some(
                (tabEntry) => !quote.includes(citation(tabEntry)),
              )}
              all={() =>
                reference([...new Set([...quote, ...tabs.map(citation)])])
              }
              clear={(q) => reference(q ? quote.filter((v) => v !== q) : [])}
              settings={() => configure(true)}
              expand={() => expand(!full)}
              close={() => {
                dock(false);
                expand(false);
              }}
              full={full}
              updated={refresh}
            />
          </div>
        </div>
      </div>
      {removed && (
        <div className="undoToast" role="status">
          {removed.marks
            ? t("toast.unsaved", { count: removed.entries.length })
            : t("toast.deletedOpportunities", {
                count: removed.entries.length,
              })}
          <button
            disabled={processing}
            onClick={() => removeItems(removed.entries, removed.marks, true)}
          >
            <Undo2 />
            {t("common.undo")}
          </button>
        </div>
      )}
      {actions && (
        <div
          className="popover story-actions"
          ref={actionList}
          aria-label={t("storyActions.label")}
          role="group"
          onKeyDown={(e) => {
            if (!["ArrowUp", "ArrowDown"].includes(e.key)) return;
            e.preventDefault();
            const buttons = Array.from(
              e.currentTarget.querySelectorAll("button"),
            );
            const i = buttons.indexOf(
              document.activeElement as HTMLButtonElement,
            );
            buttons[
              (i + (e.key === "ArrowDown" ? 1 : -1) + buttons.length) %
                buttons.length
            ]?.focus();
          }}
          style={{ left: actions.x, top: actions.y }}
          onClick={() => itemMenu(null)}
        >
          <button onClick={() => open(actions.entry)}>
            <BookOpen />
            {t("storyActions.open")}
          </button>
          <button onClick={() => ask(actions.entry)}>
            <MessageSquarePlus />
            {t("storyActions.ask")}
          </button>
          <button
            onClick={() =>
              page === 3
                ? removeItems([actions.entry], true)
                : mark(actions.entry)
            }
          >
            <Bookmark />
            {marks.some((m) => idOf(m) === idOf(actions.entry))
              ? t("storyActions.unsave")
              : t("storyActions.save")}
          </button>
          {actions.entry.url && (
            <button onClick={() => window.radar.open(actions.entry.url!)}>
              <ExternalLink />
              {t("storyActions.openOriginal")}
            </button>
          )}
          {(page === 2 || page === 3) && (
            <button onClick={() => toggle(actions.entry)}>
              <ListChecks />
              {t("storyActions.multiSelect")}
            </button>
          )}
          {page !== 3 && actions.entry.thesis && (
            <button
              className="danger"
              onClick={() => removeItems([actions.entry], false)}
            >
              <Trash2 />
              {t("storyActions.deleteOpportunity")}
            </button>
          )}
        </div>
      )}
      {context && (
        <div
          className="popover context"
          style={{ left: context.x, top: context.y }}
        >
          <button onClick={() => close(context.id)}>
            {t("ribbon.closeTab")}
          </button>
          <button
            disabled={tabs.length === 1}
            onClick={() => {
              menu(null);
              preview.current = "";
              setTabs(tabs.filter((tabEntry) => idOf(tabEntry) === context.id));
              if (tab) activate(context.id);
            }}
          >
            {t("ribbon.closeOtherTabs")}
          </button>
          <button
            onClick={() => {
              menu(null);
              preview.current = "";
              setTabs([]);
              activate("");
              focusReading(false);
            }}
          >
            {t("ribbon.closeAllTabs")}
          </button>
        </div>
      )}

      {settings && (
        <Settings
          hosts={hosts}
          updateHosts={updateHosts}
          online={online}
          openHosts={personal === "hosts"}
          quick={quick}
          reading={reading}
          change={change}
          styleMode={styleMode}
          theme={theme}
          updateInfo={updateInfo}
          checkingUpdate={checkingUpdate}
          onCheckUpdate={() => void checkUpdate(true)}
          onOpenUpdateModal={() => {
            showSettings(false);
            setShowUpdateModal(true);
          }}
          onIgnoreUpdate={(v) => void ignoreUpdate(v)}
          onOpenRelease={openRelease}
          initial={cfg}
          close={() => showSettings(false)}
          languageChanged={(c) => {
            config(c);
            refresh();
          }}
          saved={(c) => {
            config(c);
            showSettings(false);
          }}
        />
      )}
      {showUpdateModal && updateInfo?.latestVersion && (
        <UpdateModal
          info={updateInfo}
          onOpenRelease={openRelease}
          onIgnore={(v) => void ignoreUpdate(v)}
          close={() => setShowUpdateModal(false)}
        />
      )}
    </div>
  );
}

const NEWS_PAGE_SIZE = 30;

function News({
  setNewsList,
  rows,
  rev,
}: {
  setNewsList: (items: Entry[]) => void;
  rows: (
    e: Entry[],
    variant?: "dossier" | "wire" | "compact" | "lead",
  ) => React.ReactNode;
  rev: number;
}) {
  const { t, formatNumber } = useI18n();
  const [scope, set] = useState("keep"),
    [q, query] = useState(""),
    [filters, show] = useState(false);
  const [source, from] = useState(""),
    [date, day] = useState(""),
    [priority, level] = useState("");
  const [offset, more] = useState(0);
  const [data, update] = useState<{
    items: Entry[];
    total: number;
    sources: { id: string; name: string }[];
  }>({ items: [], total: 0, sources: [] });
  const [error, fail] = useState("");
  const [attempt, retry] = useState(0);
  const search = JSON.stringify([scope, q, source, date, priority, offset]);
  const [resolved, resolve] = useState("");
  const pending = search !== resolved;
  const needs = scope === "all" && !q.trim() && !date && !priority && !source;
  useEffect(() => {
    let live = true;
    const timer = setTimeout(async () => {
      if (needs) return;
      try {
        const params = new URLSearchParams({
          scope,
          q: q.trim(),
          source,
          date,
          priority,
          offset: String(offset),
          limit: String(NEWS_PAGE_SIZE),
        });
        const result = await api("news?" + params);
        if (live) {
          const total = Math.max(0, Number(result.total) || 0);
          if (offset > 0 && offset >= total) {
            more(Math.max(0, Math.floor((total - 1) / NEWS_PAGE_SIZE) * NEWS_PAGE_SIZE));
            return;
          }
          const items = Array.isArray(result.items)
            ? result.items.slice(0, NEWS_PAGE_SIZE)
            : [];
          update({
            items,
            total,
            sources: Array.isArray(result.sources) ? result.sources : [],
          });
          setNewsList(items);
          fail("");
        }
      } catch (e) {
        if (live) {
          fail(message(e));
          setNewsList([]);
        }
      } finally {
        if (live) resolve(search);
      }
    }, 175);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [scope, q, source, date, priority, offset, rev, attempt]);
  const totalPages = Math.max(1, Math.ceil(data.total / NEWS_PAGE_SIZE));
  const currentPage = Math.min(totalPages, Math.floor(offset / NEWS_PAGE_SIZE) + 1);
  return (
    <>
      <div className={"filters " + (filters ? "expanded" : "")}>
        <div className="actions">
          <div className="scopes">
            {[
              { id: "keep", label: t("news.scopeScreened") },
              { id: "selected", label: t("news.scopeFeatured") },
              { id: "all", label: t("news.scopeAll") },
            ].map((item) => (
              <button
                key={item.id}
                className={scope === item.id ? "active" : ""}
                onClick={() => {
                  set(item.id);
                  more(0);
                }}
              >
                {item.label}
              </button>
            ))}
          </div>
          <div className="field">
            <Search />
            <input
              type="search"
              id="query"
              spellCheck={false}
              placeholder={t("news.searchPlaceholder")}
              value={q}
              onChange={(e) => {
                query(e.target.value);
                more(0);
              }}
            />
          </div>
          <button
            title={t("news.filter")}
            aria-expanded={filters}
            className={filters || date || source || priority ? "active" : ""}
            onClick={() => show(!filters)}
          >
            <SlidersHorizontal />
            {[source, date, priority].filter(Boolean).length || null}
          </button>
        </div>
        {filters && (
          <div className="actions refinements">
            <Choice
              label={t("news.sourceLabel")}
              searchable
              value={source}
              options={[
                { id: "", name: t("news.allSources") },
                ...data.sources,
              ]}
              change={(v) => {
                from(v);
                more(0);
              }}
            />
            <Calendar
              value={date}
              clear
              change={(v) => {
                day(v);
                more(0);
              }}
            />
            <Choice
              label={t("news.priorityLabel")}
              value={priority}
              options={[
                { id: "", name: t("news.allPriorities") },
                { id: "urgent", name: t("news.priorityUrgent") },
                { id: "high", name: t("news.priorityHigh") },
                { id: "normal", name: t("news.priorityNormal") },
              ]}
              change={(v) => {
                level(v);
                more(0);
              }}
            />
            <button
              onClick={() => {
                from("");
                day("");
                level("");
                query("");
                more(0);
              }}
            >
              {t("common.reset")}
            </button>
          </div>
        )}
      </div>
      <div
        key={[offset, scope, date, source, priority, q].join()}
        className="scroll"
      >
        <article className="wire-article">
          {needs ? (
            t("news.archivePrompt")
          ) : pending ? (
            <small role="status">{t("news.loading")}</small>
          ) : error ? (
            <div className="error" role="alert">
              {error}{" "}
              <button
                onClick={() => {
                  resolve("");
                  retry((n) => n + 1);
                }}
              >
                {t("common.retry")}
              </button>
            </div>
          ) : (
            rows(data.items, "wire")
          )}
        </article>
      </div>
      {!needs && !pending && !error && (
        <footer>
          <small>{t("news.totalCount", { total: formatNumber(data.total) })}</small>
          <span className="grow" />
          <button
            disabled={!offset}
            onClick={() => more(Math.max(0, offset - NEWS_PAGE_SIZE))}
          >
            {t("common.prevPage")}
          </button>
          {totalPages > 1 && (
            <small>
              {t("news.pageInfo", { page: currentPage, pages: totalPages })}
            </small>
          )}
          <button
            disabled={offset + NEWS_PAGE_SIZE >= data.total}
            onClick={() => more(offset + NEWS_PAGE_SIZE)}
          >
            {t("common.nextPage")}
          </button>
        </footer>
      )}
    </>
  );
}

function Reader({
  jump,
  adjacent,
  entry,
  publishTitle,
  active,
  back,
  focused,
  tools,
}: {
  jump: (to?: Entry) => void;
  adjacent: { previous?: Entry; next?: Entry };
  entry: Entry;
  publishTitle: React.Dispatch<React.SetStateAction<Record<string, string>>>;
  active: boolean;
  focused: boolean;
  back: () => void;
  tools: React.ReactNode;
}) {
  const { t, locale } = useI18n();
  const [s, set] = useState(entry),
    [error, fail] = useState(""),
    [busy, wait] = useState(false),
    [choice, chooseMode] = useState<ReadingMode>();
  const mode = choice ?? readingMode(s, locale);
  const selectedBody = translation(s, mode);
  const selectedTitle = headline(s, mode);
  const tabKey = idOf(entry);
  useEffect(() => {
    publishTitle((prev) => ({ ...prev, [tabKey]: selectedTitle }));
    return () => publishTitle((prev) => {
      const next = { ...prev };
      delete next[tabKey];
      return next;
    });
  }, [publishTitle, tabKey, selectedTitle]);
  const loaded = useRef(false);
  const also = (s.sources || []).filter((src) => src.url && src.url !== s.url);
  const copy = selectedBody || s.content || s.summary || "";
  const [copied, feedback] = useState<"" | "ok" | "fail">("");
  async function copyStory() {
    const fields = [
      selectedTitle,
      s.source_name,
      s.selected_why || s.why,
      s.thesis || copy,
      s.counter && t("reader.counterpoint") + "\n" + s.counter,
      s.verify && t("reader.howToVerify") + "\n" + s.verify,
      s.url,
      ...also.map((a) => [a.title || a.name, a.url].join("\n")),
    ];
    try {
      await window.radar.copy(fields.filter(Boolean).join("\n\n"));
      feedback("ok");
    } catch {
      feedback("fail");
    }
    setTimeout(() => feedback(""), 1700);
  }
  const credit =
    /^(?:photograph|photo|image credit|图片来源)[:：]/i.test(copy) &&
    copy.length < 160;
  const scroll = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (
      active &&
      !document.activeElement?.matches(
        ".ribbon-item.active .tab-title:focus-visible",
      )
    )
      scroll.current?.focus({ preventScroll: true });
  }, [active]);
  async function read(action = "", translated?: ReadingMode) {
    wait(true);
    fail("");
    try {
      const data = await api(
        "news/" + s.id + (action ? "/" + action : ""),
        action ? {} : undefined,
      );
      set({ ...entry, ...data, summary: data.summary || entry.summary });
      loaded.current = true;
      if (translated) chooseMode(translated);
      else if (action === "fetch-body" && choice && !translation(data, choice)) chooseMode("original");
    } catch (e) {
      fail(message(e));
    } finally {
      wait(false);
    }
  }
  useEffect(() => {
    if (active && !s.thesis && !loaded.current) void read();
  }, [active]);
  const copyFeedbackText =
    copied === "ok"
      ? t("common.copied")
      : copied === "fail"
        ? t("common.copyFailed")
        : "";
  return (
    <section className="column reader" hidden={!active}>
      <header className="reader-bar">
        {focused && (
          <button className="reader-back" onClick={back}>
            <ChevronLeft />
            {t("common.back")}
          </button>
        )}
        <span className="reader-source" title={s.source_name}>
          {s.thesis
            ? s.category || t("story.defaultOpportunity")
            : s.source_name || s.category}
        </span>
        <time title={when(s.published_at || s.updated_at, locale)}>
          {timestamp(s, locale)}
        </time>
        <span className="grow" />
        <button
          className="copy-story"
          title={t("reader.copyTooltip")}
          disabled={busy}
          onClick={copyStory}
        >
          {copied === "ok" ? <Check /> : <Copy />}
          {copyFeedbackText && <small role="status">{copyFeedbackText}</small>}
        </button>
        {!s.thesis && (
          <Choice
            label={t("reader.language")}
            heading
            disabled={busy}
            icon={<Languages />}
            note={t("reader.translationNote")}
            options={[
              { id: "original", name: t("reader.original") },
              ...contentLanguages.filter((language) => s.content_language || language === "zh").map((language) => ({
                id: language,
                name: translation(s, language)
                  ? t(language === "zh" ? "settings.content.zh" : "settings.content.en")
                  : t(language === "zh" ? "reader.translate.zh" : "reader.translate.en"),
              })),
            ]}
            value={selectedBody ? mode : "original"}
            change={(language) => {
              if (language === "original") return chooseMode("original");
              if (language !== "en" && language !== "zh") return;
              if (translation(s, language)) chooseMode(language);
              else void read(translationRoute(s, language), language);
            }}
          />
        )}
        {tools}
        {(adjacent.next || adjacent.previous) && (
          <div className="page-turn">
            <button
              title={t("reader.prevStory")}
              disabled={!adjacent.previous}
              onClick={() => jump(adjacent.previous)}
            >
              <ChevronLeft />
            </button>
            <button
              title={t("reader.nextStory")}
              disabled={!adjacent.next}
              onClick={() => jump(adjacent.next)}
            >
              <ChevronRight />
            </button>
          </div>
        )}
      </header>
      <div
        className="scroll"
        ref={scroll}
        tabIndex={0}
        aria-label={t("reader.bodyAria")}
      >
        <div className="read-progress" aria-hidden="true" />
        <article className="reading">
          <h1>{selectedTitle}</h1>
          {selectedTitle !== s.title && (
            <p className="original">{s.title}</p>
          )}
          {(s.selected_why || s.why) && (
            <blockquote>{s.selected_why || s.why}</blockquote>
          )}
          {s.thesis ? (
            <>
              <Markdown text={s.thesis} />
              {s.counter && (
                <>
                  <h3>{t("reader.counterpoint")}</h3>
                  <Markdown text={s.counter} />
                </>
              )}
              {s.verify && (
                <>
                  <h3>{t("reader.howToVerify")}</h3>
                  <Markdown text={s.verify} />
                </>
              )}
            </>
          ) : (
            <>
              <div className="actions">
                {s.url && (
                  <button onClick={() => window.radar.open(s.url!)}>
                    <ExternalLink />
                    {t("reader.openOriginal")}
                  </button>
                )}
                {!s.content && (
                  <button disabled={busy} onClick={() => read("fetch-body")}>
                    <BookOpen />
                    {t("reader.fetchFullText")}
                  </button>
                )}
                {busy && <small>{t("reader.fetching")}</small>}
              </div>
              <div className={"newsCopy" + (credit ? " photo-credit" : "")}>
                <Markdown
                  text={
                    copy ||
                    (!busy && !error && !s.why && !s.selected_why
                      ? t("reader.headlineOnly")
                      : "")
                  }
                  raw
                />
              </div>
            </>
          )}
          {error && (
            <div className="error" role="alert">
              {error}{" "}
              {!loaded.current && (
                <button onClick={() => read()}>{t("common.retry")}</button>
              )}
            </div>
          )}
          {s.thesis && s.url && (
            <button className="link" onClick={() => window.radar.open(s.url!)}>
              <ExternalLink />
              {t("reader.openOriginal")}
            </button>
          )}
          {also.length > 0 && (
            <section className="source-list">
              <h2>
                {t("reader.otherSources")} <small>{also.length}</small>
              </h2>
              {also.map((src, i) => (
                <button
                  key={src.url + i}
                  onClick={() => window.radar.open(src.url)}
                >
                  <span>{src.name}</span>
                  <strong>{src.title}</strong>
                  <ArrowUpRight />
                </button>
              ))}
            </section>
          )}
          {adjacent.next && (
            <button className="next-story" onClick={() => jump(adjacent.next)}>
              <span>{t("reader.nextLabel")}</span>
              <strong>{title(adjacent.next)}</strong>
              <ChevronRight />
            </button>
          )}
        </article>
      </div>
    </section>
  );
}
createRoot(document.querySelector("#root")!).render(<App />);
