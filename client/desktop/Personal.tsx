import { useEffect, useRef, useState } from "react";
import {
  Check,
  ArrowLeft,
  Eye,
  CodeXml,
  Plus,
  Link2,
  QrCode,
  X,
  Monitor,
  Server,
  Trash2,
  PencilLine,
  ChevronDown,
} from "lucide-react";

import { control, message, Markdown, type HostList } from "./shared";
import { useI18n } from "./i18n";

export function Profile({
  active,
  close,
}: {
  active: boolean;
  close: () => void;
}) {
  const { t } = useI18n();
  const [base, load] = useState<string>(),
    [text, write] = useState(""),
    [edit, editing] = useState(false),
    [busy, wait] = useState(false),
    [error, fail] = useState("");
  const [preview, show] = useState(false);
  const [source, toggleSource] = useState(false);
  const [prefix, remember] = useState("");
  const heading = /^# +(?:关于我|About Me)[ \t]*(?:\r?\n(?:[ \t]*\r?\n)*|$)/i;
  const body = text.replace(heading, "");
  const starters = ["这里记录我确认过的背景、偏好和正在关心的事情。", "My confirmed background, preferences and current interests."];
  const dirty = base !== undefined && base !== text;
  const empty = !body.trim() || (!dirty && starters.includes(body.trim()));
  function read() {
    fail("");
    control("profile")
      .then((r) => {
        load(r.text);
        write(r.text);
      })
      .catch(() => fail(t("profile.readError")));
  }
  useEffect(() => {
    if (active && !edit) read();
  }, [active]);
  async function save() {
    if (!dirty || busy) return;
    wait(true);
    fail("");
    try {
      const r = await control("profile", { original: base, text });
      load(r.text);
      editing(false);
    } catch (e) {
      fail(message(e));
    } finally {
      wait(false);
    }
  }
  return (
    <section
      hidden={!active}
      className="column edition bio"
      onKeyDown={(e) => {
        if (e.ctrlKey && e.key === "s") {
          e.preventDefault();
          void save();
        }
      }}
    >
      <header className="mast">
        <button onClick={close}>
          <ArrowLeft />
          {t("common.back")}
        </button>

        <span className="grow" />
        {edit ? (
          <>
            <small className="edit-hint">
              {dirty ? t("profile.unsaved") : t("profile.saved")}
            </small>
            {!preview && (
              <button
                title={source ? t("profile.editBody") : t("profile.editSource")}
                aria-pressed={source}
                onClick={() => {
                  remember(text.match(heading)?.[0] ?? "");
                  toggleSource(!source);
                }}
              >
                <CodeXml />
              </button>
            )}
            <button
              title={preview ? t("profile.continueEdit") : t("common.preview")}
              onClick={() => show(!preview)}
            >
              {preview ? <PencilLine /> : <Eye />}
              {preview ? t("profile.continueEdit") : t("common.preview")}
            </button>
            <button
              disabled={busy}
              onClick={() => {
                write(base || "");
                editing(false);
                fail("");
              }}
            >
              {t("common.cancel")}
            </button>
            <button
              className="primary"
              onClick={save}
              disabled={!dirty || busy}
            >
              {t("common.save")}
            </button>
          </>
        ) : (
          <button
            disabled={base === undefined}
            onClick={() => {
              show(false);
              toggleSource(false);
              remember(text.match(heading)?.[0] ?? "");
              editing(true);
            }}
          >
            <PencilLine />
            {t("common.edit")}
          </button>
        )}
      </header>
      <div className="scroll">
        <article className="reading">
          <div className="profile-title">
            <img src="./swift.svg" alt="" />
            {t("profile.tagline")}
          </div>
          <h1>{t("profile.heading")}</h1>
          <p className="profile-note">{t("profile.note")}</p>
          {error && (
            <p className="warning">
              {error}
              {!dirty && <button onClick={read}>{t("common.retry")}</button>}
            </p>
          )}
          {edit && !preview ? (
            <textarea
              key={String(source)}
              aria-label={
                source ? t("profile.editSource") : t("profile.editPrefsAria")
              }
              placeholder={t("profile.placeholder")}
              autoFocus
              value={
                source ? text : empty && !dirty ? "" : text.slice(prefix.length)
              }
              onChange={(e) => {
                if (source) return write(e.target.value);
                const lead =
                  prefix && !prefix.endsWith("\n") ? prefix + "\n\n" : prefix;
                if (lead !== prefix) remember(lead);
                write(lead + e.target.value);
              }}
              disabled={busy}
            />
          ) : base !== undefined ? (
            <Markdown
              raw
              text={
                empty
                  ? edit
                    ? t("profile.emptyEditing")
                    : t("profile.emptyViewing")
                  : body
              }
            />
          ) : (
            !error && t("profile.loading")
          )}
        </article>
      </div>
    </section>
  );
}

