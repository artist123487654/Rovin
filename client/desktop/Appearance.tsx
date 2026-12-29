import { Choice } from "./Choice";
import { useEffect, useLayoutEffect, useRef } from "react";
import { RotateCcw, Minus, Plus } from "lucide-react";
import { useI18n } from "./i18n";
export const defaults = { size: 17, line: 1.8, width: 748, face: "mixed" };
export type Reading = typeof defaults;
export type AppearanceProps = {
  reading: Reading;
  change: (v: Reading) => void;
};
export function Appearance({ reading: r, change }: AppearanceProps) {
  const { t } = useI18n();
  function options(
    field: keyof Reading,
    label: string,
    values: (number | string)[],
    names: string[],
  ) {
    const current = values.indexOf(r[field]);
    const chosen =
      current >= 0
        ? current
        : values.reduce<number>(
            (best, v, i) =>
              Math.abs(Number(v) - Number(r[field])) <
              Math.abs(Number(values[best]) - Number(r[field]))
                ? i
                : best,
            0,
          );
    return (
      <div className="type-line">
        <span>{label}</span>
        <div className="seg">
          {values.map((v, i) => (
            <button
              key={v}
              aria-pressed={chosen === i}
              title={label + " · " + names[i]}
              className={chosen === i ? "active" : ""}
              onClick={() => change({ ...r, [field]: v })}
            >
              {names[i]}
            </button>
          ))}
        </div>
      </div>
    );
  }
  function range(
    field: "size" | "line",
    name: string,
    min: number,
    max: number,
    step: number,
  ) {
    const set = (v: number) =>
      change({
        ...r,
        [field]: Math.max(min, Math.min(max, Number(v.toFixed(2)))),
      });
    return (
      <div className="settingRange">
        <span>{name}</span>
        <button
          title={t("appearance.decrease", { name })}
          disabled={r[field] <= min}
          onClick={() => set(r[field] - step)}
        >
          <Minus />
        </button>
        <input
          aria-label={name}
          type="range"
          style={
            {
              "--fill": ((r[field] - min) / (max - min)) * 100 + "%",
            } as React.CSSProperties
          }
          min={min}
          max={max}
          step={step}
          value={r[field]}
          onChange={(e) => set(Number(e.target.value))}
        />
        <button
          title={t("appearance.increase", { name })}
          disabled={r[field] >= max}
          onClick={() => set(r[field] + step)}
        >
          <Plus />
        </button>
        <output>
          {r[field]}
          {field === "size" ? " px" : ""}
        </output>
      </div>
    );
  }
  return (
    <div className="typography">
      <div className="actions">
        <strong>{t("appearance.title")}</strong>
        <span className="grow" />
        <button onClick={() => change(defaults)}>
          <RotateCcw />
          {t("appearance.reset")}
        </button>
      </div>
      <div className="type-line">
        <span>{t("appearance.font")}</span>
        <Choice
          label={t("appearance.font")}
          value={r.face}
          change={(v) => change({ ...r, face: v })}
          options={[
            { id: "modern", name: t("appearance.fontModern") },
            { id: "sans", name: t("appearance.fontSans") },
            { id: "book", name: t("appearance.fontBook") },
            { id: "mixed", name: t("appearance.fontMixed") },
            { id: "deng", name: t("appearance.fontDeng") },
            { id: "kai", name: t("appearance.fontKai") },
            { id: "fang", name: t("appearance.fontFang") },
          ]}
        />
      </div>
      {range("size", t("appearance.size"), 13, 28, 1)}
      {range("line", t("appearance.line"), 1.35, 2.4, 0.05)}
      {options("width", t("appearance.width"), [552, 748, 960], [
        t("appearance.widthNarrow"),
        t("appearance.widthMedium"),
        t("appearance.widthWide"),
      ])}
    </div>
  );
}
// Let Chromium trap focus, restore it on close and route Escape to the top dialog.
export function Modal({
  children,
  close,
  label,
  small = false,
}: {
  children: React.ReactNode;
  close: () => void;
  label: string;
  small?: boolean;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const outside = useRef(false);
  useLayoutEffect(() => {
    const d = ref.current!;
    d.showModal();
    (d.querySelector<HTMLElement>("[data-focus]") || d).focus({
      preventScroll: true,
    });
    return () => d.close();
  }, []);
  return (
    <dialog
      ref={ref}
      tabIndex={-1}
      className={"modal-card " + (small ? "picker" : "preferences")}
      aria-label={label}
      onCancel={(e) => {
        e.preventDefault();
        e.stopPropagation();
        close();
      }}
      onPointerDown={(e) => (outside.current = e.target === e.currentTarget)}
      onClick={(e) => {
        if (outside.current && e.target === e.currentTarget) close();
        e.stopPropagation();
      }}
    >
      {children}
    </dialog>
  );
}

export function useDismiss(
  active: boolean,
  inside: string,
  close: () => void,
  restore?: React.RefObject<HTMLElement | null>,
) {
  useEffect(() => {
    if (!active) return;
    function pointer(e: Event) {
      if (!(e.target as Element)?.closest?.(inside)) close();
    }
    function escape(e: KeyboardEvent) {
      if (
        e.key === "Escape" &&
        (inside.startsWith(".menu") ||
          !document.querySelector("dialog[open], .pickMenu:popover-open"))
      ) {
        e.stopImmediatePropagation();
        e.preventDefault();
        close();
        const node = restore?.current;
        (node?.matches("button") ? node : node?.querySelector("button"))?.focus(
          { preventScroll: true },
        );
      }
    }
    document.addEventListener("pointerdown", pointer, true);
    document.addEventListener("focusin", pointer, true);
    window.addEventListener("keydown", escape, true);
    window.addEventListener("blur", close);
    return () => {
      document.removeEventListener("pointerdown", pointer, true);
      document.removeEventListener("focusin", pointer, true);
      window.removeEventListener("keydown", escape, true);
      window.removeEventListener("blur", close);
    };
  }, [active, inside, close]);
}
