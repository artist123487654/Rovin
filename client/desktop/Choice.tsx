import { useState, useId, useRef, useLayoutEffect } from "react";
import {
  ChevronDown,
  Check,
  Search,
  CalendarDays,
  ChevronLeft,
  ChevronRight,
} from "lucide-react";
import { useDismiss } from "./Appearance";
import { useI18n } from "./i18n";

function useMenu() {
  const [open, set] = useState(false);
  const anchor = useRef<HTMLDivElement>(null);
  const menu = useRef<HTMLDivElement>(null);
  const id = useId().replace(/[^a-z0-9]/gi, "");
  useDismiss(open, ".menu" + id, () => set(false), anchor);
  useLayoutEffect(() => {
    if (!open) return;
    const root = anchor.current!,
      body = menu.current!;
    const position = () => {
      const r = root.getBoundingClientRect(),
        up = innerHeight - r.bottom < 300 && r.top > innerHeight - r.bottom;
      body.dataset.side = up ? "top" : "bottom";
      body.style.minWidth = r.width + "px";
      Object.assign(body.style, {
        left:
          Math.max(10, Math.min(r.left, innerWidth - body.offsetWidth - 14)) +
          "px",
        top: up ? "auto" : r.bottom + 6 + "px",
        bottom: up ? innerHeight - r.top + 6 + "px" : "auto",
        maxHeight:
          Math.max(
            160,
            Math.min(348, up ? r.top - 22 : innerHeight - r.bottom - 22),
          ) + "px",
        minWidth: r.width + "px",
      });
    };
    body.showPopover();
    position();
    (
      body.querySelector<HTMLElement>("input, [aria-selected='true']") ||
      body.querySelector("button")
    )?.focus({ preventScroll: true });
    window.addEventListener("resize", position);
    document.addEventListener("scroll", position, true);
    return () => {
      window.removeEventListener("resize", position);
      document.removeEventListener("scroll", position, true);
    };
  }, [open]);
  function close() {
    set(false);
    anchor.current?.querySelector("button")?.focus();
  }
  return { anchor, menu, open, set, id, close };
}

type Item = { id: string; name: string };
export function Choice({
  label,
  options,
  value,
  change,
  icon,
  note,
  disabled = false,
  heading = false,
  searchable = false,
}: {
  label: string;
  options: Item[];
  value: string;
  change: (id: string) => void;
  icon?: React.ReactNode;
  note?: string;
  disabled?: boolean;
  heading?: boolean;
  searchable?: boolean;
}) {
  const { t } = useI18n();
  const { anchor, menu, open, set, id, close } = useMenu();
  const [query, search] = useState("");
  const [index, point] = useState(0);
  const list = options.filter((o) =>
    o.name.toLowerCase().includes(query.trim().toLowerCase()),
  );
  const select = (v: string) => {
    change(v);
    close();
  };
  const current = options.find((o) => o.id === value);
  function scroll(i: number) {
    point(i);
    menu.current
      ?.querySelectorAll("[role=option]")
      [i]?.scrollIntoView({ block: "nearest" });
  }
  useLayoutEffect(() => {
    if (open)
      scroll(
        Math.max(
          0,
          list.findIndex((o) => o.id === value),
        ),
      );
  }, [open]);
  return (
    <div
      ref={anchor}
      className={"choice menu" + id}
      onKeyDown={(e) => {
        if (disabled || e.nativeEvent.isComposing) return;
        if (!open) {
          if (e.key === "ArrowDown" || e.key === "ArrowUp") {
            e.preventDefault();
            search("");
            set(true);
          }
          return;
        }
        if (e.key === "Tab") {
          set(false);
          return;
        }
        if (
          (e.key === "Home" || e.key === "End") &&
          !(e.target instanceof HTMLInputElement)
        ) {
          e.preventDefault();
          scroll(e.key === "Home" ? 0 : list.length - 1);
          return;
        }
        if (e.key === "ArrowDown" || e.key === "ArrowUp") {
          e.preventDefault();
          scroll(
            Math.max(
              0,
              Math.min(
                list.length - 1,
                index + (e.key === "ArrowDown" ? 1 : -1),
              ),
            ),
          );
        }
        if (e.key === "Enter" || (e.key === " " && !searchable)) {
          e.preventDefault();
          if (list[index]) select(list[index].id);
        }
      }}
    >
      <button
        type="button"
        disabled={disabled}
        className="trigger"
        aria-label={label}
        title={heading && current ? [label, current.name].join(" · ") : heading ? label : undefined}
        aria-expanded={open}
        aria-haspopup="listbox"
        onClick={() => {
          search("");
          set(!open);
        }}
      >
        {icon}
        <span data-label={heading ? label : undefined}>{current?.name || label}</span>
        <ChevronDown />
      </button>
      {open && (
        <div
          ref={menu}
          popover="manual"
          className={"pickMenu " + (searchable ? "searchable" : "")}
        >
          {heading && <strong className="option-heading">{label}</strong>}
          {searchable && (
            <div className="field">
              <Search />
              <input
                value={query}
                placeholder={t("choice.searchPlaceholder", { label })}
                onChange={(e) => {
                  search(e.target.value);
                  scroll(0);
                }}
              />
            </div>
          )}
          <div role="listbox" aria-label={label}>
            {list.map((o, i) => (
              <button
                type="button"
                role="option"
                tabIndex={-1}
                aria-selected={value === o.id}
                key={o.id}
                className={i === index ? "hovered" : ""}
                onMouseMove={() => point(i)}
                onClick={() => select(o.id)}
              >
                <span>{o.name}</span>
                {o.id === value && <Check />}
              </button>
            ))}
            {!list.length && <small>{t("choice.noMatch", { label })}</small>}
          </div>
          {note && <small className="choice-note">{note}</small>}
        </div>
      )}
    </div>
  );
}

