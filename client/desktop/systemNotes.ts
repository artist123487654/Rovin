import type { chatZh } from "./i18n/chat";

export type SystemNote = { code: string; text: string };
type NoteKey = Extract<keyof typeof chatZh, `chat.notes.${string}`>;

// Translate only host-tagged suffixes, never arbitrary model or user content.
// Older hosts emitted a few fixed system messages with no envelope.
const legacyNotes: NoteKey[] = [
  "chat.notes.approval_timeout", "chat.notes.approval_denied",
  "chat.notes.approval_disabled", "chat.notes.blocked",
  "chat.notes.interrupted", "chat.notes.harness_incomplete",
];
export function localReply(
  reply: string, notes: SystemNote[] | undefined,
  message: (key: NoteKey, locale?: "zh-CN") => string,
) {
  if (!notes) {
    const key = legacyNotes.find(key => message(key, "zh-CN") === reply);
    return key ? message(key) : reply;
  }
  if (!Array.isArray(notes)) return reply;
  let body = reply;
  let suffix = "";
  for (const note of [...notes].reverse()) {
    if (typeof note?.text !== "string" || !note.text || !body.endsWith(note.text)) return reply;
    body = body.slice(0, -note.text.length);
    const key = ("chat.notes." + note.code) as NoteKey;
    const translated = message(key);
    suffix = ((translated && translated !== key) ? translated : note.text) + suffix;
    if (body.endsWith("\n")) {
      body = body.slice(0, -1);
      suffix = "\n" + suffix;
    }
  }
  return body + suffix;
}

const attachmentSeparator = /\n\n(?:附件（工作区相对路径，按资料读取）|Attachments \(workspace-relative paths, read as reference material\))\n/;
export function splitAttachments(text: string) {
  const split = attachmentSeparator.exec(text);
  if (!split) return [text, ""];
  return [text.slice(0, split.index), text.slice(split.index + split[0].length)];
}
