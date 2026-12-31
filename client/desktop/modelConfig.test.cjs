const test = require("node:test");
const assert = require("node:assert/strict");
const {
  supportsIndependentTriage,
  getRoleApiState,
  patchRoleApi,
  buildModelsRequest,
  buildSavePayload,
  modelCacheKey,
  ModelCatalogCache,
  getEngineInstances,
  resolveActiveInstanceId,
  switchNativeEngine,
  switchNativeInstance,
  formatInstanceLabel,
} = require("./modelConfig.ts");

test("independent agent and triage API config stays completely isolated", () => {
  const initial = {
    engine: "api",
    nativeId: "",
    agent: "deepseek-chat",
    triage: "deepseek-chat",
    endpoint: "https://api.deepseek.com/v1",
    hasKey: true,
    managed: false,
    triageEndpoint: "https://api.openai.com/v1",
    triageHasKey: true,
    triageManaged: false,
  };
  assert.equal(supportsIndependentTriage(initial), true);

  // Editing triage only modifies triage fields and allows the same model ID as agent.
  const form = {
    ...initial,
    ...patchRoleApi("triage", {
      endpoint: "https://api.siliconflow.cn/v1",
      key: "sk-triage-new",
      clearKey: false,
    }),
    triage: "deepseek-chat",
  };

  assert.deepEqual(buildModelsRequest(form, initial, "triage"), {
    endpoint: "https://api.siliconflow.cn/v1",
    key: "sk-triage-new",
    role: "triage",
  });
  assert.deepEqual(buildModelsRequest(form, initial, "agent"), {
    endpoint: "https://api.deepseek.com/v1",
    key: "",
    role: "agent",
  });

  const savedTriage = buildSavePayload(form, initial, "triage");
  assert.equal(savedTriage.ok, true);
  assert.equal(savedTriage.payload.triageEndpoint, "https://api.siliconflow.cn/v1");
  assert.equal(savedTriage.payload.triageKey, "sk-triage-new");
  assert.equal(savedTriage.payload.clearTriageKey, false);
  assert.equal(savedTriage.payload.triage, "deepseek-chat");
  assert.equal(savedTriage.payload.endpoint, "https://api.deepseek.com/v1");
  assert.equal("key" in savedTriage.payload, false);
  assert.equal("clearKey" in savedTriage.payload, false);

  // Editing agent never sends triageKey or clearTriageKey.
  const agentForm = {
    ...initial,
    ...patchRoleApi("agent", {
      endpoint: "https://api.deepseek.com/v1",
      key: "sk-agent-new",
      clearKey: false,
    }),
    triageKey: "sk-should-not-leak",
    clearTriageKey: true,
  };
  const savedAgent = buildSavePayload(agentForm, initial, "agent");
  assert.equal(savedAgent.ok, true);
  assert.equal(savedAgent.payload.key, "sk-agent-new");
  assert.equal("triageKey" in savedAgent.payload, false);
  assert.equal("clearTriageKey" in savedAgent.payload, false);
});

test("legacy backend compatibility never mis-sends new triage key as agent key", () => {
  const legacyInitial = {
    engine: "api",
    agent: "deepseek-chat",
    triage: "deepseek-reasoner",
    endpoint: "https://api.deepseek.com/v1",
    hasKey: true,
    managed: false,
  };
  assert.equal(supportsIndependentTriage(legacyInitial), false);

  // Triage reads legacy endpoint/hasKey for display, but NEVER falls back to form.key.
  const withAgentTypedKey = { ...legacyInitial, key: "sk-agent-typed" };
  const triageState = getRoleApiState(withAgentTypedKey, legacyInitial, "triage");
  assert.equal(triageState.endpoint, "https://api.deepseek.com/v1");
  assert.equal(triageState.hasKey, true);
  assert.equal(triageState.key, "");
  assert.deepEqual(buildModelsRequest(withAgentTypedKey, legacyInitial, "triage"), {
    endpoint: "https://api.deepseek.com/v1",
    key: "",
    role: "triage",
  });

  // Changing only triage model on legacy backend succeeds without touching keys.
  const modelOnly = { ...legacyInitial, triage: "deepseek-chat" };
  const resOk = buildSavePayload(modelOnly, legacyInitial, "triage");
  assert.equal(resOk.ok, true);
  assert.equal(resOk.payload.triage, "deepseek-chat");
  assert.equal("key" in resOk.payload, false);
  assert.equal("triageKey" in resOk.payload, false);

  // Entering a new triageKey or changing triageEndpoint on legacy backend is blocked
  // instead of mis-sending triageKey into agent's key slot.
  const withNewTriageKey = {
    ...legacyInitial,
    ...patchRoleApi("triage", {
      endpoint: "https://api.openai.com/v1",
      key: "sk-triage-secret",
    }),
  };
  const resBlocked = buildSavePayload(withNewTriageKey, legacyInitial, "triage");
  assert.deepEqual(resBlocked, {
    ok: false,
    errorKey: "legacyTriageUnsupported",
  });

  const withClearTriageKey = {
    ...legacyInitial,
    ...patchRoleApi("triage", { clearKey: true }),
  };
  assert.deepEqual(buildSavePayload(withClearTriageKey, legacyInitial, "triage"), {
    ok: false,
    errorKey: "legacyTriageUnsupported",
  });
});

