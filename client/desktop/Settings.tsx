import { ProviderIcon, providers } from "./ProviderIcon";
import { Hosts } from "./Personal";
import type { HostList, UpdateState } from "./shared";
import {
  Server,
  Download,
  ArrowUpRight,
  RefreshCw,
  ArrowUpCircle,
  ExternalLink,
  Globe,
} from "lucide-react";
import { Choice } from "./Choice";
import { Appearance, Modal, type AppearanceProps } from "./Appearance";
import { useState, useEffect, useRef } from "react";
import {
  X,
  ChevronsUpDown,
  Check,
  Palette,
  Clock3,
  Cpu,
  KeyRound,
  ArrowLeft,
  MessageCircle,
  ListFilter,
  ChevronRight,
} from "lucide-react";
import { control, Config, engines, message, scopeKey } from "./shared";
import { contentLanguages, releaseSection } from "./contentLanguage";
import { LOCALES, useI18n, type I18nKey } from "./i18n";
import {
  buildModelsRequest,
  buildSavePayload,
  formatInstanceLabel,
  getEngineInstances,
  getRoleApiState,
  modelCacheKey,
  modelCatalogCache,
  NATIVE_DEFAULT_MODEL,
  normEndpoint,
  patchRoleApi,
  resolveActiveInstanceId,
  switchNativeEngine,
  switchNativeInstance,
  type ModelRole,
  type NativeInstance,
} from "./modelConfig";

const ZH_TRUNCATED_NOTE_SUFFIX = "…（完整更新说明请前往 GitHub Release 页面查看）";

const sites: Record<string, string> = {
  deepseek: "https://platform.deepseek.com/api_keys",
  qwen: "https://bailian.console.aliyun.com/cn-beijing/model/settings/api-key",
  openai: "https://platform.openai.com/api-keys",
  anthropic: "https://console.anthropic.com/settings/keys",
  kimi: "https://platform.kimi.com/console/api-keys",
  glm: "https://bigmodel.cn/usercenter/proj-mgmt/apikeys",
  doubao: "https://ark.volcengine.com/region:cn-beijing/apikey",
  hunyuan: "https://console.cloud.tencent.com/hunyuan/start",
  siliconflow: "https://cloud.siliconflow.cn/account/ak",
  gemini: "https://aistudio.google.com/apikey",
};

const providerKeys: Record<string, I18nKey> = {
  deepseek: "settings.provider.deepseek",
  qwen: "settings.provider.qwen",
  openai: "settings.provider.openai",
  kimi: "settings.provider.kimi",
  glm: "settings.provider.glm",
  doubao: "settings.provider.doubao",
  hunyuan: "settings.provider.hunyuan",
  siliconflow: "settings.provider.siliconflow",
  gemini: "settings.provider.gemini",
  custom: "settings.provider.custom",
};

const engineKeys: Record<string, I18nKey> = {
  api: "settings.engine.api",
  opencode: "settings.engine.opencode",
  codex: "settings.engine.codex",
  antigravity: "settings.engine.antigravity",
  claude: "settings.engine.claude",
  cursor: "settings.engine.cursor",
};

type Schedule = {
  fetch_interval_minutes: number;
  enabled: boolean;
  analysis_interval_hours: number;
  wake_enabled: boolean;
  wake_threshold: number;
  keep_days: number;
};
type NumberKey = Exclude<keyof Schedule, "enabled" | "wake_enabled">;
type ErrorState = null | { kind: "key"; key: I18nKey } | { kind: "raw"; text: string };

