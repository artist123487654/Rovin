export type ModelRole = "agent" | "triage";

export interface NativeInstance {
  engine: string;
  id: string;
  label: string;
}

export interface ConfigShape {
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

export interface RoleApiState {
  endpoint: string;
  key: string;
  hasKey: boolean;
  clearKey: boolean;
  managed: boolean;
  initialEndpoint: string;
  initialHasKey: boolean;
  sameEndpoint: boolean;
}

export interface ModelCatalogCacheEntry {
  models: string[];
  efforts?: Record<string, string[]>;
  cachedAt: number;
}

export const NATIVE_DEFAULT_MODEL = "使用原生默认模型";

export function normEndpoint(url?: string): string {
  return (url || "").trim().replace(/\/+$/, "");
}

export function supportsIndependentTriage(cfg: Partial<ConfigShape>): boolean {
  return (
    cfg.triageEndpoint !== undefined ||
    cfg.triageHasKey !== undefined ||
    cfg.triageManaged !== undefined
  );
}

export function getRoleApiState(
  form: ConfigShape,
  initial: ConfigShape,
  role: ModelRole,
): RoleApiState {
  if (role === "agent") {
    const endpoint = form.endpoint || "";
    const initialEndpoint = initial.endpoint || "";
    return {
      endpoint,
      key: form.key || "",
      hasKey: !!form.hasKey,
      clearKey: !!form.clearKey,
      managed: !!form.managed,
      initialEndpoint,
      initialHasKey: !!initial.hasKey,
      sameEndpoint: normEndpoint(endpoint) === normEndpoint(initialEndpoint),
    };
  }
  const independent = supportsIndependentTriage(initial);
  const endpoint =
    form.triageEndpoint !== undefined
      ? form.triageEndpoint
      : independent
        ? ""
        : form.endpoint || "";
  const initialEndpoint = independent
    ? initial.triageEndpoint || ""
    : initial.endpoint || "";
  const hasKey =
    form.triageHasKey !== undefined
      ? !!form.triageHasKey
      : independent
        ? false
        : !!form.hasKey;
  const initialHasKey = independent ? !!initial.triageHasKey : !!initial.hasKey;
  const managed =
    form.triageManaged !== undefined
      ? !!form.triageManaged
      : independent
        ? false
        : !!form.managed;
  return {
    endpoint,
    // Never fall back to agent's form.key or form.clearKey.
    key: form.triageKey || "",
    hasKey,
    clearKey: !!form.clearTriageKey,
    managed,
    initialEndpoint,
    initialHasKey,
    sameEndpoint: normEndpoint(endpoint) === normEndpoint(initialEndpoint),
  };
}

export function patchRoleApi(
  role: ModelRole,
  updates: { endpoint?: string; key?: string; clearKey?: boolean },
): Partial<ConfigShape> {
  if (role === "agent") {
    const out: Partial<ConfigShape> = {};
    if (updates.endpoint !== undefined) out.endpoint = updates.endpoint;
    if (updates.key !== undefined) out.key = updates.key;
    if (updates.clearKey !== undefined) out.clearKey = updates.clearKey;
    return out;
  }
  const out: Partial<ConfigShape> = {};
  if (updates.endpoint !== undefined) out.triageEndpoint = updates.endpoint;
  if (updates.key !== undefined) out.triageKey = updates.key;
  if (updates.clearKey !== undefined) out.clearTriageKey = updates.clearKey;
  return out;
}

export function buildModelsRequest(
  form: ConfigShape,
  initial: ConfigShape,
  role: ModelRole,
): { endpoint: string; key: string; role: ModelRole } {
  const apiState = getRoleApiState(form, initial, role);
  return {
    endpoint: apiState.endpoint,
    key: apiState.key,
    role,
  };
}

export type SavePayloadResult =
  | { ok: true; payload: Record<string, unknown> }
  | { ok: false; errorKey: "reenterKey" | "legacyTriageUnsupported" };

export function buildSavePayload(
  form: ConfigShape,
  initial: ConfigShape,
  role: ModelRole,
): SavePayloadResult {
  const independent = supportsIndependentTriage(initial);
  const apiState = getRoleApiState(form, initial, role);
  const editingApi = role === "triage" || form.engine === "api";

  if (
    editingApi &&
    !apiState.sameEndpoint &&
    apiState.initialHasKey &&
    !apiState.key.trim() &&
    !apiState.clearKey
  ) {
    return { ok: false, errorKey: "reenterKey" };
  }

  if (role === "triage") {
    const triageConnChanged =
      !apiState.sameEndpoint || !!apiState.key.trim() || apiState.clearKey;
    if (!independent) {
      // Legacy backend has only one shared endpoint/key slot. Never mis-send
      // triageKey into agent's key or overwrite agent's endpoint.
      if (triageConnChanged) {
        return { ok: false, errorKey: "legacyTriageUnsupported" };
      }
      return {
        ok: true,
        payload: {
          engine: initial.engine,
          nativeId: initial.engine === "api" ? "" : initial.nativeId || "",
          agent: initial.agent,
          triage: form.triage,
          endpoint: initial.endpoint || "",
        },
      };
    }
    return {
      ok: true,
      payload: {
        engine: initial.engine,
        nativeId: initial.engine === "api" ? "" : initial.nativeId || "",
        agent: initial.agent,
        triage: form.triage,
        endpoint: initial.endpoint || "",
        triageEndpoint: apiState.endpoint,
        triageKey: apiState.key,
        clearTriageKey: apiState.clearKey,
      },
    };
  }

  // Saving agent role: never send triageKey or clearTriageKey.
  const payload: Record<string, unknown> = {
    engine: form.engine,
    nativeId: form.engine === "api" ? "" : form.nativeId || "",
    agent: form.agent,
    triage: initial.triage,
    endpoint: form.endpoint || "",
  };
  if (form.engine === "api") {
    payload.key = form.key || "";
    payload.clearKey = !!form.clearKey;
  }
  if (independent) {
    payload.triageEndpoint = initial.triageEndpoint || "";
  }
  return { ok: true, payload };
}

export function simpleKeyFingerprint(secret: string): string {
  const trimmed = secret.trim();
  let h = 2166136261;
  for (let i = 0; i < trimmed.length; i++) {
    h ^= trimmed.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0).toString(16);
}

export function modelCacheKey(opts: {
  scope?: string;
  role: ModelRole;
  engine: string;
  nativeId?: string;
  endpoint: string;
  key: string;
  sameEndpoint: boolean;
  hasKey: boolean;
  clearKey: boolean;
}): string | null {
  const prefix = opts.scope ? opts.scope + ":" : "";
  if (opts.role === "agent" && opts.engine !== "api") {
    return `${prefix}native:${opts.engine}:${opts.nativeId || ""}`;
  }
  const ep = normEndpoint(opts.endpoint);
  if (!ep) return null;
  const trimmedKey = opts.key.trim();
  if (trimmedKey) {
    return `${prefix}api:${ep}:k:${simpleKeyFingerprint(trimmedKey)}`;
  }
  if (opts.sameEndpoint && opts.hasKey && !opts.clearKey) {
    return `${prefix}api:${ep}:saved:${opts.role}`;
  }
  return null;
}

export class ModelCatalogCache {
  private readonly store = new Map<string, ModelCatalogCacheEntry>();
  private readonly ttlMs: number;

