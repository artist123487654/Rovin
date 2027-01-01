import { execFile } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import type { LocalAgentInfo, LocalAgentInstance, LocalAgentKind, LocalAgentModelOption, NativeSelect } from './types.ts';

const execFileAsync = promisify(execFile);

export const LOCAL_AGENT_KINDS: LocalAgentKind[] = ['opencode', 'codex', 'antigravity', 'claude', 'cursor'];

const INSTANCE_ID_RE = /^[0-9a-f]{16,64}$/;

export class UnknownHarnessInstanceError extends Error {
  readonly kind: string;
  readonly nativeId: string;

  constructor(kind: string, nativeId: string) {
    super(`Unknown harness instance (${kind}: ${nativeId})`);
    this.name = 'UnknownHarnessInstanceError';
    this.kind = kind;
    this.nativeId = nativeId;
  }
}

export interface InstanceDetectionOptions {
  env?: NodeJS.ProcessEnv;
  homeDir?: string;
  paseoConfigPath?: string;
  platform?: NodeJS.Platform;
}

export interface ResolvedLocalAgentInstance extends LocalAgentInfo {
  id: string;
  executable: string;
}

interface AgentDef {
  kind: LocalAgentKind;
  label: string;
  protocol: string;
  bins: string[];
  extraDirs?: (env: NodeJS.ProcessEnv, homeDir: string, platform: NodeJS.Platform) => string[];
  supported: boolean;
}

function normalizePathKey(filePath: string, platform: NodeJS.Platform = process.platform): string {
  const resolved = path.resolve(filePath);
  return platform === 'win32' ? resolved.toLowerCase() : resolved;
}

function makeInstanceId(parts: Record<string, string>): string {
  return createHash('sha256').update(JSON.stringify(parts)).digest('hex').slice(0, 24);
}

export function mergeInstanceEnv(
  baseEnv: NodeJS.ProcessEnv = process.env,
  overrides?: Record<string, string>,
  platform: NodeJS.Platform = process.platform,
): NodeJS.ProcessEnv {
  if (!overrides || Object.keys(overrides).length === 0) {
    return baseEnv;
  }
  const merged: NodeJS.ProcessEnv = { ...baseEnv };
  for (const [key, value] of Object.entries(overrides)) {
    if (platform === 'win32') {
      const lower = key.toLowerCase();
      for (const existing of Object.keys(merged)) {
        if (existing.toLowerCase() === lower && existing !== key) {
          delete merged[existing];
        }
      }
    }
    merged[key] = value;
  }
  return merged;
}

function getDefaultCodexHome(env: NodeJS.ProcessEnv, homeDir: string): string {
  return path.resolve(env.CODEX_HOME || path.join(homeDir, '.codex'));
}

async function codexExtraDirs(env: NodeJS.ProcessEnv = process.env, platform: NodeJS.Platform = process.platform): Promise<string[]> {
  const localAppData = env.LOCALAPPDATA ?? '';
  if (!localAppData) return [];
  const binDir = path.join(localAppData, 'OpenAI', 'Codex', 'bin');
  const dirs = [binDir];
  if (platform !== 'win32') return dirs;
  try {
    const entries = await fs.readdir(binDir, { withFileTypes: true });
    const subdirs = await Promise.all(
      entries
        .filter((e) => e.isDirectory())
        .map(async (e) => {
          const dir = path.join(binDir, e.name);
          const stat = await fs.stat(path.join(dir, 'codex.exe')).catch(() => null);
          return stat?.isFile() ? { dir, mtime: stat.mtimeMs } : null;
        }),
    );
    const latest = subdirs
      .filter((x): x is { dir: string; mtime: number } => Boolean(x))
      .sort((a, b) => b.mtime - a.mtime)[0];
    if (latest) dirs.push(latest.dir);
  } catch {
    // ignore
  }
  return dirs;
}

