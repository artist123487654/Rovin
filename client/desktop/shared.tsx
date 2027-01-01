import { memo, useEffect, useState } from "react";
import { cleanAssistantDisplayText } from "./WorkLog";
import { headline, readingMode, type ContentLanguage, type LocalizedStory } from "./contentLanguage";
import { t, getLocale, type Locale } from "./i18n";

export interface Config {
  contentLanguage?: ContentLanguage;
  contentLanguageExplicit?: boolean;
  engine: string;
  nativeId?: string;
  agent: string;
  triage: string;
  endpoint: string;
  hasKey: boolean;
  managed: boolean;
  triageEndpoint?: string;
  triageHasKey?: boolean;
  triageManaged?: boolean;
  canStore?: boolean;
  key?: string;
  clearKey?: boolean;
  triageKey?: string;
  clearTriageKey?: boolean;
}
export interface Entry extends LocalizedStory {
  id: number | string;
  published_at?: string;
  updated_at?: string;
  source_name?: string;
  category?: string;
  summary?: string;
  content?: string;
  selected?: boolean;
  selected_why?: string;
  priority?: string;
  why?: string;
  thesis?: string;
  counter?: string;
  verify?: string;
  url?: string;
  status?: string;
  sources?: { name: string; title: string; url: string }[];
}
export type Host = { id: string; name: string; url: string };
export type HostList = { autoStart?: boolean; localRunning?: boolean; current: string; list: Host[]; warning: string };
export type UpdateStatus =
  | "idle"
  | "update-available"
  | "up-to-date"
  | "no-release"
  | "ignored"
  | "offline"
  | "error";
export interface UpdateState {
  status: UpdateStatus;
  currentVersion: string;
  latestVersion?: string;
  tagName?: string;
  releaseName?: string;
  releaseNotes?: string;
  releaseUrl: string;
  publishedAt?: string;
  prerelease?: boolean;
  ignored?: boolean;
  cached?: boolean;
  checkedAt: number;
  error?: string;
}
const hostId = new URLSearchParams(location.search).get("host");
export const scopeKey = (key: string) =>
  hostId && hostId !== "local" ? hostId + "." + key : key;
declare global {
  interface Window {
    radar: {
      installed?: boolean;
      pair: (
        action: string,
      ) => Promise<{ active: boolean; url?: string; image?: string }>;
      hosts: (action?: string, data?: unknown) => Promise<HostList>;
      request: (route: string, body?: unknown) => Promise<any>;
      send: (data: unknown) => Promise<any>;
      open: (url: string) => Promise<void>;
      copy: (text: string) => Promise<void>;
      win: (
        action: "minimize" | "maximize" | "close" | "state",
      ) => Promise<{ maximized: boolean }>;
      markdown: (text: string) => Promise<string>;
      update: (
        action?: "state" | "check" | "ignore" | "open",
        data?: { manual?: boolean; version?: string | null; url?: string },
      ) => Promise<UpdateState & { url?: string }>;
      setLocale?: (locale: Locale) => Promise<Locale>;
    };
  }
}
export const api = window.radar.request;
export const control = (action: string, data: unknown = {}) =>
  api("control/" + action, data);
export const message = (e: unknown) =>
  String(e).replace(/^Error: Error invoking remote method '[^']+': /, "").replace(/^(?:Error: )+/, "");
export const title = (s: Entry) => headline(s, readingMode(s, getLocale()));
export const engines: Record<string, string> = {
  api: "OpenCode",
  opencode: "OpenCode",
  codex: "Codex",
  antigravity: "Antigravity",
  claude: "Claude Code",
  cursor: "Cursor",
};
export function engineLabel(id: string, locale?: Locale): string {
  if (id === "api") return t("engine.api", undefined, locale);
  return engines[id] || id;
}
// A few feeds flatten the full text into one paragraph. Only break up plain
// text after Markdown sanitization. Preserve authored layout and inline markup.
function spaceArticle(html: string) {
  if (html.length < 500 || !/^<p>[^<\n]+<\/p>\s*$/u.test(html)) return html;
  const root = document.createElement("div");
  root.innerHTML = html;
  const text = root.firstElementChild!.textContent || "";
  const cjk = /[。！？]/u.test(text);
  const target = cjk ? 125 : 290;
  let fragment = "";
  const nodes: HTMLElement[] = [];
  for (const { segment, index } of new Intl.Segmenter(cjk ? "zh" : "en", {
    granularity: "sentence",
  }).segment(text)) {
    fragment += segment;
    const remaining = text.length - index - segment.length;
    if (!remaining || (fragment.length >= target && remaining > target / 2)) {
      const p = document.createElement("p");
      p.textContent = fragment;
      nodes.push(p);
      fragment = "";
    }
  }
  if (nodes.length < 2) return html;
  root.replaceChildren(...nodes);
  return root.innerHTML;
}

export const Markdown = memo(function Markdown({
  text,
  raw = false,
}: {
  text: string;
  raw?: boolean;
}) {
  const [html, set] = useState("");
  useEffect(() => {
    let live = true;
    window.radar
      .markdown(raw ? text : cleanAssistantDisplayText(text))
      .then((v) => {
        if (live) set(raw ? spaceArticle(v) : v);
      });
    return () => {
      live = false;
    };
  }, [text, raw]);
  return <div className="prose" dangerouslySetInnerHTML={{ __html: html }} />;
});
