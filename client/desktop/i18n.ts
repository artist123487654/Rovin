import { useCallback, useSyncExternalStore } from "react";
import { commonEn, commonZh } from "./i18n/common";
import { settingsEn, settingsZh } from "./i18n/settings";
import { chatEn, chatZh } from "./i18n/chat";

export const LOCALES = [
  { locale: "zh-CN", label: "简体中文" },
  { locale: "en-US", label: "English" },
] as const;

export type Locale = (typeof LOCALES)[number]["locale"];
export const DEFAULT_LOCALE: Locale = "en-US";
export const LOCALE_STORAGE_KEY = "rovin.locale";

const zhDict = {
  ...commonZh,
  ...settingsZh,
  ...chatZh,
} as const;

export type I18nKey = keyof typeof zhDict;
export type I18nVars = Record<string, string | number>;

const enDict: Record<I18nKey, string> = {
  ...commonEn,
  ...settingsEn,
  ...chatEn,
};

const DICT: Record<Locale, Record<I18nKey, string>> = {
  "zh-CN": zhDict,
  "en-US": enDict,
};

export function normalizeLocale(input?: string | null): Locale {
  if (!input) return DEFAULT_LOCALE;
  const lower = input.trim().toLowerCase();
  const exact = LOCALES.find((entry) => entry.locale.toLowerCase() === lower);
  if (exact) return exact.locale;
  const primary = lower.split(/[-_]/)[0];
  const byPrimary = LOCALES.find(
    (entry) => entry.locale.toLowerCase().split("-")[0] === primary,
  );
  return byPrimary ? byPrimary.locale : DEFAULT_LOCALE;
}

function readInitialLocale(): Locale {
  try {
    const queryLang =
      typeof location !== "undefined"
        ? new URLSearchParams(location.search).get("lang")
        : null;
    if (queryLang) return normalizeLocale(queryLang);
    const saved =
      typeof localStorage !== "undefined"
        ? localStorage.getItem(LOCALE_STORAGE_KEY)
        : null;
    if (saved) return normalizeLocale(saved);
  } catch {
    // ignore storage access errors
  }
  return normalizeLocale(typeof navigator === "undefined" ? null : navigator.language);
}

let currentLocale: Locale = readInitialLocale();
const listeners = new Set<() => void>();

function applyDocumentLocale(locale: Locale) {
  if (typeof document !== "undefined" && document.documentElement) {
    document.documentElement.lang = locale;
  }
  try {
    const radar = (window as unknown as { radar?: { setLocale?: (l: Locale) => Promise<unknown> } }).radar;
    if (typeof radar?.setLocale === "function") {
      void radar.setLocale(locale).catch(() => {});
    }
  } catch {
    // ignore when preload has not exposed setLocale yet
  }
}

applyDocumentLocale(currentLocale);

if (typeof window !== "undefined") {
  window.addEventListener("storage", (e) => {
    if (e.key === LOCALE_STORAGE_KEY && e.newValue) {
      const next = normalizeLocale(e.newValue);
      if (next !== currentLocale) {
        currentLocale = next;
        applyDocumentLocale(currentLocale);
        for (const fn of listeners) fn();
      }
    }
  });
}

export function getLocale(): Locale {
  return currentLocale;
}

export function setLocale(next: Locale | string): Locale {
  const normalized = normalizeLocale(next);
  try {
    if (typeof localStorage !== "undefined") {
      localStorage.setItem(LOCALE_STORAGE_KEY, normalized);
    }
  } catch {
    // ignore storage write errors
  }
  if (normalized === currentLocale) {
    applyDocumentLocale(currentLocale);
    return currentLocale;
  }
  currentLocale = normalized;
  applyDocumentLocale(currentLocale);
  for (const fn of listeners) fn();
  return currentLocale;
}

export function subscribeLocale(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

function interpolate(template: string, vars?: I18nVars): string {
  if (!vars) return template;
  return template.replace(/\{([a-zA-Z0-9_]+)\}/g, (match, name: string) => {
    const value = vars[name];
    return value === undefined ? match : String(value);
  });
}

export function t(
  key: I18nKey,
  vars?: I18nVars,
  locale: Locale = currentLocale,
): string {
  const lang = normalizeLocale(locale);
  const raw = DICT[lang][key] ?? DICT[DEFAULT_LOCALE][key] ?? String(key);
  return interpolate(raw, vars);
}

function parseDateInput(input: string | number | Date): Date | null {
  if (input instanceof Date) return Number.isNaN(input.getTime()) ? null : input;
  if (typeof input === "number") {
    const d = new Date(input);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  const s = String(input || "").trim();
  if (!s) return null;
  // Preserve YYYY-MM-DD calendar date in local time without timezone shift.
  const ymd = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
  if (ymd) {
    return new Date(Number(ymd[1]), Number(ymd[2]) - 1, Number(ymd[3]));
  }
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? null : d;
}

export function formatDate(
  input: string | number | Date,
  options?: Intl.DateTimeFormatOptions,
  locale: Locale = currentLocale,
): string {
  const d = parseDateInput(input);
  if (!d) return typeof input === "string" ? input : "";
  const lang = normalizeLocale(locale);
  const fmt: Intl.DateTimeFormatOptions = options || {
    year: "numeric",
    month: lang === "zh-CN" ? "numeric" : "short",
    day: "numeric",
  };
  return new Intl.DateTimeFormat(lang, fmt).format(d);
}

export function formatDateTime(
  input: string | number | Date,
  locale: Locale = currentLocale,
): string {
  const d = parseDateInput(input);
  if (!d) return typeof input === "string" ? input : "";
  const lang = normalizeLocale(locale);
  return new Intl.DateTimeFormat(lang, {
    year: "numeric",
    month: lang === "zh-CN" ? "numeric" : "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  }).format(d);
}

export function formatMonthYear(
  year: number,
  month: number,
  locale: Locale = currentLocale,
): string {
  const lang = normalizeLocale(locale);
  if (lang === "zh-CN") return `${year} 年 ${month} 月`;
  return new Intl.DateTimeFormat(lang, {
    year: "numeric",
    month: "long",
  }).format(new Date(year, month - 1, 1));
}

export function formatNumber(
  value: number,
  locale: Locale = currentLocale,
): string {
  return new Intl.NumberFormat(normalizeLocale(locale)).format(value);
}

export function useI18n() {
  const locale = useSyncExternalStore(subscribeLocale, getLocale, getLocale);
  const translate = useCallback(
    (key: I18nKey, vars?: I18nVars) => t(key, vars, locale),
    [locale],
  );
  const fmtDate = useCallback(
    (input: string | number | Date, options?: Intl.DateTimeFormatOptions) =>
      formatDate(input, options, locale),
    [locale],
  );
  const fmtDateTime = useCallback(
    (input: string | number | Date) => formatDateTime(input, locale),
    [locale],
  );
  const fmtMonthYear = useCallback(
    (year: number, month: number) => formatMonthYear(year, month, locale),
    [locale],
  );
  const fmtNumber = useCallback(
    (value: number) => formatNumber(value, locale),
    [locale],
  );
  return {
    locale,
    isEn: locale === "en-US",
    setLocale,
    t: translate,
    formatDate: fmtDate,
    formatDateTime: fmtDateTime,
    formatMonthYear: fmtMonthYear,
    formatNumber: fmtNumber,
  };
}