const AGENT_DEFS: AgentDef[] = [
  {
    kind: 'codex',
    label: 'Codex',
    protocol: 'Codex CLI',
    bins: ['codex'],
    supported: true,
  },
  {
    kind: 'antigravity',
    label: 'Antigravity',
    protocol: 'Antigravity CLI',
    bins: ['agy', 'antigravity'],
    extraDirs: (env, home, platform) => {
      const localAppData = env.LOCALAPPDATA ?? '';
      const pathEnv = env.PATH ?? env.Path ?? '';
      const bins = pathEnv.split(path.delimiter)
        .filter(dir => path.isAbsolute(dir) && path.basename(dir).toLowerCase() === 'bin');
      return [
        path.join(home, '.local', 'bin'),
        ...(localAppData ? [path.join(localAppData, 'Programs', 'Antigravity', 'bin')] : []),
        // Portable Windows installs often live next to the shared tools/bin.
        ...(platform === 'win32' ? bins.map(dir => path.resolve(dir, '..', 'antigravity', 'bin')) : []),
      ];
    },
    supported: true,
  },
  {
    kind: 'opencode',
    label: 'OpenCode',
    protocol: 'OpenCode CLI',
    bins: ['opencode'],
    supported: true,
  },
  {
    kind: 'claude',
    label: 'Claude Code',
    protocol: 'Claude Code CLI',
    bins: ['claude'],
    supported: true,
  },
  {
    kind: 'cursor',
    label: 'Cursor',
    protocol: 'Cursor Agent CLI',
    bins: ['cursor-agent'],
    supported: true,
  },
];

let cachedModels: Record<string, LocalAgentModelOption[]> = {};

async function findExecutables(
  names: string[],
  extraDirs: string[] = [],
  env: NodeJS.ProcessEnv = process.env,
  platform: NodeJS.Platform = process.platform,
): Promise<string[]> {
  const pathEnv = env.PATH ?? env.Path ?? '';
  const dirs = [...pathEnv.split(path.delimiter).filter(Boolean), ...extraDirs];
  const suffixes = platform === 'win32' ? ['.exe', '.cmd', '.ps1', ''] : [''];

  const found: string[] = [];
  const seen = new Set<string>();
  const seenDirBin = new Set<string>();

  for (const rawDir of dirs) {
    const cleanDir = rawDir.replace(/^"|"$/g, '');
    if (!cleanDir) continue;
    const normDir = normalizePathKey(cleanDir, platform);
    for (const name of names) {
      const dirBinKey = `${normDir}\0${platform === 'win32' ? name.toLowerCase() : name}`;
      if (seenDirBin.has(dirBinKey)) continue;
      for (const ext of suffixes) {
        const file = path.resolve(cleanDir, name + ext);
        const isFile = await fs.stat(file).then(stat => stat.isFile(), () => false);
        if (!isFile) continue;
        seenDirBin.add(dirBinKey);
        const real = await fs.realpath(file).catch(() => file);
        const norm = normalizePathKey(real, platform);
        if (!seen.has(norm)) {
          seen.add(norm);
          found.push(file);
        }
        break;
      }
    }
  }
  return found;
}

async function findExecutable(
  names: string[],
  extraDirs: string[] = [],
  env: NodeJS.ProcessEnv = process.env,
  platform: NodeJS.Platform = process.platform,
): Promise<string | null> {
  return (await findExecutables(names, extraDirs, env, platform))[0] ?? null;
}

interface PaseoProviderEntry {
  providerKey: string;
  label: string;
  executable: string | null;
  codexHome: string | null;
}

/**
 * Read ONLY non-sensitive provider fields (enabled, extends, label, command[0], env.CODEX_HOME)
 * from ~/.paseo/config.json. Never reads or propagates auth tokens or API keys.
 */
