import { useState, useRef, useLayoutEffect, type RefObject } from "react";
import { useI18n } from "./i18n";
type Anchor = { id: number; prompt: string };
export function TurnRail({
  view,
  anchors,
  jump,
}: {
  view: RefObject<HTMLDivElement | null>;
  anchors: Anchor[];
  jump: () => void;
}) {
  const { t } = useI18n();
  const [at, select] = useState(0);
  const [tip, preview] = useState<{ text: string; y: number }>();
  const strip = useRef<HTMLDivElement>(null);
  const ids = anchors.map((t) => t.id).join(",");
  useLayoutEffect(() => {
    const root = view.current;
    if (!root || !anchors.length) return;
    const nodes = [...root.querySelectorAll<HTMLElement>("[data-question]")];
    function update() {
      if (!root) return;
      const top =
        root.getBoundingClientRect().top +
        Math.min(root.clientHeight * 0.28, 140);
      let index = nodes.length - 1;
      if (root.scrollTop + root.clientHeight < root.scrollHeight - 2) {
        while (index > 0 && nodes[index].getBoundingClientRect().top > top)
          index--;
      }
      select(index);
    }
    update();
    root.addEventListener("scroll", update);
    const ro = new ResizeObserver(update);
    ro.observe(root);
    if (root.firstElementChild) ro.observe(root.firstElementChild);
    return () => {
      root.removeEventListener("scroll", update);
      ro.disconnect();
    };
  }, [ids, view]);
  useLayoutEffect(() => {
    const track = strip.current;
    if (!track || track.matches(":hover,:focus-within")) return;
    const tick = track.children[at] as HTMLElement;
    if (tick) track.scrollTop = tick.offsetTop - track.clientHeight / 2;
  }, [ids, at]);
  if (!anchors.length) return null;
  function seek(i: number) {
    jump();
    const target =
      view.current?.querySelectorAll<HTMLElement>("[data-question]")[i];
    target?.scrollIntoView({
      block: "start",
      behavior: matchMedia("(prefers-reduced-motion: reduce)").matches
        ? "instant"
        : "smooth",
    });
  }
  function hint(el: HTMLElement, text: string) {
    const box = el.getBoundingClientRect();
    preview({ text, y: box.top + box.height / 2 });
  }
  return (
    <div
      className="turn-index"
      aria-label={t("turnRail.label")}
      role="navigation"
    >
      <div
        className="tick-track"
        ref={strip}
        onMouseLeave={() => preview(undefined)}
        onScroll={() => preview(undefined)}
      >
        {anchors.map((t, i) => (
          <button
            key={t.id}
            aria-current={i === at}
            aria-label={t.prompt}
            tabIndex={i === at ? 0 : -1}
            onMouseEnter={(e) => hint(e.currentTarget, t.prompt)}
            onFocus={(e) => hint(e.currentTarget, t.prompt)}
            onBlur={() => preview(undefined)}
            onClick={() => seek(i)}
            onKeyDown={(e) => {
              const next = (
                {
                  ArrowUp: i - 1,
                  ArrowDown: i + 1,
                  Home: 0,
                  End: anchors.length - 1,
                } as Record<string, number>
              )[e.key];
              if (next !== undefined) {
                e.preventDefault();
                (strip.current?.children[next] as HTMLElement)?.focus();
              }
            }}
          >
            <i />
          </button>
        ))}
      </div>
      {tip && (
        <div className="turn-preview" style={{ top: tip.y }}>
          {tip.text}
        </div>
      )}
    </div>
  );
}
