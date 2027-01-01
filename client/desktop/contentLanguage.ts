// The device locale only supplies a reading preference for pre-0.1.4 hosts.
// A translation is requested only by an explicit user action.
export const contentLanguages = ["en", "zh"] as const;
export type ContentLanguage = (typeof contentLanguages)[number];
export type ReadingMode = "original" | ContentLanguage;

export interface LocalizedStory {
  title: string;
  content_language?: ContentLanguage;
  title_en?: string;
  title_zh?: string;
  content_en?: string;
  content_zh?: string;
}

export function readingMode(story: LocalizedStory, locale: string): ReadingMode {
  return story.content_language ?? (locale.startsWith("zh") ? "zh" : "original");
}

export function headline(story: LocalizedStory, mode: ReadingMode) {
  return (mode !== "original" && story[`title_${mode}`]) || story.title;
}

export function translation(story: LocalizedStory, mode: ReadingMode) {
  return (mode !== "original" && story[`content_${mode}`]) || "";
}

export function translationRoute(story: LocalizedStory, target: ContentLanguage) {
  if (story.content_language) return "translate?target=" + target;
  if (target === "zh") return "translate";
  throw new Error("Unsupported translation target");
}

// Release bodies use top-level language sections. Keep single-language legacy notes.
export function releaseSection(markdown: string, isEn: boolean): string {
  const headings = [...markdown.matchAll(/^##[ \t]+(English|简体中文)[ \t]*\r?$/gm)];
  if (!headings.length) return markdown.trim();
  const index = headings.findIndex(h => h[1] === (isEn ? "English" : "简体中文"));
  if (index < 0) return "";
  const match = headings[index];
  return markdown.slice(match.index + match[0].length, headings[index + 1]?.index).trim();
}