async function readPaseoProvidersForKind(
  kind: LocalAgentKind,
  options?: InstanceDetectionOptions,
): Promise<PaseoProviderEntry[]> {
  const homeDir = options?.homeDir ?? os.homedir();
  const configPath = options?.paseoConfigPath ?? path.join(homeDir, '.paseo', 'config.json');
  let parsed: unknown;
  try {
    parsed = JSON.parse(await fs.readFile(configPath, 'utf8'));
  } catch {
    return [];
  }
  const providers = (parsed as { agents?: { providers?: Record<string, unknown> } })?.agents?.providers;
  if (!providers || typeof providers !== 'object' || Array.isArray(providers)) return [];

  const entries: PaseoProviderEntry[] = [];
  for (const [providerKey, raw] of Object.entries(providers)) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) continue;
    const rec = raw as Record<string, unknown>;
    if (rec.enabled === false) continue;

    const ext = typeof rec.extends === 'string' ? rec.extends.trim() : '';
    const matchesKind = kind === 'codex'
      ? ext === 'codex' || providerKey === 'codex' || providerKey.startsWith('codex-')
      : providerKey === kind || ext === kind;
    if (!matchesKind) continue;

    const label = typeof rec.label === 'string' && rec.label.trim() ? rec.label.trim() : providerKey;
    const commandExe = Array.isArray(rec.command) && typeof rec.command[0] === 'string' && rec.command[0].trim()
      ? path.resolve(rec.command[0].trim())
      : null;

    let codexHome: string | null = null;
    if (kind === 'codex' && rec.env && typeof rec.env === 'object' && !Array.isArray(rec.env)) {
      const rawCodexHome = (rec.env as Record<string, unknown>).CODEX_HOME;
      if (typeof rawCodexHome === 'string' && rawCodexHome.trim()) {
        codexHome = path.resolve(rawCodexHome.trim());
      }
    }

    // For non-codex engines, only consider entries with an explicit distinct executable path.
    if (kind !== 'codex' && !commandExe) continue;
    // For codex, require either a CODEX_HOME or an explicit executable path.
    if (kind === 'codex' && !codexHome && !commandExe) continue;

    entries.push({ providerKey, label, executable: commandExe, codexHome });
  }
  return entries;
}

function formatExecutableLabel(baseLabel: string, executable: string, usedLabels: Set<string>): string {
  const normalized = executable.replace(/\\/g, '/');
  let hint: string;
  if (/\/OpenAI\/Codex\/bin\//i.test(normalized)) {
    hint = 'Desktop';
  } else {
    const parent = path.basename(path.dirname(executable));
    const grandParent = path.basename(path.dirname(path.dirname(executable)));
    hint = parent.toLowerCase() === 'bin' && grandParent ? grandParent : (parent || path.basename(executable));
  }
  let candidate = `${baseLabel} (${hint})`;
  if (!usedLabels.has(candidate)) return candidate;
  const parent = path.basename(path.dirname(executable));
  candidate = `${baseLabel} (${parent}/${path.basename(executable)})`;
  if (!usedLabels.has(candidate)) return candidate;
  let idx = 2;
  while (usedLabels.has(`${baseLabel} (${hint} #${idx})`)) idx++;
  return `${baseLabel} (${hint} #${idx})`;
}

async function canonicalExecutableForDedup(kind: LocalAgentKind, executable: string, platform: NodeJS.Platform): Promise<string> {
  let target = executable;
  if (platform === 'win32') {
    if (kind === 'claude') {
      target = await resolveNativeWrapperExe(executable, [
        path.join('node_modules', '@anthropic-ai', 'claude-code', 'bin', 'claude.exe'),
      ]);
    } else if (kind === 'opencode') {
      target = await resolveNativeWrapperExe(executable, [
        path.join('node_modules', 'opencode-ai', 'bin', 'opencode.exe'),
      ]);
    }
  }
  const real = await fs.realpath(target).catch(() => target);
  return normalizePathKey(real, platform);
}