export function Calendar({
  value,
  change,
  max,
  clear = false,
  display,
}: {
  value: string;
  change: (s: string) => void;
  max?: string;
  clear?: boolean;
  display?: string;
}) {
  const { t, formatMonthYear } = useI18n();
  const { anchor, menu, open, set, id, close } = useMenu();
  const weekdays = [
    t("calendar.sun"),
    t("calendar.mon"),
    t("calendar.tue"),
    t("calendar.wed"),
    t("calendar.thu"),
    t("calendar.fri"),
    t("calendar.sat"),
  ];
  const today = new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  const now =
    max ||
    today.getFullYear() +
      "-" +
      pad(today.getMonth() + 1) +
      "-" +
      pad(today.getDate());
  const [month, view] = useState("");
  const [y, m] = (month || now).split("-").map(Number);
  const start = new Date(y, m - 1, 1).getDay(),
    count = new Date(y, m, 0).getDate();
  function move(n: number) {
    const d = new Date(y, m - 1 + n, 1);
    view(d.getFullYear() + "-" + pad(d.getMonth() + 1));
  }
  function pick(v: string) {
    change(v);
    close();
  }
  return (
    <div ref={anchor} className={"choice menu" + id}>
      <button
        type="button"
        className="trigger"
        aria-label={t("calendar.selectDate")}
        aria-expanded={open}
        onClick={() => {
          view((value || now).slice(0, 7));
          set(!open);
        }}
      >
        <CalendarDays />
        <span>{display || value || t("calendar.allDates")}</span>
        <ChevronDown />
      </button>
      {open && (
        <div ref={menu} popover="manual" className="pickMenu calendar">
          <div className="actions">
            <button
              type="button"
              title={t("calendar.prevMonth")}
              onClick={() => move(-1)}
            >
              <ChevronLeft />
            </button>
            <b>{formatMonthYear(y, m)}</b>
            <button
              type="button"
              disabled={!!max && month >= max.slice(0, 7)}
              title={t("calendar.nextMonth")}
              onClick={() => move(1)}
            >
              <ChevronRight />
            </button>
          </div>
          <div className="week">
            {weekdays.map((d, idx) => (
              <small key={idx}>{d}</small>
            ))}
            {Array.from({ length: count }, (_, i) => {
              const day = month + "-" + pad(i + 1);
              return (
                <button
                  type="button"
                  key={day}
                  style={i === 0 ? { gridColumnStart: start + 1 } : undefined}
                  className={value === day ? "active" : ""}
                  disabled={!!max && (day > max || day < "2025-01-01")}
                  onClick={() => pick(day)}
                >
                  {i + 1}
                </button>
              );
            })}
          </div>
          <div className="actions">
            {clear && (
              <button type="button" onClick={() => pick("")}>
                {t("calendar.allDates")}
              </button>
            )}
            <button type="button" onClick={() => pick(now)}>
              {t("calendar.today")}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
