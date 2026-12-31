export function compactTokens(n: number): string {
  if (n >= 1_000_000) return (n / 1_000_000).toFixed(2) + "M";
  if (n >= 1000) return (n / 1000).toFixed(1) + "k";
  return String(n);
}

export interface TurnUsage {
  totalTokens?: number;
  promptTokens?: number;
  completionTokens?: number;
  cachedTokens?: number;
  separateCache?: boolean;
  estimated?: boolean;
}

/**
 * Normalize token counts from a turn's usage payload.
 */
export function summarizeUsage(usage?: TurnUsage | null) {
  if (!usage) return null;
  const prompt =
    typeof usage.promptTokens === "number" && Number.isFinite(usage.promptTokens)
      ? Math.max(0, Math.round(usage.promptTokens))
      : null;
  const completion =
    typeof usage.completionTokens === "number" &&
    Number.isFinite(usage.completionTokens)
      ? Math.max(0, Math.round(usage.completionTokens))
      : null;
  const cached =
    typeof usage.cachedTokens === "number" && Number.isFinite(usage.cachedTokens)
      ? Math.max(0, Math.round(usage.cachedTokens))
      : null;
  const rawTotal =
    typeof usage.totalTokens === "number" && Number.isFinite(usage.totalTokens)
      ? Math.max(0, Math.round(usage.totalTokens))
      : null;
  const computedTotal =
    prompt != null || completion != null
      ? (prompt || 0) +
        (completion || 0) +
        (usage.separateCache ? cached || 0 : 0)
      : 0;
  const total = rawTotal && rawTotal > 0 ? rawTotal : computedTotal;
  if (!total) return null;
  return {
    total,
    prompt,
    cached,
    completion,
    estimated: Boolean(usage.estimated),
  };
}

/**
 * Format a turn completion/start timestamp (epoch ms) for compact display.
 */
export function formatTurnTime(
  startedMs?: number,
  elapsedMs?: number,
  locale: string = "zh-CN",
  now: Date = new Date(),
): { short: string; full: string } | null {
  if (typeof startedMs !== "number" || !Number.isFinite(startedMs) || startedMs <= 0) {
    return null;
  }
  const stamp =
    typeof elapsedMs === "number" && Number.isFinite(elapsedMs) && elapsedMs > 0
      ? startedMs + elapsedMs
      : startedMs;
  const date = new Date(stamp);
  if (Number.isNaN(date.getTime())) return null;
  const sameDay =
    date.getFullYear() === now.getFullYear() &&
    date.getMonth() === now.getMonth() &&
    date.getDate() === now.getDate();
  const short = sameDay
    ? date.toLocaleTimeString(locale, { hour: "2-digit", minute: "2-digit" })
    : date.toLocaleString(locale, {
        month: locale === "en-US" ? "short" : "numeric",
        day: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      });
  const full = date.toLocaleString(locale, {
    year: "numeric",
    month: locale === "en-US" ? "short" : "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  });
  return { short, full };
}

/**
 * Detect whether a daily brief contains multiple appended blocks/sections
 * (e.g. timestamped updates separated by blank lines, rules, or headings).
 */
export function isMultiBlockBrief(text?: string | null): boolean {
  const trimmed = (text || "").trim();
  if (!trimmed) return false;
  return (
    /\n\s*\n/.test(trimmed) ||
    /(^|\n)\s*(?:#{1,6}\s|[-*_]{3,}\s*$|[-*+]\s|\d+\.\s)/m.test(trimmed) ||
    trimmed.length > 180
  );
}