export async function detectLocalAgentInstances(
  kind: LocalAgentKind,
  options?: InstanceDetectionOptions,
): Promise<ResolvedLocalAgentInstance[]> {
  const def = AGENT_DEFS.find(entry => entry.kind === kind);
  if (!def) return [];

  const env = options?.env ?? process.env;
  const homeDir = options?.homeDir ?? os.homedir();
  const platform = options?.platform ?? process.platform;
  const extra = kind === 'codex'
    ? await codexExtraDirs(env, platform)
    : [...(def.extraDirs?.(env, homeDir, platform) ?? [])];

  const executables = await findExecutables(def.bins, extra, env, platform);
  const defaultExe = executables[0] ?? null;
  const paseoEntries = await readPaseoProvidersForKind(kind, options);
  // A host started from a Paseo Codex turn can inherit the secondary profile.
  // Keep the default and named profiles identical to a normal desktop launch.
  const standardHome = path.join(homeDir, '.codex');
  const inheritedProfile = kind === 'codex' && env.CODEX_THREAD_ID && env.CODEX_HOME &&
    paseoEntries.some(entry => entry.providerKey !== 'codex' && entry.codexHome &&
      normalizePathKey(entry.codexHome, platform) === normalizePathKey(env.CODEX_HOME!, platform)) &&
    await fs.stat(standardHome).then(s => s.isDirectory(), () => false);
  const defaultProfile = inheritedProfile
    ? { codexHome: standardHome, env: { CODEX_HOME: standardHome } }
    : {};
  const defaultCodexHome = inheritedProfile ? standardHome : kind === 'codex' ? getDefaultCodexHome(env, homeDir) : '';
  const defaultCodexHomeKey = defaultCodexHome ? normalizePathKey(defaultCodexHome, platform) : '';

  const instances: ResolvedLocalAgentInstance[] = [];
  const seenKey = new Set<string>();
  const usedLabels = new Set<string>();

  const instanceKey = async (exe: string, codexHome?: string) =>
    `${await canonicalExecutableForDedup(kind, exe, platform)}\0${codexHome ? normalizePathKey(codexHome, platform) : defaultCodexHomeKey}`;

  if (defaultExe) {
    seenKey.add(await instanceKey(defaultExe));
    usedLabels.add(def.label);
    instances.push({
      kind,
      id: '',
      label: def.label,
      protocol: def.protocol,
      executable: defaultExe,
      ...defaultProfile,
      installed: true,
      supported: def.supported,
      models: [],
      defaultModel: null,
    });
  }

  // Paseo provider instances (e.g. codex-plus with its own CODEX_HOME).
  for (const entry of paseoEntries) {
    const resolvedExe = entry.executable ?? defaultExe;
    if (!resolvedExe) continue;
    const exeOk = await fs.stat(resolvedExe).then(s => s.isFile(), () => false);
    if (!exeOk) continue;

    if (entry.codexHome) {
      const homeOk = await fs.stat(entry.codexHome).then(s => s.isDirectory(), () => false);
      if (!homeOk) continue;
    }

    const key = await instanceKey(resolvedExe, entry.codexHome ?? undefined);
    if (seenKey.has(key)) continue;
    seenKey.add(key);

    const id = makeInstanceId({
      engine: kind,
      source: 'paseo',
      provider: entry.providerKey,
      executable: normalizePathKey(resolvedExe, platform),
      codexHome: entry.codexHome ? normalizePathKey(entry.codexHome, platform) : '',
    });
    const label = !usedLabels.has(entry.label)
      ? entry.label
      : entry.providerKey === kind
        ? formatExecutableLabel(entry.label, resolvedExe, usedLabels)
        : `${entry.label} (${entry.providerKey})`;
    usedLabels.add(label);

    instances.push({
      kind,
      id,
      label,
      protocol: def.protocol,
      executable: resolvedExe,
      env: entry.codexHome ? { CODEX_HOME: entry.codexHome } : undefined,
      codexHome: entry.codexHome ?? undefined,
      installed: true,
      supported: def.supported,
      models: [],
      defaultModel: null,
    });
  }

  // Additional local executables for the same harness.
  for (const exe of executables.slice(1)) {
    const key = await instanceKey(exe);
    if (seenKey.has(key)) continue;
    seenKey.add(key);

    const id = makeInstanceId({
      engine: kind,
      source: 'executable',
      executable: normalizePathKey(exe, platform),
    });
    const label = formatExecutableLabel(def.label, exe, usedLabels);
    usedLabels.add(label);

    instances.push({
      kind,
      id,
      label,
      protocol: def.protocol,
      executable: exe,
      ...defaultProfile,
      installed: true,
      supported: def.supported,
      models: [],
      defaultModel: null,
    });
  }

  return instances;
}

