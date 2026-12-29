// From RedPen renderer, with space for chat and a smaller reading toolbar.
export type Side = "left" | "right";
export type PanePreferences = Partial<Record<Side, number>>;

const clamp = (value: number, min: number, max: number) =>
  Math.max(min, Math.min(max, Math.round(value)));

export function paneWidths(
  available: number,
  leftOpen: boolean,
  rightOpen: boolean,
  preferred: PanePreferences,
) {
  const leftMin = leftOpen ? 180 : 0;
  const rightMin = rightOpen ? 300 : 0;
  // The paper margins consume 12px. Preserve room for a compact toolbar and prose.
  const budget = Math.max(leftMin + rightMin, available - 446);
  const left = leftOpen
    ? clamp(preferred.left ?? clamp(available * 0.15, 184, 268), leftMin, 440)
    : 0;
  const right = rightOpen
    ? clamp(preferred.right ?? clamp(available * 0.29, 345, 460), rightMin, 680)
    : 0;
  // Shrink both panes toward their minimums without overwriting the user's preferred widths.
  const scale =
    left + right > budget
      ? (budget - leftMin - rightMin) / (left + right - leftMin - rightMin)
      : 1;
  const fitLeft = leftMin + Math.round((left - leftMin) * scale);
  const fitRight = scale < 1 ? budget - fitLeft : right;
  return {
    left: fitLeft,
    right: fitRight,
    maxLeft: Math.min(440, budget - fitRight),
    maxRight: Math.min(680, budget - fitLeft),
  };
}