export function Hosts({
  state,
  update,
  online,
}: {
  state: HostList;
  update: (s: HostList) => void;
  online: boolean;
}) {
  const { t } = useI18n();
  const [busy, wait] = useState(false),
    [error, fail] = useState("");
  const warning = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) warning.current?.scrollIntoView({ block: "nearest" });
  }, [error]);
  const [device, setDevice] = useState("");
  const [deviceName, setDeviceName] = useState("");
  const [screen, view] = useState("list");
  const [direct, setDirect] = useState({ address: "", enabled: false });
  async function manage(action: string) {
    wait(true);
    fail("");
    try {
      setDirect(await control("direct", { action }));
    } catch (e) {
      fail(message(e));
    } finally {
      wait(false);
    }
  }
  const [pairLink, setPairLink] = useState(""),
    [pairName, setPairName] = useState("");
  const [name, title] = useState(""),
    [url, address] = useState(""),
    [token, secret] = useState(""),
    [remove, confirm] = useState("");
  const [invite, setInvite] = useState<{
    active: boolean;
    enabled?: boolean;
    url?: string;
    image?: string;
  }>({ active: false });
  const [copied, copy] = useState(false);
  async function connect(action: string) {
    wait(true);
    fail("");
    copy(false);
    try {
      setInvite(await window.radar.pair(action));
    } catch (e) {
      fail(message(e));
    } finally {
      wait(false);
    }
  }
  useEffect(() => {
    if (state.current === "local" && screen === "share") {
      void connect("status");
      void manage("status");
    }
  }, [screen]);
  useEffect(() => {
    if (invite.url) {
      const timer = setTimeout(() => setInvite({ active: true }), 300000);
      return () => clearTimeout(timer);
    }
  }, [invite.url]);
  async function run(
    action: string,
    payload?: { id?: string; name?: string; url?: string; token?: string; enabled?: boolean },
  ) {
    wait(true);
    fail("");
    try {
      const next = await window.radar.hosts(
        action,
        payload || { name, url, token },
      );
      if (action === "remove" || action === "autostart") {
        update(next);
        confirm("");
      }
    } catch (e) {
      fail(message(e));
    } finally {
      wait(false);
    }
  }

  const current = state.list.find((h) => h.id === state.current);
  const others = state.list.filter((h) => h.id !== state.current);
  return (
    <div className="host-manager" key={screen}>
      <h3>
        {screen !== "list" && (
          <button
            disabled={busy}
            title={t("hosts.backToList")}
            onClick={() => {
              copy(false);
              view("list");
              fail("");
              secret("");
              pairLink && setPairLink("");
            }}
          >
            <ArrowLeft />
          </button>
        )}
        {
          {
            list: t("hosts.titleList"),
            add: t("hosts.titleAdd"),
            share: t("hosts.titleShare"),
          }[screen]
        }
        {screen === "list" && (
          <button className="new-host" onClick={() => view("add")}>
            <Plus />
            {t("hosts.addHost")}
          </button>
        )}
      </h3>
      {screen === "list" && (
        <>
          {current && (
            <div className="current-computer">
              <div className="computer">
                <span className="device-symbol">
                  {current.id === "local" ? <Monitor /> : <Server />}
                </span>
                <div className="grow">
                  <small>{t("hosts.current")}</small>
                  <b>
                    {current.id === "local"
                      ? t("common.localHost")
                      : current.name}
                  </b>
                  <small>{current.url.replace(/^http:\/\//, "")}</small>
                </div>
                <span className={online ? "ok-label" : "offline-label"}>
                  {online ? t("hosts.connected") : t("hosts.currentOffline")}
                </span>
              </div>
              {!online && (
                <button disabled={busy} className="other-host"
                  onClick={() => state.current === "local" && state.localRunning === false
                    ? run("startLocal") : run("switch", { id: state.current })}>
                  {t(state.current === "local" && state.localRunning === false
                    ? "hosts.startLocal" : "hosts.retry")}
                </button>
              )}
              {online && state.current === "local" && (
                <button className="other-host" onClick={() => view("share")}>
                  <QrCode />
                  {t("hosts.connectOthers")}
                </button>
              )}
            </div>
          )}
          {others.length > 0 && (
            <div className="host-tools">
              <small>{t("hosts.myHosts")}</small>
            </div>
          )}
          {others.map((h) => (
            <div key={h.id} className="computer">
              {h.id === "local" ? <Monitor /> : <Server />}
              <div className="grow">
                <b>{h.id === "local" ? t("common.localHost") : h.name}</b>
                <small>{h.url.replace(/^http:\/\//, "")}</small>
              </div>
              <button
                disabled={busy}
                onClick={() => h.id === "local" && state.localRunning === false
                  ? run("startLocal") : run("switch", { id: h.id })}
              >
                {t(h.id === "local" && state.localRunning === false
                  ? "hosts.startLocal" : "hosts.switch")}
              </button>
              {h.id !== "local" && (
                <button
                  disabled={busy}
                  title={t("hosts.remove")}
                  onClick={() =>
                    remove === h.id
                      ? run("remove", { id: h.id })
                      : confirm(h.id)
                  }
                >
                  {remove === h.id ? t("hosts.confirmRemove") : <Trash2 />}
                </button>
              )}
            </div>
          ))}
          {state.autoStart !== undefined && (
            <div className="computer">
              <Monitor />
              <div className="grow">
                <label htmlFor="local-start">{t("hosts.autostart")}</label>
                <small>{t("hosts.nextLaunch")}</small>
              </div>
              <input id="local-start" type="checkbox" checked={state.autoStart}
                style={{ width: 18, height: 18, flex: "none" }} disabled={busy}
                onChange={(e) => run("autostart", { enabled: e.target.checked })} />
            </div>
          )}
        </>
      )}
      {screen === "share" && (
        <>
          {state.current === "local" && (
            <section className="pairDevice">
              <div className="actions">
                <b>{t("hosts.mobileQrTitle")}</b>
                <span className="grow" />
                {(invite.active || invite.enabled) && (
                  <button disabled={busy} onClick={() => connect("stop")}>
                    {t("hosts.stopSharing")}
                  </button>
                )}
              </div>
              <small>
                {t(
                  invite.enabled && !invite.active
                    ? "hosts.reconnecting"
                    : "hosts.mobileQrDesc",
                )}
              </small>
              {invite.image && (
                <>
                  <img src={invite.image} />
                  <small>{t("hosts.mobileQrHint")}</small>
                </>
              )}
              <div className="actions">
                <button
                  className={invite.active ? "secondary-outline" : "primary"}
                  disabled={busy}
                  onClick={() => connect("invite")}
                >
                  {invite.active
                    ? t("hosts.regenerateQr")
                    : t("hosts.startSharing")}
                </button>
                {invite.url && (
                  <button
                    onClick={async () => {
                      await window.radar.copy(invite.url!);
                      copy(true);
                    }}
                  >
                    {copied ? t("common.copied") : t("hosts.copyInvite")}
                  </button>
                )}
              </div>
            </section>
          )}

          <details
            className="hostHelp"
            open={direct.enabled || !!direct.address}
          >
            <summary>
              {t("hosts.directTitle")}
              <ChevronDown className="fold-arrow" />
            </summary>
            <div className="direct-line">
              <p className="grow">{t("hosts.directDesc")}</p>
              <button
                onClick={() =>
                  manage(direct.address || direct.enabled ? "stop" : "enable")
                }
              >
                {direct.address || direct.enabled
                  ? t("hosts.disableDirect")
                  : t("hosts.enableDirect")}
              </button>
            </div>
            {direct.address && (
              <button
                title={t("hosts.copyDirectTip")}
                className="ok-label"
                onClick={async () => {
                  await navigator.clipboard.writeText(direct.address);
                  copy(true);
                }}
              >
                {direct.address} ·{" "}
                {copied ? t("common.copied") : t("hosts.copyAddress")}
              </button>
            )}
            {direct.enabled && !direct.address && (
              <p>{t("hosts.directNotStarted")}</p>
            )}
          </details>
        </>
      )}
      {screen === "add" && (
        <>
          <form
            className="add-direct"
            onSubmit={(e) => {
              e.preventDefault();
              void run("add", {
                url: device.trim(),
                name: deviceName,
                token: "",
              });
            }}
          >
            <label>
              {t("hosts.hostAddress")}
              <input
                required
                autoFocus
                value={device}
                placeholder={t("hosts.hostAddressPlaceholder")}
                onChange={(e) => setDevice(e.target.value)}
              />
            </label>
            <label>
              {t("hosts.nameOptional")}
              <input
                value={deviceName}
                placeholder={t("hosts.namePlaceholder")}
                onChange={(e) => setDeviceName(e.target.value)}
              />
            </label>
            <button className="primary" disabled={busy || !device.trim()}>
              {t("hosts.connect")}
            </button>
            <small>{t("hosts.directHint")}</small>
          </form>
          <details className="hostHelp">
            <summary>
              {t("hosts.advanced")} <ChevronDown className="fold-arrow" />
            </summary>
            <section className="pairDevice">
              <b>{t("hosts.pairInviteTitle")}</b>
              <small>
                {t("hosts.pairInviteBeforeCode")}
                <code>yourradar-pair</code>
                {t("hosts.pairInviteAfterCode")}
              </small>
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  void run("add", {
                    name: pairName,
                    url: pairLink,
                    token: "",
                  });
                }}
              >
                <label>
                  {t("hosts.pairLinkLabel")}
                  <input
                    required
                    spellCheck={false}
                    autoComplete="off"
                    placeholder={t("hosts.pairLinkPlaceholder")}
                    value={pairLink}
                    onChange={(e) => setPairLink(e.target.value)}
                  />
                </label>
                <label>
                  {t("hosts.hostLabelOptional")}
                  <input
                    placeholder={t("hosts.hostLabelPlaceholder")}
                    value={pairName}
                    onChange={(e) => setPairName(e.target.value)}
                  />
                </label>
                <button className="primary" disabled={busy || !pairLink.trim()}>
                  {t("hosts.pairAndConnect")}
                </button>
              </form>
            </section>

            <details className="hostHelp">
              <summary>
                {t("hosts.manualTitle")} <ChevronDown className="fold-arrow" />
              </summary>
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  void run("add", { name, url, token });
                }}
              >
                <label>
                  {t("hosts.hostName")}
                  <input
                    placeholder={t("hosts.hostNamePlaceholder")}
                    value={name}
                    onChange={(e) => title(e.target.value)}
                  />
                </label>
                <label>
                  {t("hosts.httpsUrl")}
                  <input
                    required
                    spellCheck={false}
                    autoComplete="off"
                    placeholder={t("hosts.httpsUrlPlaceholder")}
                    value={url}
                    onChange={(e) => address(e.target.value)}
                  />
                </label>
                <label>
                  {t("hosts.accessToken")}
                  <input
                    required
                    spellCheck={false}
                    autoComplete="off"
                    type="password"
                    value={token}
                    onChange={(e) => secret(e.target.value)}
                  />
                </label>
                <button disabled={busy}>{t("hosts.verifyAndConnect")}</button>
              </form>
              <small>{t("hosts.manualHint")}</small>
            </details>
          </details>
        </>
      )}
      {busy && <p>{t("hosts.verifying")}</p>}
      {(error || state.warning) && (
        <p ref={warning} role="alert" className="warning">
          {error || state.warning}
        </p>
      )}
    </div>
  );
}