export async function detectAllInstances(
  options?: InstanceDetectionOptions,
): Promise<{ installed: Record<LocalAgentKind, boolean>; instances: LocalAgentInstance[] }> {
  const perKind = await Promise.all(
    LOCAL_AGENT_KINDS.map(async (kind) => {
      const detected = await detectLocalAgentInstances(kind, options);
      return { kind, detected };
    }),
  );
  const installed = Object.fromEntries(
    perKind.map(({ kind, detected }) => [kind, detected.length > 0]),
  ) as Record<LocalAgentKind, boolean>;
  const instances: LocalAgentInstance[] = perKind.flatMap(({ kind, detected }) =>
    detected.map((inst) => ({ engine: kind, id: inst.id, label: inst.label })),
  );
  return { installed, instances };
}

export async function resolveLocalAgentInstance(
  kind: LocalAgentKind,
  nativeId?: string | null,
  options?: InstanceDetectionOptions,
): Promise<ResolvedLocalAgentInstance | null> {
  const hasNativeId = nativeId !== undefined && nativeId !== null && nativeId !== '';
  if (hasNativeId) {
    if (typeof nativeId !== 'string' || !INSTANCE_ID_RE.test(nativeId)) {
      throw new UnknownHarnessInstanceError(String(kind), String(nativeId));
    }
  }
  const detected = await detectLocalAgentInstances(kind, options);
  if (!hasNativeId) {
    const def = detected.find((inst) => inst.id === '') ?? null;
    if (!def) return null;
    const env = options?.env ?? process.env;
    const homeDir = options?.homeDir ?? os.homedir();
    const models = kind === 'codex'
      ? await loadCodexModels(def.codexHome, env, homeDir)
      : cachedModels[`${kind}:${def.id}`] ?? [];
    return { ...def, models };
  }
  const match = detected.find((inst) => inst.id === nativeId);
  if (!match) {
    throw new UnknownHarnessInstanceError(String(kind), nativeId);
  }
  const env = options?.env ?? process.env;
  const homeDir = options?.homeDir ?? os.homedir();
  const models = kind === 'codex'
    ? await loadCodexModels(match.codexHome, env, homeDir)
    : cachedModels[`${kind}:${match.id}`] ?? [];
  return { ...match, models };
}

/** Resolve actual native .exe on Windows when PATH points to a npm .ps1/.cmd wrapper. */
export async function resolveNativeWrapperExe(fallbackExe: string, relativeCandidates: string[]): Promise<string> {
  if (process.platform !== 'win32' || fallbackExe.toLowerCase().endsWith('.exe')) {
    return fallbackExe;
  }
  const dir = path.dirname(fallbackExe);
  for (const rel of relativeCandidates) {
    const candidate = path.join(dir, rel);
    try {
      const stat = await fs.stat(candidate);
      if (stat.isFile()) return candidate;
    } catch {
      // try next
    }
  }
  return fallbackExe;
}

export function codexLaunch(executable: string, args: string[], env = process.env) {
  if (process.platform === 'win32' && /\.(cmd|bat)$/i.test(executable)) {
    // Pass paths through the environment so cmd does not reinterpret spaces or percent signs.
    const entries = [executable, ...args].map((value, index) => [`YOURRADAR_CODEX_ARG_${index}`, value] as const);
    const command = entries.map(([key]) => `"%${key}%"`).join(' ');
    return { command, args: [], env: { ...env, ...Object.fromEntries(entries) }, shell: true };
  }
  if (process.platform === 'win32' && /\.ps1$/i.test(executable)) {
    return { command: 'powershell.exe', args: ['-NoProfile', '-File', executable, ...args], env, shell: false };
  }
  return { command: executable, args, env, shell: false };
}