  constructor(ttlMs = 10 * 60 * 1000) {
    this.ttlMs = ttlMs;
  }

  get(key: string | null, now = Date.now()): ModelCatalogCacheEntry | null {
    if (!key) return null;
    const hit = this.store.get(key);
    if (!hit) return null;
    if (now - hit.cachedAt > this.ttlMs) {
      this.store.delete(key);
      return null;
    }
    return hit;
  }

  set(
    key: string | null,
    value: { models: string[]; efforts?: Record<string, string[]> },
    now = Date.now(),
  ): void {
    if (!key || !value.models.length) return;
    this.store.set(key, {
      models: [...value.models],
      efforts: value.efforts ? { ...value.efforts } : undefined,
      cachedAt: now,
    });
  }

  clear(): void {
    this.store.clear();
  }
}

export const modelCatalogCache = new ModelCatalogCache();

export function getEngineInstances(
  instances: NativeInstance[] | undefined,
  engine: string,
): NativeInstance[] {
  if (!Array.isArray(instances)) return [];
  const seen = new Set<string>();
  const out: NativeInstance[] = [];
  for (const item of instances) {
    if (!item || item.engine !== engine || typeof item.id !== "string") continue;
    if (seen.has(item.id)) continue;
    seen.add(item.id);
    out.push({
      engine: item.engine,
      id: item.id,
      label: typeof item.label === "string" && item.label.trim() ? item.label : item.id,
    });
  }
  return out;
}

export function resolveActiveInstanceId(
  nativeId: string | undefined,
  engineInstances: NativeInstance[],
): string {
  const id = nativeId || "";
  if (!engineInstances.length) return id;
  if (engineInstances.some((item) => item.id === id)) return id;
  if (!id) return engineInstances[0].id;
  return id;
}

export function switchNativeEngine(
  form: ConfigShape,
  initial: ConfigShape,
  nextEngine: string,
): Partial<ConfigShape> | null {
  if (nextEngine === form.engine) return null;
  if (nextEngine === "api") {
    return {
      engine: "api",
      nativeId: "",
      agent: initial.engine === "api" ? initial.agent : "",
    };
  }
  const nextNativeId =
    nextEngine === initial.engine ? initial.nativeId || "" : "";
  const nextAgent =
    nextEngine === initial.engine && nextNativeId === (initial.nativeId || "")
      ? initial.agent
      : "";
  return {
    engine: nextEngine,
    nativeId: nextNativeId,
    agent: nextAgent,
  };
}

export function switchNativeInstance(
  form: ConfigShape,
  initial: ConfigShape,
  nextNativeId: string,
  engineInstances: NativeInstance[],
): Partial<ConfigShape> | null {
  const currentResolved = resolveActiveInstanceId(form.nativeId, engineInstances);
  if (nextNativeId === currentResolved) {
    if ((form.nativeId || "") === nextNativeId) return null;
    return { nativeId: nextNativeId };
  }
  const initialResolved = resolveActiveInstanceId(
    initial.nativeId,
    engineInstances,
  );
  const restoresInitial =
    form.engine === initial.engine && nextNativeId === initialResolved;
  return {
    nativeId: nextNativeId,
    agent: restoresInitial ? initial.agent : "",
  };
}

export function formatInstanceLabel(
  engine: string,
  nativeId: string | undefined,
  instances: NativeInstance[] | undefined,
  engineDisplayName: string,
  defaultLabel?: string,
): string {
  if (engine === "api") return engineDisplayName;
  const engineInstances = getEngineInstances(instances, engine);
  if (engineInstances.length > 1) {
    const activeId = resolveActiveInstanceId(nativeId, engineInstances);
    const match = engineInstances.find((item) => item.id === activeId);
    const label = match?.label || activeId || defaultLabel;
    return label ? `${engineDisplayName} · ${label}` : engineDisplayName;
  }
  if (nativeId) {
    const match = engineInstances.find((item) => item.id === nativeId);
    return `${engineDisplayName} · ${match?.label || nativeId}`;
  }
  return engineDisplayName;
}
