import { createPortal } from "react-dom";
import { useEffect, useRef, useState } from "react";
import {
  Check,
  ChevronDown,
  History,
  PenLine,
  Trash2,
  Undo2,
  House,
  Ellipsis,
  Search,
  X,
  ChevronsUp,
  ChevronRight,
} from "lucide-react";
import { useDismiss } from "./Appearance";
import { control, message } from "./shared";
import { useI18n } from "./i18n";

type Entry = { thread: string; title: string; named?: boolean };
export type Directory = { threads: Entry[]; main?: string; deleted?: Entry[] };
type Props = {
  stage: React.RefObject<HTMLDivElement | null>;
  current: string;
  directory: Directory;
  drafts: Entry[];
  disabled: boolean;
  choose: (id: string) => void;
  load: () => void;
  apply: (data: Directory) => void;
  forget: (id: string) => void;
};
function label(tEntry: Entry, fallback: string) {
  if (tEntry.named) return tEntry.title;
  if (["新会话", "New conversation"].includes(tEntry.title)) return fallback;
  return (
    tEntry.title
      .replace(/^\[(?:新闻 #|机会 |News #|Story #|Opportunity )\d+ · /, "")
      .split(/，可用 radar read |, use radar read |\n\n(?:附件|Attachments )/)[0]
      .replace(/\s+/g, " ")
      .trim() || fallback
  );
}
const limit = 6;
export function ThreadPicker({
  stage,
  current,
  directory,
  drafts,
  disabled,
  choose,
  load,
  apply,
  forget,
}: Props) {
  const { t } = useI18n();
  const newChatLabel = t("threads.newChat");
  const mainChatLabel = t("threads.mainChat");
  const [feedback, report] = useState("");
  useEffect(() => {
    if (!feedback) return;
    const timer = setTimeout(() => report(""), 4500);
    return () => clearTimeout(timer);
  }, [feedback]);
  const [more, actions] = useState(false);
  const moreButton = useRef<HTMLButtonElement>(null);
  useDismiss(
    more,
    ".session-more,.session-options",
    () => actions(false),
    moreButton,
  );
  const [open, show] = useState(false),
    [query, search] = useState(""),
    [expanded, expand] = useState(false),
    [trash, reveal] = useState(false);
  const [editing, edit] = useState(""),
    [name, change] = useState(""),
    [confirm, ask] = useState("");
  const [error, fail] = useState(""),
    [working, wait] = useState(false);
  const [removed, notice] = useState<Entry>();
  const button = useRef<HTMLButtonElement>(null),
    menu = useRef<HTMLDivElement>(null);
  const { main = "main", threads, deleted = [] } = directory;
  const active = threads.find((tr) => tr.thread === current);
  const home = threads.find((tr) => tr.thread === main) || {
    thread: main,
    title: mainChatLabel,
  };
  const title = (tr: Entry) =>
    tr.thread === main && !tr.named && main === "main"
      ? mainChatLabel
      : label(tr, newChatLabel);
  const entries = [
    ...threads.filter((tr) => tr.thread !== main),
    ...drafts.filter(
      (d) =>
        d.thread !== main &&
        !threads.some((tr) => tr.thread === d.thread) &&
        !deleted.some((tr) => tr.thread === d.thread),
    ),
  ];
  if (
    current !== main &&
    !active &&
    !deleted.some((tr) => tr.thread === current) &&
    !entries.some((tr) => tr.thread === current)
  )
    entries.unshift({ thread: current, title: newChatLabel });
  const q = query.trim().toLowerCase();
  const matches = entries.filter((tr) =>
    label(tr, newChatLabel).toLowerCase().includes(q),
  );
  const visible = expanded || q ? matches : matches.slice(0, limit);
  if (
    !expanded &&
    !q &&
    active &&
    active.thread !== main &&
    !visible.includes(active)
  )
    visible.push(active);
  useEffect(() => {
    if (confirm || editing)
      menu.current
        ?.querySelector(".confirm-label,form")
        ?.scrollIntoView({ block: "nearest" });
    if (trash)
      menu.current
        ?.querySelector(".trash-toggle")
        ?.scrollIntoView({ block: "start" });
    if (error)
      menu.current
        ?.querySelector(".warning")
        ?.scrollIntoView({ block: "nearest" });
  }, [trash, error, confirm, editing]);
  function close() {
    show(false);
    edit("");
    ask("");
    search("");
    expand(false);
    reveal(false);
    fail("");
  }
  function start() {
    load();
    show(true);
  }
  function pick(id: string) {
    close();
    choose(id);
    requestAnimationFrame(() => {
      if (current === id) button.current?.focus();
    });
  }
  useDismiss(open, ".studio .thread,.thread-menu,.thread-undo", close, button);
  useEffect(() => {
    if (open && !editing && !confirm)
      (
        menu.current?.querySelector<HTMLButtonElement>(
          '[aria-current="true"]',
        ) || menu.current?.querySelector("button")
      )?.focus();
  }, [open]);
  useEffect(() => {
    if (!removed) return;
    const timer = setTimeout(() => notice(undefined), 6500);
    return () => clearTimeout(timer);
  }, [removed]);
  async function act(tr: Entry, action: string) {
    if (working) return;
    wait(true);
    fail("");
    try {
      const data: Directory = await control("thread", {
        thread: tr.thread,
        action,
        title: action === "rename" ? name.trim() : undefined,
      });
      apply(data);
      edit("");
      ask("");
      if (action === "delete") {
        notice(tr);
        close();
        if (tr.thread === current) choose(data.main || "main");
        else button.current?.focus();
      }
      if (action === "primary") {
        close();
        report(t("threads.setPrimaryDone"));
      }
      if (action === "rename")
        requestAnimationFrame(() =>
          menu.current
            ?.querySelector<HTMLButtonElement>(
              '[data-thread="' + tr.thread + '"] .thread-name',
            )
            ?.focus(),
        );
      if (action === "purge") forget(tr.thread);
      if (action === "restore" || action === "purge") {
        if (tr.thread === removed?.thread) notice(undefined);
        if (action === "restore") pick(tr.thread);
      }
    } catch (e) {
      if (action === "primary") report(message(e));
      else {
        fail(message(e));
        show(true);
      }
    } finally {
      wait(false);
    }
  }
  function row(tr: Entry, deleted = false) {
    const id = tr.thread,
      isMain = id === main,
      isCurrent = id === current && !deleted;
    const rename = () => {
      change(title(tr).slice(0, 80));
      edit(id);
      ask("");
    };
    return (
      <div
        key={id}
        data-thread={id}
        className={
          "thread-row" +
          (isCurrent ? " selected" : "") +
          (isMain ? " home" : "")
        }
      >
        {editing === id ? (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (name.trim()) void act(tr, "rename");
            }}
          >
            <input
              aria-label={t("threads.chatNameAria")}
              autoFocus
              onFocus={(e) => e.currentTarget.select()}
              value={name}
              maxLength={80}
              onChange={(e) => change(e.target.value)}
            />
            <button
              title={t("threads.saveName")}
              disabled={working || !name.trim()}
            >
              <Check />
            </button>
            <button
              type="button"
              title={t("threads.cancelRename")}
              onClick={() => edit("")}
            >
              <X />
            </button>
          </form>
        ) : deleted && confirm === id ? (
          <>
            <span className="confirm-label">{t("threads.confirmPurge")}</span>
            <button
              className={deleted ? "danger" : ""}
              disabled={working}
              onClick={() => act(tr, "purge")}
            >
              {t("threads.purge")}
            </button>
            <button title={t("common.cancel")} onClick={() => ask("")}>
              <X />
            </button>
          </>
        ) : (
          <>
            <button
              className="thread-name"
              disabled={working}
              aria-current={isCurrent}
              title={title(tr)}
              onClick={() => (deleted ? act(tr, "restore") : pick(id))}
            >
              {isMain && <House />}
              <span>
                {title(tr)}
                {isMain && (
                  <small>
                    {title(tr) === mainChatLabel
                      ? t("threads.wakeLog")
                      : t("threads.mainWakeLog")}
                  </small>
                )}
              </span>
              {isCurrent && <Check />}
            </button>
            <div className="thread-actions">
              {deleted ? (
                <button
                  title={t("threads.restore")}
                  disabled={working}
                  onClick={() => act(tr, "restore")}
                >
                  <Undo2 />
                </button>
              ) : (
                <>
                  <button
                    data-action="rename"
                    title={t("threads.rename")}
                    disabled={working}
                    onClick={rename}
                  >
                    <PenLine />
                  </button>
                </>
              )}
              {!isMain && (
                <button
                  className="danger"
                  data-action={deleted ? "purge" : "delete"}
                  title={deleted ? t("threads.purge") : t("threads.delete")}
                  disabled={working}
                  onClick={() => (deleted ? ask(id) : act(tr, "delete"))}
                >
                  <Trash2 />
                </button>
              )}
            </div>
          </>
        )}
      </div>
    );
  }
  return (
    <>
      <button
        className="thread"
        ref={button}
        aria-expanded={open}
        aria-haspopup="dialog"
        disabled={disabled || working}
        title={t("threads.history")}
        onClick={() => (open ? close() : start())}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown") {
            e.preventDefault();
            start();
          }
        }}
      >
        {current === main && title(home) !== mainChatLabel ? (
          <House />
        ) : (
          <History />
        )}
        <b>
          {current === main
            ? title(home)
            : active
              ? label(active, newChatLabel)
              : newChatLabel}
        </b>
        <ChevronDown />
      </button>
      <button
        ref={moreButton}
        title={t("threads.options")}
        aria-expanded={more}
        className="session-more"
        disabled={disabled || working}
        onClick={() => {
          actions(!more);
          ask("");
          fail("");
        }}
      >
        <Ellipsis />
      </button>
      {feedback &&
        stage.current &&
        createPortal(
          <div className="thread-undo" role="status">
            <span>{feedback}</span>
            <button title={t("common.dismiss")} onClick={() => report("")}>
              <X />
            </button>
          </div>,
          stage.current,
        )}
      {more && (
        <div className="popover session-options">
          {current !== main ? (
            <button
              onClick={() => {
                actions(false);
                void act(
                  active || { thread: current, title: newChatLabel },
                  "primary",
                );
              }}
            >
              <House />
              {t("threads.setPrimary")}
            </button>
          ) : (
            <small>{t("threads.mainReceivesWake")}</small>
          )}
          <button
            onClick={() => {
              actions(false);
              start();
              change(
                current === main
                  ? title(home)
                  : active
                    ? label(active, newChatLabel)
                    : newChatLabel,
              );
              edit(current);
            }}
          >
            <PenLine />
            {t("threads.rename")}
          </button>
          {current !== main && (
            <button
              className="danger"
              onClick={() => {
                actions(false);
                void act(
                  active || { thread: current, title: newChatLabel },
                  "delete",
                );
              }}
            >
              <Trash2 />
              {t("threads.delete")}
            </button>
          )}
          {!!deleted.length && (
            <button
              onClick={() => {
                actions(false);
                start();
                reveal(true);
              }}
            >
              <Undo2 />
              {t("threads.recentlyDeleted")}
            </button>
          )}
        </div>
      )}
      {open && (
        <div
          className="popover thread-menu"
          role="dialog"
          aria-label={t("threads.history")}
          ref={menu}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing) return;
            if (
              e.target instanceof HTMLInputElement &&
              (editing || !e.key.startsWith("Arrow"))
            )
              return;
            const item = (e.target as Element).closest(".thread-row");
            if (e.target instanceof HTMLInputElement && e.key === "ArrowDown") {
              e.preventDefault();
              menu.current
                ?.querySelector<HTMLButtonElement>(
                  ".thread-row:not(.home) .thread-name",
                )
                ?.focus();
              return;
            }
            if (e.key === "F2" && item) {
              e.preventDefault();
              item
                .querySelector<HTMLButtonElement>('[data-action="rename"]')
                ?.click();
              return;
            }
            if (e.key === "Delete" && item) {
              e.preventDefault();
              if (!e.repeat)
                item
                  .querySelector<HTMLButtonElement>('[data-action="delete"]')
                  ?.click();
              return;
            }
            if (!["ArrowDown", "ArrowUp", "Home", "End"].includes(e.key))
              return;
            e.preventDefault();
            const buttons = [
              ...e.currentTarget.querySelectorAll<HTMLButtonElement>(
                ".thread-name,.thread-toggle",
              ),
            ];
            const i = buttons.indexOf(
              item?.querySelector(".thread-name") ||
                (e.target as HTMLButtonElement),
            );
            buttons[
              e.key === "Home"
                ? 0
                : e.key === "End"
                  ? buttons.length - 1
                  : (i + (e.key === "ArrowUp" ? -1 : 1) + buttons.length) %
                    buttons.length
            ]?.focus();
          }}
        >
          {row(home)}
          {entries.length > limit && (
            <label className="thread-search field">
              <Search />
              <input
                value={query}
                onChange={(e) => search(e.target.value)}
                placeholder={t("threads.searchPlaceholder")}
                aria-label={t("threads.searchPlaceholder")}
              />
            </label>
          )}
          {visible.map((tr) => row(tr))}
          {q && !matches.length && <small>{t("threads.noMatch")}</small>}
          {!q && (expanded || visible.length < entries.length) && (
            <button
              className="thread-toggle"
              aria-expanded={expanded}
              onClick={() => expand(!expanded)}
            >
              {expanded ? <ChevronsUp /> : <ChevronDown />}
              {expanded
                ? t("threads.collapse")
                : t("threads.expandMore", {
                    count: entries.length - visible.length,
                  })}
            </button>
          )}
          {!!deleted.length && (
            <>
              <button
                className="thread-toggle trash-toggle"
                aria-expanded={trash}
                onClick={() => reveal(!trash)}
              >
                <Trash2 />
                {t("threads.recentlyDeletedCount", { count: deleted.length })}
                {trash ? <ChevronDown /> : <ChevronRight />}
              </button>
              {trash && deleted.map((tr) => row(tr, true))}
            </>
          )}
          {error && (
            <p className="warning" role="alert">
              {error}
            </p>
          )}
        </div>
      )}
      {removed &&
        !open &&
        stage.current &&
        createPortal(
          <div className="thread-undo" role="status">
            <span>{t("threads.movedToTrash")}</span>
            <button disabled={working} onClick={() => act(removed, "restore")}>
              <Undo2 />
              {t("common.undo")}
            </button>
            <button
              title={t("common.dismiss")}
              onClick={() => notice(undefined)}
            >
              <X />
            </button>
          </div>,
          stage.current,
        )}
    </>
  );
}