async function loadCodexModels(
  codexHome?: string,
  env: NodeJS.ProcessEnv = process.env,
  homeDir: string = os.homedir(),
): Promise<LocalAgentModelOption[]> {
  // Never fall back to another instance's CODEX_HOME when a specific codexHome is selected.
  const homes = codexHome
    ? [codexHome]
    : [env.CODEX_HOME || path.join(homeDir, '.codex')];
  let configuredModel: string | null = null;
  for (const home of homes) {
    try {
      const toml = await fs.readFile(path.join(home, 'config.toml'), 'utf8');
      const m = toml.match(/^\s*model\s*=\s*["']([^"']+)["']/m);
      if (m?.[1]) {
        configuredModel = m[1].trim();
        break;
      }
    } catch {
      // ignore
    }
  }
  let list: LocalAgentModelOption[] = [];
  for (const home of homes) {
    try {
      const raw = await fs.readFile(path.join(home, 'models_cache.json'), 'utf8');
      const parsed = JSON.parse(raw) as { models?: Array<{ slug?: string; display_name?: string; visibility?: string;
        supported_reasoning_levels?: Array<{ effort: string }> }> };
      const cached = (parsed.models ?? [])
        .filter((m) => m.slug && m.visibility !== 'hide')
        .map((m) => ({ id: m.slug!, label: m.display_name || m.slug!,
          efforts: m.supported_reasoning_levels?.map(entry => entry.effort) }));
      if (cached.length > 0) {
        list = cached;
        break;
      }
    } catch {
      // try next
    }
  }
  if (configuredModel) {
    const rest = list.filter((m) => m.id !== configuredModel);
    return [list.find(model => model.id === configuredModel) ?? { id: configuredModel, label: configuredModel }, ...rest];
  }
  return list;
}

async function loadAntigravityModels(
  executable: string,
  cacheKey = 'antigravity:',
  env: NodeJS.ProcessEnv = process.env,
): Promise<LocalAgentModelOption[]> {
  try {
    const { stdout } = await execFileAsync(executable, ['models'], {
      env,
      timeout: 12_000,
      windowsHide: true,
    });
    const list: LocalAgentModelOption[] = [];
    for (const rawLine of stdout.split(/\r?\n/)) {
      const line = rawLine.trim();
      if (!line || !line.includes('\t')) continue;
      const [id, label] = line.split('\t');
      if (id?.trim()) list.push({ id: id.trim(), label: label?.trim() || id.trim() });
    }
    if (list.length > 0) {
      cachedModels[cacheKey] = list;
      return list;
    }
  } catch {
    // fallback below
  }
  return cachedModels[cacheKey] ?? [];
}

async function loadOpenCodeModels(
  executable: string,
  cacheKey = 'opencode:',
  env: NodeJS.ProcessEnv = process.env,
): Promise<LocalAgentModelOption[]> {
  try {
    const resolved = await resolveNativeWrapperExe(executable, [
      path.join('node_modules', 'opencode-ai', 'bin', 'opencode.exe'),
    ]);
    const isPs1 = process.platform === 'win32' && /\.ps1$/i.test(resolved);
    const cmd = isPs1 ? 'powershell.exe' : resolved;
    const args = isPs1 ? ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', resolved, 'models'] : ['models'];
    const { stdout } = await execFileAsync(cmd, args, {
      env,
      timeout: 12_000,
      windowsHide: true,
    });
    const list: LocalAgentModelOption[] = [];
    for (const rawLine of stdout.split(/\r?\n/)) {
      const line = rawLine.trim();
      if (!line || !line.includes('/')) continue;
      const id = line.split(/\s+/)[0];
      if (id) list.push({ id, label: id });
    }
    if (list.length > 0) {
      cachedModels[cacheKey] = list;
      return cachedModels[cacheKey];
    }
  } catch {
    // fallback below
  }
  return cachedModels[cacheKey] ?? [];
}

const nativeCodexPolicies = new Map<string, string[]>();

async function codexPolicies(executable: string) {
  const cached = nativeCodexPolicies.get(executable);
  if (cached) return cached;
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'yourradar-codex-schema-'));
  try {
    const { command, args, env, shell } = codexLaunch(executable, ['app-server', 'generate-json-schema', '--out', dir]);
    await execFileAsync(command, args, { env, shell, windowsHide: true, timeout: 10000 });
    const schema = JSON.parse(await fs.readFile(path.join(dir, 'v2', 'TurnStartParams.json'), 'utf8'));
    const options = schema.definitions?.AskForApproval?.oneOf?.flatMap((entry: { enum?: string[] }) => entry.enum ?? []) ?? [];
    if (schema.properties?.approvalsReviewer && schema.definitions?.ApprovalsReviewer?.enum?.includes('auto_review')) {
      options.push('auto_review','manual_review');
    }
    if (options.includes('never') && schema.definitions?.SandboxPolicy?.oneOf?.some(
      (option:any) => option.properties?.type?.enum?.includes('dangerFullAccess'))) options.push('danger-full-access');
    nativeCodexPolicies.set(executable, options);
    return options;
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
}