test("reenterKey validation applies per role when endpoint changes", () => {
  const initial = {
    engine: "api",
    agent: "m1",
    triage: "m2",
    endpoint: "https://api.deepseek.com/v1",
    hasKey: true,
    managed: false,
    triageEndpoint: "https://api.openai.com/v1",
    triageHasKey: true,
    triageManaged: false,
  };
  const changedTriageEp = {
    ...initial,
    triageEndpoint: "https://api.siliconflow.cn/v1",
    triageKey: "",
    clearTriageKey: false,
  };
  assert.deepEqual(buildSavePayload(changedTriageEp, initial, "triage"), {
    ok: false,
    errorKey: "reenterKey",
  });
});

test("modelCatalogCache caches per provider/instance and isolates keys and TTL", () => {
  const cache = new ModelCatalogCache(5000);
  const k1 = modelCacheKey({
    scope: "local",
    role: "agent",
    engine: "api",
    endpoint: "https://api.deepseek.com/v1/",
    key: "",
    sameEndpoint: true,
    hasKey: true,
    clearKey: false,
  });
  const k2 = modelCacheKey({
    scope: "local",
    role: "triage",
    engine: "api",
    endpoint: "https://api.deepseek.com/v1",
    key: "",
    sameEndpoint: true,
    hasKey: true,
    clearKey: false,
  });
  const kCustom = modelCacheKey({
    scope: "local",
    role: "triage",
    engine: "api",
    endpoint: "https://api.deepseek.com/v1",
    key: "sk-custom-1",
    sameEndpoint: true,
    hasKey: true,
    clearKey: false,
  });
  assert.notEqual(k1, k2);
  assert.notEqual(k2, kCustom);
  assert.equal(kCustom?.includes("sk-custom-1"), false);

  cache.set(k1, { models: ["deepseek-chat"] }, 1000);
  assert.deepEqual(cache.get(k1, 2000)?.models, ["deepseek-chat"]);
  assert.equal(cache.get(k1, 7000), null);

  const kNativeA = modelCacheKey({
    scope: "local",
    role: "agent",
    engine: "codex",
    nativeId: "",
    endpoint: "",
    key: "",
    sameEndpoint: true,
    hasKey: false,
    clearKey: false,
  });
  const kNativeB = modelCacheKey({
    scope: "local",
    role: "agent",
    engine: "codex",
    nativeId: "work",
    endpoint: "",
    key: "",
    sameEndpoint: true,
    hasKey: false,
    clearKey: false,
  });
  assert.notEqual(kNativeA, kNativeB);
});

test("native agent multi-instance selection switches nativeId and resets/restores model", () => {
  const instances = [
    { engine: "codex", id: "", label: "Default Codex" },
    { engine: "codex", id: "work", label: "Work Codex" },
    { engine: "claude", id: "main", label: "Claude Main" },
  ];
  const codexInstances = getEngineInstances(instances, "codex");
  assert.equal(codexInstances.length, 2);
  assert.equal(getEngineInstances(instances, "claude").length, 1);

  const initial = {
    engine: "codex",
    nativeId: "",
    agent: "o3",
    triage: "deepseek-chat",
    endpoint: "",
    hasKey: false,
    managed: false,
    triageEndpoint: "https://api.deepseek.com/v1",
    triageHasKey: true,
    triageManaged: false,
  };

  assert.equal(resolveActiveInstanceId(initial.nativeId, codexInstances), "");

  // Switching to another instance clears agent model so incompatible model is not kept.
  const toWork = switchNativeInstance(initial, initial, "work", codexInstances);
  assert.deepEqual(toWork, { nativeId: "work", agent: "" });

  // Switching back to initial instance restores initial agent model.
  const workForm = { ...initial, ...toWork };
  const backToDefault = switchNativeInstance(workForm, initial, "", codexInstances);
  assert.deepEqual(backToDefault, { nativeId: "", agent: "o3" });

  // Switching engine resets nativeId to "" and clears agent.
  const toClaude = switchNativeEngine(workForm, initial, "claude");
  assert.deepEqual(toClaude, { engine: "claude", nativeId: "", agent: "" });

  // Switching back to API clears nativeId.
  const toApi = switchNativeEngine(workForm, initial, "api");
  assert.deepEqual(toApi, { engine: "api", nativeId: "", agent: "" });

  // Formatting instance label shows engine + instance when multiple exist.
  assert.equal(
    formatInstanceLabel("codex", "work", instances, "Codex"),
    "Codex · Work Codex",
  );
  assert.equal(
    formatInstanceLabel("claude", "", instances, "Claude Code"),
    "Claude Code",
  );
});
