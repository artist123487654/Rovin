import { ExternalLink, X } from "lucide-react";
import { Modal } from "./Appearance";
import { releaseSection } from "./contentLanguage";
import { useI18n } from "./i18n";
import { Markdown, type UpdateState } from "./shared";

const ZH_TRUNCATED_NOTE_SUFFIX = "…（完整更新说明请前往 GitHub Release 页面查看）";

export function UpdateModal({
  info,
  onOpenRelease,
  onIgnore,
  close,
}: {
  info: UpdateState;
  onOpenRelease: (url?: string) => void;
  onIgnore: (version: string | null) => void;
  close: () => void;
}) {
  const { isEn, t, formatDate } = useI18n();
  const latest = info.latestVersion || info.tagName || "";
  const published = info.publishedAt ? formatDate(info.publishedAt) : "";
  const rawNotes = releaseSection(info.releaseNotes || "", isEn);
  const notes =
    isEn && rawNotes.endsWith(ZH_TRUNCATED_NOTE_SUFFIX)
      ? rawNotes.slice(0, -ZH_TRUNCATED_NOTE_SUFFIX.length) +
        t("update.modal.truncatedSuffix")
      : rawNotes;

  return (
    <Modal label={t("update.modal.title")} close={close}>
      <header>
        <h2>
          {latest
            ? t("update.modal.newVersion", { version: latest })
            : t("update.modal.title")}
        </h2>
        <span className="grow" />
        <button
          title={t("settings.common.close")}
          aria-label={t("settings.common.close")}
          onClick={close}
        >
          <X />
        </button>
      </header>
      <div className="dialogBody update-dialog">
        <div className="update-meta">
          <span>
            {t("update.modal.currentVersion", { version: info.currentVersion })}
          </span>
          {info.releaseName && info.releaseName !== `v${latest}` && (
            <span>· {info.releaseName}</span>
          )}
          {published && (
            <span>· {t("update.publishedAt", { date: published })}</span>
          )}
          {info.ignored && (
            <span className="update-tag">{t("update.modal.ignoredTag")}</span>
          )}
        </div>
        <div className="update-notes">
          {notes ? (
            <Markdown text={notes} raw />
          ) : (
            <p className="update-empty">{t("update.modal.emptyNotes")}</p>
          )}
        </div>
        <div className="update-source-note">
          {window.radar.installed ? t("update.installed") : isEn ? (
            <>
              {t("update.modal.sourceNotePart1")}
              <code>npm ci &amp;&amp; npm run build</code>
              {t("update.modal.sourceNotePart2")}
              <code>client/desktop</code>
              {t("update.modal.sourceNotePart3")}
            </>
          ) : (
            <>
              {t("update.modal.sourceNotePart1")}
              <code>client/desktop</code>
              {t("update.modal.sourceNotePart2")}
              <code>npm ci &amp;&amp; npm run build</code>
              {t("update.modal.sourceNotePart3")}
            </>
          )}
        </div>
      </div>
      <footer style={{ flexWrap: "wrap", gap: 8 }}>
        {latest && (
          <button onClick={() => onIgnore(info.ignored ? null : latest)}>
            {info.ignored ? t("update.unignore") : t("update.ignore")}
          </button>
        )}
        <button onClick={close}>{t("update.remindLater")}</button>
        <span className="grow" />
        <button
          className="primary"
          onClick={() => onOpenRelease(info.releaseUrl)}
        >
          <ExternalLink />
          {t("update.openRelease")}
        </button>
      </footer>
    </Modal>
  );
}