// Only the running CLI knows the current account's catalog. Never merge stale cache
// entries into a successful response or impose our own model/effort allowlist.
export async function codexCatalog(call: (method: string, params: object) => Promise<any>) {
  const rows = new Map<string, LocalAgentModelOption>();
  const seen = new Set<string>();
  let cursor: string | undefined;
  let defaultModel: string | undefined;
  do {
    const page = await call('model/list', cursor ? { cursor } : {});
    if (!Array.isArray(page?.data)) throw Error('Invalid Codex catalog');
    for (const item of page.data) {
      const id = item?.model || item?.id;
      if (typeof id !== 'string' || !id || item.hidden || item.visibility === 'hide') continue;
      if (item.isDefault) defaultModel = id;
      const efforts = item.supportedReasoningEfforts?.map((o:any) =>
        typeof o === 'string' ? o : o.reasoningEffort).filter(Boolean);
      rows.set(id, { id, label: item.displayName || id, efforts,
        defaultEffort: item.defaultReasoningEffort });
    }
    cursor = page.nextCursor;
    if (!cursor || seen.has(cursor)) break;
    seen.add(cursor);
  } while (true);
  return { models: [...rows.values()], defaultModel };
}

async function describeCodex(agent: LocalAgentInfo, cwd: string) {
  const { connectCodex } = await import('./codex-server.ts');
  const instanceEnv = mergeInstanceEnv(process.env, agent.env);
  const server = await connectCodex(agent.executable!, cwd, instanceEnv);
  try {
    const schema = codexPolicies(agent.executable!).catch(() => []);
    const catalog = await codexCatalog(server.call).catch(() => null);
    const native = await server.call('config/read', { cwd }).catch(() => null);
    const requirements = await server.call('configRequirements/read', {}).catch(() => null);
    const policies = await schema;
    if (catalog) {
      agent.models = catalog.models;
      const selected = agent.models.find(m => m.id === native?.config?.model);
      if (selected && native.config.model_reasoning_effort) selected.defaultEffort = native.config.model_reasoning_effort;
    }
    agent.defaultModel = native?.config?.model ?? catalog?.defaultModel ?? agent.defaultModel;
    const allowed = requirements?.requirements?.allowedApprovalPolicies;
    const policy = native?.config?.approval_policy;
    agent.nativeControls = [{
      id:'approvalPolicy', name:'Approval policy', category:'mode',
      currentValue:typeof policy === 'string' ? policy : undefined,
      options: policies.filter((value:string) => {
        const full = value === 'danger-full-access';
        const modes = requirements?.requirements?.allowedSandboxModes;
        if (full && Array.isArray(modes) && !modes.includes(value)) return false;
        const policy = full ? 'never' : ['auto_review','manual_review'].includes(value) ? 'on-request' : value;
        return !Array.isArray(allowed) || allowed.includes(policy);
      })
        .map((value:string) => ({value,name:value})),
    }];
  } finally { server.close(); }
}

async function describeClaude(executable: string): Promise<NativeSelect[]> {
  const binary = await resolveNativeWrapperExe(executable, [
    path.join('node_modules', '@anthropic-ai', 'claude-code', 'bin', 'claude.exe'),
  ]);
  const { stdout } = await execFileAsync(binary, ['--help'], { windowsHide:true, timeout:10000 });
  const controls = [
    {id:'--effort',name:'Effort',category:'thought_level'},
    {id:'--permission-mode',name:'Permission mode',category:'mode'},
  ].flatMap(control => {
    const start = stdout.indexOf('  ' + control.id + ' ');
    if (start < 0) return [];
    const line = stdout.slice(start);
    const native = line.match(/^[^\n]*\n\s*\((?:choices:\s*)?([^)]*)\)/);
    if (!native) return [];
    return [{...control,options:native[1].split(/\s*,\s*/).map(token => token.trim().replace(/^"|"$/g,'')).filter(Boolean)
      .map(value => ({ value, name:value }))}];
  });
  if (/^  --model\s+<[^>]+>/m.test(stdout)) controls.push({id:'--model',name:'Model',category:'model',options:[]});
  return controls;
}