export function Settings({
  initial,
  hosts,
  updateHosts,
  online,
  openHosts,
  quick,
  reading,
  change,
  styleMode,
  theme,
  updateInfo,
  checkingUpdate,
  onCheckUpdate,
  onOpenUpdateModal,
  onIgnoreUpdate,
  onOpenRelease,
  close,
  saved,
  languageChanged,
}: AppearanceProps & {
  hosts: HostList;
  updateHosts: (s: HostList) => void;
  online: boolean;
  openHosts: boolean;
  quick: boolean;
  styleMode: "paper" | "sand" | "night";
  theme: (mode: "paper" | "sand" | "night") => void;
  updateInfo: UpdateState | null;
  checkingUpdate: boolean;
  onCheckUpdate: () => void;
  onOpenUpdateModal: () => void;
  onIgnoreUpdate: (version: string | null) => void;
  onOpenRelease: (url?: string) => void;
  initial: Config;
  close: () => void;
  saved: (c: Config) => void;
  languageChanged: (c: Config) => void;
}) {
  const { locale, isEn, setLocale, t, formatDate } = useI18n();
  const [form, set] = useState(initial);
  const [languageError, setLanguageError] = useState("");
  const dirtyRef = useRef(false);
  const [busy, wait] = useState(false);
  const [errorState, setErrorState] = useState<ErrorState>(null);
  const [picker, choose] = useState<ModelRole | null>(null);
  const [pickerState, setPickerState] = useState<"idle" | "loading" | "ready" | "error">("idle");
  const [pickerError, setPickerError] = useState<ErrorState>(null);
  const pickerSeq = useRef(0);
  const [list, models] = useState<string[]>([]);
  const [q, search] = useState("");
  const [section, select] = useState(openHosts ? 3 : 0);
  const targetHost = hosts.current === "local" ? t("common.localHost")
    : hosts.list.find((h) => h.id === hosts.current)?.name;
  const [hostBuild, setHostBuild] = useState<{version?: string; available?: boolean | null}>({});
  useEffect(() => {
    if (section !== 5) return;
    let active = true;
    setHostBuild({});
    window.radar.request("host-version", { latest: updateInfo?.latestVersion })
      .then((result) => { if (active) setHostBuild(result || {}); })
      .catch(() => {});
    return () => { active = false; };
  }, [section, hosts.current, online, updateInfo?.checkedAt, updateInfo?.latestVersion]);
  const [baseline, loaded] = useState<Schedule>();
  const [cadence, revise] = useState<Schedule>();
  const [scheduleError, notify] = useState("");
  const [scheduleState, setScheduleState] = useState<"idle" | "saving" | "saved">("idle");
  const [refresh, retry] = useState(0);

  function localizeServerError(raw: string): string {
    if (!raw || !isEn) return raw;
    const trimmed = raw.trim();
    if (trimmed === "需要 HTTPS 或本机回环地址")
      return t("settings.error.httpsOrLoopback");
    if (
      trimmed === "共享连接已由主机环境变量管理。" ||
      trimmed === "API 连接已由主机环境变量管理。"
    )
      return t("settings.error.managedByEnv");
    if (
      trimmed === "请先填写共享 API 地址。" ||
      trimmed === "请先填写 API 地址。"
    )
      return t("settings.error.needEndpoint");
    if (trimmed === "请先填写 API 地址和密钥。")
      return t("settings.error.needEndpointAndKey");
    if (trimmed === "不能同时保存和移除密钥。")
      return t("settings.error.clearAndSetConflict");
    if (trimmed === "请在主机设置 YOURRADAR_API_URL 和 YOURRADAR_API_KEY。")
      return t("settings.error.setHostEnv");
    if (trimmed === "GitHub 接口请求频率受限，请稍后重试或前往 Release 页面查看。")
      return t("update.error.rateLimited");
    const httpMatch = /^检查更新失败（HTTP (\d+)）$/.exec(trimmed);
    if (httpMatch)
      return t("update.error.httpStatus", { code: httpMatch[1] });
    if (trimmed === "无法解析 GitHub Release 数据")
      return t("update.error.parseFailed");
    if (trimmed === "GitHub Release 返回格式异常")
      return t("update.error.invalidFormat");
    if (trimmed === "当前离线或无法连接 GitHub，请稍后重试。")
      return t("update.status.offline");
    return raw;
  }

  function renderError(state: ErrorState): string {
    if (!state) return "";
    return state.kind === "key" ? t(state.key) : localizeServerError(state.text);
  }

  const error = renderError(errorState);
  const pickerErrorText = renderError(pickerError);

  function providerName(id: string, fallback: string, full = false): string {
    if (full && id === "hunyuan") return t("settings.provider.hunyuanFull");
    const key = providerKeys[id];
    return key ? t(key) : fallback;
  }

  function engineName(id: string): string {
    const key = engineKeys[id];
    return key ? t(key) : engines[id] || id;
  }

  function displayModelName(name: string): string {
    if (!name) return t("settings.models.selectModel");
    if (name === NATIVE_DEFAULT_MODEL) return t("settings.models.nativeDefault");
    return name;
  }

  useEffect(() => {
    if (section !== 4 || baseline) return;
    let live = true;
    notify("");
    control("schedule")
      .then((r) => {
        if (live) {
          loaded(r.values);
          revise(r.values);
        }
      })
      .catch((e) => {
        if (live) notify(message(e));
      });
    return () => {
      live = false;
    };
  }, [section, baseline, refresh]);

  async function persistSchedule(next: Schedule, base: Schedule) {
    if (JSON.stringify(next) === JSON.stringify(base)) return;
    if (
      !Number.isFinite(next.fetch_interval_minutes) ||
      next.fetch_interval_minutes < 1 ||
      !Number.isFinite(next.wake_threshold) ||
      next.wake_threshold < 1 ||
      !Number.isFinite(next.keep_days) ||
      next.keep_days < 0 ||
      (next.analysis_interval_hours !== 0 &&
        (!Number.isFinite(next.analysis_interval_hours) ||
          next.analysis_interval_hours < 0.5))
    )
      return;
    setScheduleState("saving");
    notify("");
    try {
      const { values } = await control("schedule", {
        original: base,
        values: next,
      });
      loaded(values);
      revise(values);
      setScheduleState("saved");
    } catch (e) {
      setScheduleState("idle");
      notify(message(e));
    }
  }

  function updateSchedule(patch: Partial<Schedule>, immediate = false) {
    if (!cadence || !baseline) return;
    const next = { ...cadence, ...patch };
    revise(next);
    notify("");
    if (immediate) void persistSchedule(next, baseline);
  }

  useEffect(() => {
    if (
      !cadence ||
      !baseline ||
      JSON.stringify(cadence) === JSON.stringify(baseline)
    )
      return;
    const tmr = setTimeout(() => void persistSchedule(cadence, baseline), 500);
    return () => clearTimeout(tmr);
  }, [cadence, baseline]);

  const numberField = (
    key: NumberKey,
    label: string,
    unit: string,
    min = 1,
    prefix = "",
  ) =>
    cadence && (
      <div className="interval-field">
        {prefix && <span className="unit-prefix">{prefix}</span>}
        <input
          type="number"
          min={min}
          required
          step={min === 0.5 ? "any" : 1}
          name={key}
          aria-label={label}
          value={Number.isFinite(cadence[key]) ? cadence[key] : ""}
          onChange={(e) => updateSchedule({ [key]: e.target.valueAsNumber })}
          onBlur={() => cadence && baseline && void persistSchedule(cadence, baseline)}
        />
        <span className="unit-suffix">{unit}</span>
      </div>
    );

  const [installed, detected] = useState<Record<string, boolean>>({});
  const [instances, setInstances] = useState<NativeInstance[]>([]);
  const [detectState, setDetectState] = useState<"idle" | "checking" | "error">("idle");
  const [custom, customize] = useState(false);

  async function detect() {
    setDetectState("checking");
    try {
      const data = await control("agents");
      detected(data?.installed || {});
      setInstances(Array.isArray(data?.instances) ? data.instances : []);
      setDetectState("idle");
    } catch {
      setDetectState("error");
    }
  }

  useEffect(() => {
    if (section === 0) void detect();
  }, [section]);

  const install: Record<string, string> = {
    opencode: "https://opencode.ai/docs/",
    codex: "https://developers.openai.com/codex/cli/",
    claude: "https://code.claude.com/docs/en/quickstart",
    cursor: "https://cursor.com/docs/cli/installation",
    antigravity:
      "https://antigravity.google/docs/getting-started/?app=antigravity&tab=cli",
  };

  const labels = {
    triage: t("settings.models.triage"),
    agent: t("settings.models.agent"),
  };
  const local = form.engine !== "api";
  const patch = (updates: Partial<Config>) => {
    dirtyRef.current = true;
    set((v) => ({ ...v, ...updates }));
    setErrorState(null);
  };

  function closePicker() {
    ++pickerSeq.current;
    choose(null);
    setPickerState("idle");
    setPickerError(null);
  }

  async function fetchModels(k: ModelRole, force = false) {
    const reqId = ++pickerSeq.current;
    const apiState = getRoleApiState(form, initial, k);
    const cacheKey = modelCacheKey({
      scope: scopeKey("models"),
      role: k,
      engine: form.engine,
      nativeId: form.nativeId || "",
      endpoint: apiState.endpoint,
      key: apiState.key,
      sameEndpoint: apiState.sameEndpoint,
      hasKey: apiState.hasKey,
      clearKey: apiState.clearKey,
    });
    if (!force) {
      const cached = modelCatalogCache.get(cacheKey);
      if (cached) {
        models(cached.models);
        setPickerError(null);
        setPickerState("ready");
        return;
      }
    }
    setPickerState("loading");
    setPickerError(null);
    models([]);
    try {
      const isNative = k === "agent" && form.engine !== "api";
      const data = isNative
        ? await control("native", {
            engine: form.engine,
            nativeId: form.nativeId || "",
          })
        : await control("models", buildModelsRequest(form, initial, k));
      if (reqId !== pickerSeq.current) return;
      const nextModels: string[] = Array.isArray(data?.models)
        ? [...data.models]
        : [];
      if (!nextModels.length && isNative && installed[form.engine]) {
        nextModels.push(NATIVE_DEFAULT_MODEL);
      }
      if (!nextModels.length) {
        setPickerError({ kind: "key", key: "settings.models.noModelsFound" });
        setPickerState("error");
        return;
      }
      modelCatalogCache.set(cacheKey, {
        models: nextModels,
        efforts: data?.efforts,
      });
      models(nextModels);
      setPickerState("ready");
    } catch (e) {
      if (reqId !== pickerSeq.current) return;
      setPickerError({ kind: "raw", text: message(e) });
      setPickerState("error");
    }
  }

  function openPicker(k: ModelRole) {
    setErrorState(null);
    search("");
    choose(k);
    void fetchModels(k, false);
  }

  async function save(targetRole: ModelRole) {
    const built = buildSavePayload(form, initial, targetRole);
    if (!built.ok) {
      setErrorState({
        kind: "key",
        key:
          built.errorKey === "reenterKey"
            ? "settings.models.reenterKey"
            : "settings.error.legacyTriageUnsupported",
      });
      return;
    }
    wait(true);
    try {
      saved(await control("save", built.payload));
    } catch (e) {
      setErrorState({ kind: "raw", text: message(e) });
    } finally {
      wait(false);
    }
  }

  function field(k: ModelRole) {
    return (
      <div className="settingRow">
        <div style={{ whiteSpace: "normal", minWidth: 146, flexShrink: 0 }}>
          <strong>{labels[k]}</strong>
          <small>
            {k === "triage"
              ? t("settings.models.triageFieldDesc")
              : local
                ? t("settings.models.agentLocalDesc")
                : t("settings.models.agentApiDesc")}
          </small>
        </div>
        <button
          className="model-trigger"
          title={t("settings.models.selectRole", { role: labels[k] })}
          onClick={() => openPicker(k)}
        >
          <b>{displayModelName(form[k])}</b>
          <ChevronsUpDown />
        </button>
      </div>
    );
  }

  function findProvider(endpoint: string, isCustom = false) {
    if (isCustom) return providers.at(-1);
    const ep = normEndpoint(endpoint);
    return (
      providers.find(([, , url]) => url && ep === url) ||
      (ep ? providers.at(-1) : undefined)
    );
  }

  const navItems = [
    { id: 0, icon: Cpu, label: t("settings.nav.models"), title: t("settings.nav.models") },
    { id: 2, icon: Palette, label: t("settings.nav.appearance"), title: t("settings.nav.appearance") },
    { id: 4, icon: Clock3, label: t("settings.nav.schedule"), title: t("settings.nav.scheduleTitle") },
    { id: 3, icon: Server, label: t("settings.nav.hosts"), title: t("settings.nav.hosts") },
    { id: 5, icon: ArrowUpCircle, label: t("settings.nav.updates"), title: t("settings.nav.updatesTitle") },
  ] as const;

  const matches = list.filter((m) => {
    const query = q.trim().toLowerCase();
    if (!query) return true;
    return (
      m.toLowerCase().includes(query) ||
      displayModelName(m).toLowerCase().includes(query)
    );
  });

  const compact = quick;
  const [role, which] = useState<ModelRole | null>(quick ? "agent" : null);
  const [snapshot, snap] = useState(initial);
  useEffect(() => {
    if (!dirtyRef.current) {
      set(initial);
      snap(initial);
    }
  }, [initial]);
  useEffect(() => {
    if (openHosts) {
      which(null);
      select(3);
    }
  }, [openHosts]);

  const activeRole: ModelRole = role || "agent";
  const roleApi = getRoleApiState(form, initial, activeRole);
  const roleProvider = findProvider(roleApi.endpoint, custom);
  const isAgent = role === "agent";
  const viaApi = !isAgent || !local;
  const engineInstances = local ? getEngineInstances(instances, form.engine) : [];
  const activeInstanceId = resolveActiveInstanceId(form.nativeId, engineInstances);
  const instanceOptions = engineInstances.map((inst) => ({
    id: inst.id,
    name: inst.label || inst.id || t("settings.engine.defaultInstance"),
  }));
  if (
    activeInstanceId &&
    engineInstances.length > 1 &&
    !engineInstances.some((inst) => inst.id === activeInstanceId)
  ) {
    instanceOptions.unshift({ id: activeInstanceId, name: activeInstanceId });
  }

  const providerForm = (
    <>
      {" "}
      <div className="providers">
        {providers.map(([pid, rawLabel, address]) => {
          const shortName = providerName(pid, rawLabel);
          const fullName = providerName(pid, rawLabel, true);
          return (
            <button
              key={pid}
              title={fullName}
              disabled={roleApi.managed}
              className={roleProvider?.[0] === pid ? "active" : ""}
              onClick={() => {
                customize(pid === "custom");
                if (address !== roleApi.endpoint)
                  patch(
                    patchRoleApi(activeRole, {
                      endpoint: address,
                      key: "",
                      clearKey: false,
                    }),
                  );
              }}
            >
              <ProviderIcon id={pid} />
              <span style={{ overflow: "hidden", textOverflow: "ellipsis", minWidth: 0 }}>
                {shortName}
              </span>
            </button>
          );
        })}
      </div>
      <label>
        {t("settings.api.endpointLabel")}
        <input
          placeholder={t("settings.api.endpointPlaceholder")}
          spellCheck={false}
          autoComplete="off"
          disabled={roleApi.managed}
          value={roleApi.endpoint}
          onChange={(e) =>
            patch(
              patchRoleApi(activeRole, {
                endpoint: e.target.value,
                key: "",
                clearKey: false,
              }),
            )
          }
        />
      </label>
      {roleProvider && ["qwen", "doubao", "hunyuan", "kimi", "glm", "siliconflow"].includes(roleProvider[0]) && (
        <small>{t("settings.api.region")}</small>
      )}
      <label>
        <span className="key-heading" style={{ flexWrap: "wrap" }}>
          {t("settings.api.keyLabel")}
          {roleApi.hasKey &&
            !roleApi.clearKey &&
            roleApi.sameEndpoint &&
            !roleApi.key && (
              <small className="ok-label">{t("settings.api.keySaved")}</small>
            )}
          {roleProvider && sites[roleProvider[0]] && (
            <button
              type="button"
              onClick={(e) => {
                e.preventDefault();
                void window.radar.open(sites[roleProvider[0]]);
              }}
            >
              {t("settings.api.getKey", {
                provider: providerName(roleProvider[0], roleProvider[1], true),
              })}{" "}
              <ArrowUpRight />
            </button>
          )}
        </span>
        <input
          type="password"
          spellCheck={false}
          disabled={roleApi.managed}
          autoComplete="off"
          placeholder={
            roleApi.managed
              ? t("settings.api.keyManagedPlaceholder")
              : roleApi.hasKey && roleApi.sameEndpoint
                ? t("settings.api.keySavedPlaceholder")
                : t("settings.api.keyEmptyPlaceholder")
          }
          value={roleApi.key}
          onChange={(e) =>
            patch(
              patchRoleApi(activeRole, {
                key: e.target.value,
                clearKey: false,
              }),
            )
          }
        />
      </label>
      {roleApi.hasKey && !roleApi.managed && (
        <button
          className="warning"
          onClick={() =>
            patch(
              patchRoleApi(activeRole, {
                clearKey: !roleApi.clearKey,
                key: "",
              }),
            )
          }
        >
          {roleApi.clearKey
            ? t("settings.api.removeKeyUndo")
            : t("settings.api.removeKey")}
        </button>
      )}
    </>
  );

  const pickerBox = picker && (
    <Modal small label={labels[picker]} close={closePicker}>
      <header>
        <button title={t("settings.common.back")} onClick={closePicker}>
          <ArrowLeft />
        </button>
        <h2>{t("settings.models.selectRole", { role: labels[picker] })}</h2>
        <span className="grow" />
        <button
          title={t("settings.models.refreshList")}
          aria-label={t("settings.models.refreshList")}
          disabled={pickerState === "loading"}
          onClick={() => void fetchModels(picker, true)}
        >
          <RefreshCw className={pickerState === "loading" ? "spin" : ""} />
        </button>
        <button title={t("settings.common.close")} onClick={closePicker}>
          <X />
        </button>
      </header>
      <div className="dialogBody">
        {pickerState === "loading" ? (
          <div style={{ padding: "18px 4px" }}>
            <small>{t("settings.models.loadingModels")}</small>
          </div>
        ) : pickerState === "error" ? (
          <div
            style={{
              display: "flex",
              flexDirection: "column",
              gap: 12,
              alignItems: "flex-start",
              padding: "12px 4px",
            }}
          >
            <small className="warning">
              {pickerErrorText || t("settings.models.loadFailed")}
            </small>
            <button
              type="button"
              onClick={() => void fetchModels(picker, true)}
            >
              <RefreshCw />
              {t("settings.models.retry")}
            </button>
          </div>
        ) : (
          <>
            <input
              data-focus
              type="search"
              spellCheck={false}
              placeholder={t("settings.models.searchPlaceholder")}
              value={q}
              onChange={(e) => search(e.target.value)}
            />
            <div className="choices">
              {matches.map((m) => {
                const shown = displayModelName(m);
                return (
                  <button
                    key={m}
                    title={shown}
                    onClick={() => {
                      patch({ [picker]: m });
                      closePicker();
                    }}
                  >
                    <b>{shown}</b>
                    {form[picker] === m ? <Check /> : null}
                  </button>
                );
              })}
              {!matches.length && <small>{t("settings.models.noMatches")}</small>}
            </div>
          </>
        )}
      </div>
    </Modal>
  );

  const idName = (k: ModelRole) => {
    if (k === "agent" && local) {
      return formatInstanceLabel(
        form.engine,
        form.nativeId,
        instances,
        engineName(form.engine),
        t("settings.engine.defaultInstance"),
      );
    }
    const kApi = getRoleApiState(form, initial, k);
    const kProvider = findProvider(kApi.endpoint);
    return kProvider
      ? providerName(kProvider[0], kProvider[1], true)
      : t("settings.models.apiConnection");
  };

  function start(k: ModelRole) {
    dirtyRef.current = false;
    snap(form);
    customize(false);
    which(k);
    setErrorState(null);
  }

  function back() {
    if (compact) close();
    else {
      dirtyRef.current = false;
      set(snapshot);
      customize(false);
      which(null);
      setErrorState(null);
    }
  }

  const detectStatusText =
    detectState === "checking"
      ? t("settings.engine.checking")
      : detectState === "error"
        ? t("settings.engine.checkFailed")
        : "";

  const configBox = role && (
    <Modal label={labels[role]} close={back}>
      <header>
        <button onClick={back} title={t("settings.common.back")}>
          <ArrowLeft />
        </button>
        <h2>{labels[role]}</h2>
        <span className="grow" />
        <button title={t("settings.common.close")} onClick={back}>
          <X />
        </button>
      </header>
      <div className="dialogBody roleEditor">
        <fieldset disabled={busy}>
          {isAgent && (
            <>
              <div className="engine-tabs">
                {[false, true].map((native) => (
                  <button
                    className={local === native ? "active" : ""}
                    key={String(native)}
                    onClick={() => {
                      const nextEngine = native
                        ? initial.engine === "api"
                          ? "opencode"
                          : initial.engine
                        : "api";
                      if (native !== local) {
                        const updates = switchNativeEngine(form, initial, nextEngine);
                        if (updates) patch(updates);
                      }
                    }}
                  >
                    {native ? <Cpu /> : <KeyRound />}
                    {native
                      ? t("settings.engine.hostAgents")
                      : t("settings.engine.api")}
                  </button>
                ))}
              </div>
              <div className="engine-info" style={{ flexWrap: "wrap" }}>
                <small>
                  {detectStatusText ||
                    (local
                      ? t("settings.engine.localHint")
                      : installed.opencode
                        ? t("settings.engine.opencodeDetected")
                        : t("settings.engine.opencodeRequired"))}
                </small>
                {!local && installed.opencode === false && (
                  <button onClick={() => window.radar.open(install.opencode)}>
                    {t("settings.engine.installOpenCode")} <ArrowUpRight />
                  </button>
                )}
                <span className="grow" />
                <button disabled={detectState === "checking"} onClick={detect}>
                  <RefreshCw />
                  {t("settings.engine.recheck")}
                </button>
              </div>
              {local && (
                <div className="engine-list">
                  {Object.entries(engines)
                    .filter(([k]) => k !== "api")
                    .map(([k]) => (
                      <button
                        key={k}
                        className={form.engine === k ? "active" : ""}
                        disabled={detectState !== "idle"}
                        onClick={() => {
                          if (!installed[k]) {
                            void window.radar.open(install[k]);
                            return;
                          }
                          const updates = switchNativeEngine(form, initial, k);
                          if (updates) patch(updates);
                        }}
                      >
                        <span>{engineName(k)}</span>
                        <span className="grow" />
                        {installed[k] ? (
                          <small className="ok-label">
                            {t("settings.engine.installed")}
                          </small>
                        ) : (
                          <small>
                            {detectState === "checking" ? (
                              t("settings.engine.checking")
                            ) : detectState === "error" ? (
                              t("settings.engine.unknown")
                            ) : (
                              <>
                                {t("settings.engine.notFoundInstall")}{" "}
                                <Download />
                              </>
                            )}
                          </small>
                        )}
                        {installed[k] && form.engine === k && <Check />}
                      </button>
                    ))}
                </div>
              )}
              {local && engineInstances.length > 1 && (
                <div className="settingRow">
                  <div style={{ whiteSpace: "normal", minWidth: 146, flexShrink: 0 }}>
                    <strong>{t("settings.engine.instanceLabel")}</strong>
                    <small>{t("settings.engine.instanceDesc")}</small>
                  </div>
                  <Choice
                    label={t("settings.engine.instanceLabel")}
                    value={activeInstanceId}
                    options={instanceOptions}
                    change={(nextId) => {
                      const updates = switchNativeInstance(
                        form,
                        initial,
                        nextId,
                        engineInstances,
                      );
                      if (updates) patch(updates);
                    }}
                  />
                </div>
              )}
            </>
          )}
          {viaApi ? (
            <>
              <small>{t("settings.engine.independentApiNote")}</small>
              {providerForm}
            </>
          ) : (
            <small>
              {t("settings.engine.nativeLoginNote", {
                engine: engineName(form.engine),
              })}
            </small>
          )}
          <div className="modelField">{field(role)}</div>
        </fieldset>
      </div>
      <footer>
        <small className="warning">{error}</small>
        <span className="grow" />
        <button onClick={back}>{t("settings.common.cancel")}</button>
        <button
          className="primary"
          disabled={
            busy ||
            !form[role] ||
            (isAgent && installed[local ? form.engine : "opencode"] === false)
          }
          onClick={() => void save(role)}
        >
          {t("settings.models.saveSettings")}
        </button>
      </footer>
      {pickerBox}
    </Modal>
  );

  if (role) return configBox;

  const scheduleNoteText =
    scheduleState === "saving"
      ? t("settings.schedule.saving")
      : scheduleState === "saved"
        ? t("settings.schedule.saved")
        : "";

  const checkedTimeText = updateInfo?.checkedAt
    ? new Intl.DateTimeFormat(locale, {
        month: isEn ? "short" : "numeric",
        day: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      }).format(new Date(updateInfo.checkedAt))
    : "";

  const updateBadgeText =
    updateInfo?.status === "update-available"
      ? t("update.badge.available", {
          version: updateInfo.latestVersion || "",
        })
      : updateInfo?.status === "ignored"
        ? t("update.badge.ignored", {
            version: updateInfo.latestVersion || "",
          })
        : updateInfo?.status === "up-to-date"
          ? t("update.badge.upToDate")
          : updateInfo?.status === "no-release"
            ? t("update.badge.noRelease")
            : updateInfo?.status === "offline"
              ? t("update.badge.offline")
              : updateInfo?.status === "error"
                ? t("update.badge.error")
                : t("update.badge.idle");

  const updateStatusText =
    updateInfo?.status === "update-available"
      ? t("update.status.available", {
          version: updateInfo.latestVersion || "",
        })
      : updateInfo?.status === "ignored"
        ? t("update.status.ignored", {
            version: updateInfo.latestVersion || "",
          })
        : updateInfo?.status === "up-to-date"
          ? t("update.status.upToDate", {
              tag: updateInfo.tagName || "v" + updateInfo.currentVersion,
            })
          : updateInfo?.status === "no-release"
            ? t("update.status.noRelease")
            : updateInfo?.status === "offline"
              ? (updateInfo.error && localizeServerError(updateInfo.error)) ||
                t("update.status.offline")
              : updateInfo?.status === "error"
                ? (updateInfo.error && localizeServerError(updateInfo.error)) ||
                  t("update.status.error")
                : t("update.status.idle");

  return (
    <Modal label={t("settings.title")} close={close}>
      <header>
        <h2>{t("settings.title")}</h2>
        {targetHost && <small title={targetHost} style={{overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap", maxWidth: "45%"}}>
          {t("settings.hostTarget", { name: targetHost })}
        </small>}
        <span className="grow" />
        <div
          className="seg"
          role="group"
          aria-label={t("settings.language.label")}
          title={t("settings.language.hint")}
          data-testid="settings-lang-header"
          style={{
            margin: 0,
            padding: 3,
            gap: 2,
            flex: "none",
            width: "auto",
          }}
        >
          <Globe
            aria-hidden="true"
            style={{
              width: 15,
              height: 15,
              marginLeft: 7,
              marginRight: 4,
              color: "var(--muted)",
              flex: "none",
            }}
          />
          {LOCALES.map((item) => (
            <button
              key={item.locale}
              type="button"
              aria-pressed={locale === item.locale}
              className={locale === item.locale ? "active" : ""}
              style={{
                flex: "none",
                width: "auto",
                height: 28,
                padding: "0 10px",
                fontSize: 13,
                minHeight: 28,
              }}
              onClick={() => setLocale(item.locale)}
            >
              {item.label}
            </button>
          ))}
        </div>
        <button
          title={t("settings.common.close")}
          aria-label={t("settings.common.close")}
          onClick={close}
        >
          <X />
        </button>
      </header>
      <div className="settingLayout">
        {!compact && (
          <div className="settingNav">
            {navItems.map(({ id: tabId, icon: Icon, label, title }) => (
              <button
                key={tabId}
                title={title}
                className={section === tabId ? "active" : ""}
                style={isEn ? { fontSize: 15, gap: 10, paddingInline: 11 } : undefined}
                onClick={() => select(tabId)}
              >
                <Icon />
                <span style={{ overflow: "hidden", textOverflow: "ellipsis", minWidth: 0 }}>
                  {label}
                </span>
                {tabId === 5 && updateInfo?.status === "update-available" && (
                  <i
                    className="update-dot"
                    aria-label={t("settings.nav.updateAvailableAria")}
                  />
                )}
              </button>
            ))}
          </div>
        )}
        <div className="dialogBody" key={section}>
          <fieldset disabled={busy}>
            {section === 4 && (
              <div className="cadence">
                <div className="cadence-head">
                  <h3>{t("settings.schedule.title")}</h3>
                  {scheduleError ? (
                    <small className="warning">
                      {localizeServerError(scheduleError)}
                    </small>
                  ) : (
                    scheduleNoteText && (
                      <small className="saved-tag">{scheduleNoteText}</small>
                    )
                  )}
                </div>
                {cadence ? (
                  <>
                    <div className="cadence-row" style={{ flexWrap: "wrap" }}>
                      <div>
                        <strong>{t("settings.schedule.triageTitle")}</strong>
                        <small>
                          {cadence.enabled
                            ? t("settings.schedule.triageEnabledDesc")
                            : t("settings.schedule.triagePausedDesc")}
                        </small>
                      </div>
                      <div className="cadence-controls">
                        {cadence.enabled &&
                          numberField(
                            "fetch_interval_minutes",
                            t("settings.schedule.triageInterval"),
                            t("settings.schedule.unitMinutes"),
                            1,
                            t("settings.schedule.prefixEvery"),
                          )}
                        <button
                          type="button"
                          className="cadence-switch"
                          role="switch"
                          aria-label={t("settings.schedule.triageTitle")}
                          aria-checked={cadence.enabled}
                          onClick={() =>
                            updateSchedule({ enabled: !cadence.enabled }, true)
                          }
                        />
                      </div>
                    </div>
                    {cadence.enabled && <div className="cadence-row" style={{ flexWrap: "wrap" }}>
                      <div>
                        <strong>{t("settings.schedule.analysisTitle")}</strong>
                        <small>
                          {!cadence.wake_enabled
                            ? t("settings.schedule.analysisOffDesc")
                            : cadence.analysis_interval_hours
                              ? t("settings.schedule.analysisFixedDesc")
                              : t("settings.schedule.analysisEventsDesc")}
                        </small>
                      </div>
                      <div className="cadence-controls" style={{ flexWrap: "wrap" }}>
                        {cadence.wake_enabled &&
                          (cadence.analysis_interval_hours
                            ? numberField(
                                "analysis_interval_hours",
                                t("settings.schedule.analysisInterval"),
                                t("settings.schedule.unitHours"),
                                0.5,
                                t("settings.schedule.prefixEvery"),
                              )
                            : numberField(
                                "wake_threshold",
                                t("settings.schedule.wakeThreshold"),
                                t("settings.schedule.unitItems"),
                                1,
                                t("settings.schedule.prefixAt"),
                              ))}
                        <Choice
                          label={t("settings.schedule.analysisMode")}
                          value={
                            !cadence.wake_enabled
                              ? "off"
                              : cadence.analysis_interval_hours
                                ? "fixed"
                                : "events"
                          }
                          options={[
                            {
                              id: "events",
                              name: t("settings.schedule.modeEvents"),
                            },
                            {
                              id: "fixed",
                              name: t("settings.schedule.modeFixed"),
                            },
                            {
                              id: "off",
                              name: t("settings.schedule.modeOff"),
                            },
                          ]}
                          change={(v) =>
                            updateSchedule(
                              {
                                wake_enabled: v !== "off",
                                analysis_interval_hours:
                                  v === "fixed"
                                    ? cadence.analysis_interval_hours || 12
                                    : 0,
                              },
                              true,
                            )
                          }
                        />
                      </div>
                    </div>}
                    <div className="cadence-row" style={{ flexWrap: "wrap" }}>
                      <div>
                        <strong>{t("settings.schedule.retentionTitle")}</strong>
                        <small>{t("settings.schedule.retentionDesc")}</small>
                      </div>
                      <div className="cadence-controls">
                        {numberField(
                          "keep_days",
                          t("settings.schedule.retentionAria"),
                          t("settings.schedule.unitDays"),
                          0,
                        )}
                      </div>
                    </div>
                    <div className="cadence-note">
                      {t("settings.schedule.notePrefix")}
                      <code>TRIAGE_CONFIG.json</code>
                      {t("settings.schedule.noteSuffix")}
                    </div>
                  </>
                ) : (
                  !scheduleError && <small>{t("settings.common.loading")}</small>
                )}
                {scheduleError && (
                  <button
                    type="button"
                    onClick={() => {
                      loaded(undefined);
                      revise(undefined);
                      retry((n) => n + 1);
                    }}
                  >
                    <RefreshCw />
                    {t("settings.common.reload")}
                  </button>
                )}
              </div>
            )}
            {section === 3 && (
              <Hosts state={hosts} update={updateHosts} online={online} />
            )}
            {section === 0 && (
              <>
                <h3>{t("settings.models.title")}</h3>
                <small>{t("settings.models.subtitle")}</small>
                <div className="host-language">
                  <div className="actions">
                    <strong>{t("settings.content.title")}</strong>
                    <span className="grow" />
                    {initial.contentLanguage && contentLanguages.map((language) => (
                      <button type="button" key={language}
                        disabled={busy || !online}
                        aria-pressed={initial.contentLanguage === language}
                        className={initial.contentLanguage === language ? "active" : ""}
                        onClick={async () => {
                          if (language === initial.contentLanguage && initial.contentLanguageExplicit) return;
                          setLanguageError("");
                          wait(true);
                          try {
                            const next = await control("language", { contentLanguage: language });
                            if (next.contentLanguage !== language) throw Error(t("settings.content.legacy"));
                            languageChanged(next);
                          } catch (e) {
                            setLanguageError(message(e));
                          } finally {
                            wait(false);
                          }
                        }}
                      >{t(language === "zh" ? "settings.content.zh" : "settings.content.en")}</button>
                    ))}
                  </div>
                  <small>{t(initial.contentLanguage ? "settings.content.hint" : "settings.content.legacy")}</small>
                  {languageError && <p className="issue" role="alert">{languageError}</p>}
                </div>
                <div className="roleList">
                  {(["agent", "triage"] as const).map((k) => {
                    const kApi = getRoleApiState(form, initial, k);
                    const kProvider = findProvider(kApi.endpoint);
                    return (
                      <button
                        className="roleCard"
                        key={k}
                        title={t("settings.models.configureRole", {
                          role: labels[k],
                        })}
                        onClick={() => start(k)}
                      >
                        <div className="roleMark">
                          {(k === "triage" || !local) && kProvider ? (
                            <ProviderIcon id={kProvider[0]} />
                          ) : k === "agent" ? (
                            <MessageCircle />
                          ) : (
                            <ListFilter />
                          )}
                        </div>
                        <div style={{ whiteSpace: "normal", minWidth: 0 }}>
                          <strong>{labels[k]}</strong>
                          <small>
                            {k === "agent"
                              ? t("settings.models.agentSummary")
                              : t("settings.models.triageSummary")}
                          </small>
                        </div>
                        <div className="roleName">
                          <b>{displayModelName(form[k])}</b>
                          <small>{idName(k)}</small>
                        </div>
                        <ChevronRight />
                      </button>
                    );
                  })}
                </div>
                </>
            )}
            {section === 2 && (
              <>
                <h3>{t("settings.appearance.theme")}</h3>
                <div className="style-options">
                  {(["paper", "sand", "night"] as const).map(mode => (
                    <button type="button" key={mode} data-swatch={mode}
                      aria-pressed={styleMode === mode} onClick={() => theme(mode)}>
                      <span className="style-sample" aria-hidden="true">
                        <b>Aa</b><i /><i /><i />
                      </span>
                      <span>{t(mode === "paper" ? "settings.appearance.light" :
                        mode === "sand" ? "settings.appearance.sand" : "settings.appearance.dark")}</span>
                    </button>
                  ))}
                </div>
                <Appearance reading={reading} change={change} />
                <div className="sample">{t("settings.appearance.sample")}</div>
              </>
            )}
            {section === 5 && (
              <div className="update-panel">
                <h3>{t("update.title")}</h3>
                <div className="update-summary" style={{ flexWrap: "wrap" }}>
                  <div>
                    <strong>{t("update.desktopApp")}</strong>
                    <small>
                      {t("update.summaryMeta", {
                        version: updateInfo?.currentVersion || "—",
                      })}
                    </small>
                  </div>
                  <span
                    className={
                      "update-badge " + (updateInfo?.status || "idle")
                    }
                  >
                    {updateBadgeText}
                  </span>
                </div>
                <div className="update-summary" style={{ flexWrap: "wrap" }}>
                  <div>
                    <strong>{t("update.hostApp", { name: targetHost || "—" })}</strong>
                    <small>{hostBuild.version ? "v" + hostBuild.version : t("update.hostUnknown")}</small>
                  </div>
                  {hostBuild.available != null && (
                    <span className={"update-badge " + (hostBuild.available ? "update-available" : "up-to-date")}>
                      {hostBuild.available ? t("update.badge.available", {version: updateInfo?.latestVersion || ""})
                        : t("update.badge.upToDate")}
                    </span>
                  )}
                </div>
                <p className="update-status-text" role="status">
                  {updateStatusText}
                </p>
                {!!checkedTimeText && (
                  <small className="update-checked-at">
                    {t("update.lastChecked", { time: checkedTimeText })}
                    {updateInfo?.cached ? t("update.cachedSuffix") : ""}
                  </small>
                )}
                {updateInfo?.latestVersion &&
                  (updateInfo.status === "update-available" ||
                    updateInfo.status === "ignored") && (
                    <div className="update-card">
                      <div className="update-card-head">
                        <strong>
                          {updateInfo.releaseName ||
                            `v${updateInfo.latestVersion}`}
                        </strong>
                        {updateInfo.publishedAt && (
                          <small>
                            {t("update.publishedAt", {
                              date: formatDate(updateInfo.publishedAt),
                            })}
                          </small>
                        )}
                      </div>
                      {updateInfo.releaseNotes && (() => {
                        const rawNotes = releaseSection(updateInfo.releaseNotes, isEn)
                          .replace(/^#{1,6}\s+/gm, "")
                          .trim();
                        const cleaned =
                          isEn && rawNotes.endsWith(ZH_TRUNCATED_NOTE_SUFFIX)
                            ? rawNotes.slice(0, -ZH_TRUNCATED_NOTE_SUFFIX.length) +
                              t("update.modal.truncatedSuffix")
                            : rawNotes;
                        return (
                          <p className="update-snippet">
                            {cleaned.slice(0, 220)}
                            {cleaned.length > 220 ? "…" : ""}
                          </p>
                        );
                      })()}
                      <div className="actions update-card-actions">
                        <button
                          type="button"
                          className="primary"
                          onClick={() => onOpenRelease(updateInfo.releaseUrl)}
                        >
                          <ExternalLink />
                          {t("update.openRelease")}
                        </button>
                        <button type="button" onClick={onOpenUpdateModal}>
                          {t("update.viewNotes")}
                        </button>
                        {updateInfo.ignored && (
                          <button
                            type="button"
                            onClick={() => onIgnoreUpdate(null)}
                          >
                            {t("update.unignore")}
                          </button>
                        )}
                      </div>
                    </div>
                  )}
                <div className="actions update-actions">
                  <button
                    type="button"
                    disabled={checkingUpdate}
                    onClick={onCheckUpdate}
                  >
                    <RefreshCw className={checkingUpdate ? "spin" : ""} />
                    {checkingUpdate
                      ? t("update.checking")
                      : t("update.checkNow")}
                  </button>
                  <button
                    type="button"
                    onClick={() => onOpenRelease(updateInfo?.releaseUrl)}
                  >
                    <ExternalLink />
                    {t("update.openGithubReleases")}
                  </button>
                </div>
                <div className="cadence-note">
                  {t("update.sourcePolicyPrefix")}
                  <code>github.com/artist123487654/Rovin</code>
                  {t(window.radar.installed ? "update.installedPolicy" : "update.sourcePolicySuffix")}
                </div>
              </div>
            )}
          </fieldset>
        </div>
      </div>
    </Modal>
  );
}