export async function discoverLocalAgents(forceRefresh = false, cwd = process.cwd()): Promise<LocalAgentInfo[]> {
  const groups = await Promise.all(AGENT_DEFS.map(async (def): Promise<LocalAgentInfo[]> => {
    const detected = await detectLocalAgentInstances(def.kind);
    if (detected.length === 0) {
      const models = def.kind === 'codex' ? await loadCodexModels() : cachedModels[`${def.kind}:`] ?? [];
      return [{
        kind: def.kind, label: def.label, protocol: def.protocol,
        executable: null, installed: false, supported: def.supported, models, defaultModel: null,
      }];
    }
    return Promise.all(detected.map(async (inst) => ({
      ...inst,
      models: def.kind === 'codex'
        ? await loadCodexModels(inst.codexHome)
        : cachedModels[`${def.kind}:${inst.id}`] ?? [],
    })));
  }));
  const agents = groups.flat();
  await Promise.all(agents.map(async agent => {
    if (!agent?.executable) return;
    if (agent.kind === 'codex') await describeCodex(agent,cwd).catch(() => {});
    if (agent.kind === 'claude') agent.nativeControls = await describeClaude(agent.executable).catch(() => []);
  }));
  if (forceRefresh) {
    await Promise.all(agents.map(async agent => {
      if (!agent?.executable) return;
      const cacheKey = `${agent.kind}:${agent.id ?? ''}`;
      const instanceEnv = mergeInstanceEnv(process.env, agent.env);
      if (agent.kind === 'antigravity') agent.models = await loadAntigravityModels(agent.executable, cacheKey, instanceEnv);
      if (agent.kind === 'opencode') agent.models = await loadOpenCodeModels(agent.executable, cacheKey, instanceEnv);
    }));
  }
  return agents;
}

export async function resolveLocalAgent(kind: LocalAgentKind, preferredExecutable?: string | null): Promise<LocalAgentInfo | null> {
  const def = AGENT_DEFS.find(entry => entry.kind === kind);
  if (!def) return null;
  const bundled: string[] = [];
  const extra = kind === 'codex'
    ? await codexExtraDirs()
    : [...(def.extraDirs?.(process.env, os.homedir(), process.platform) ?? []), ...bundled];
  let executable: string | null = null;
  if (preferredExecutable) {
    const exists = await fs.stat(preferredExecutable).then(stat => stat.isFile(), () => false);
    if (exists) executable = preferredExecutable;
  }
  if (!preferredExecutable) {
    executable = await findExecutable(def.bins, extra);
  }
  const models = kind === 'codex' ? await loadCodexModels() : cachedModels[`${kind}:`] ?? [];
  return {kind, label:def.label, protocol:def.protocol, executable, installed:!!executable,
    supported:def.supported, models, defaultModel:null};
}

export async function listModels(
  kind: LocalAgentKind,
  nativeId?: string | null,
  options?: InstanceDetectionOptions,
) {
  const info = await resolveLocalAgentInstance(kind, nativeId, options);
  if (!info?.executable) return [];
  const baseEnv = options?.env ?? process.env;
  const platform = options?.platform ?? process.platform;
  const instanceEnv = mergeInstanceEnv(baseEnv, info.env, platform);
  if (kind === 'codex') {
    const { connectCodex } = await import('./codex-server.ts');
    try {
      const server = await connectCodex(info.executable, process.cwd(), instanceEnv, undefined, undefined, AbortSignal.timeout(10000));
      try {
        return (await codexCatalog(server.call)).models;
      } finally { server.close(); }
    } catch {
      // Offline/older CLIs: use the instance's own local catalog, never a bundled list or another instance's CODEX_HOME.
      return info.models ?? [];
    }
  }
  const cacheKey = `${kind}:${info.id}`;
  if (kind === 'opencode') return loadOpenCodeModels(info.executable, cacheKey, instanceEnv);
  if (kind === 'antigravity') return loadAntigravityModels(info.executable, cacheKey, instanceEnv);
  return info.models ?? [];
}
