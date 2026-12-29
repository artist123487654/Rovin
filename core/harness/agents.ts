import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import type { LocalAgentInfo, LocalAgentKind, LocalAgentModelOption, NativeSelect } from './types.ts';

const execFileAsync = promisify(execFile);

interface AgentDef {
  kind: LocalAgentKind;
  label: string;
  protocol: string;
  bins: string[];
  extraDirs?: () => string[];
  supported: boolean;
}

async function codexExtraDirs(): Promise<string[]> {
  const localAppData = process.env.LOCALAPPDATA ?? '';
  if (!localAppData) return [];
  const binDir = path.join(localAppData, 'OpenAI', 'Codex', 'bin');
  const dirs = [binDir];
  if (process.platform !== 'win32') return dirs;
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
    protocol: '反重力 CLI',
    bins: ['agy', 'antigravity'],
    extraDirs: () => {
      const home = os.homedir();
      const localAppData = process.env.LOCALAPPDATA ?? '';
      const bins = (process.env.PATH ?? '').split(path.delimiter)
        .filter(dir => path.isAbsolute(dir) && path.basename(dir).toLowerCase() === 'bin');
      return [
        path.join(home, '.local', 'bin'),
        ...(localAppData ? [path.join(localAppData, 'Programs', 'Antigravity', 'bin')] : []),
        // Portable Windows installs often live next to the shared tools/bin.
        ...(process.platform === 'win32' ? bins.map(dir => path.resolve(dir, '..', 'antigravity', 'bin')) : []),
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

let cachedModels: Partial<Record<LocalAgentKind, LocalAgentModelOption[]>> = {};

async function findExecutables(names: string[], extraDirs: string[] = []): Promise<string[]> {
  const pathEnv = process.env.PATH ?? process.env.Path ?? '';
  const dirs = [...pathEnv.split(path.delimiter).filter(Boolean), ...extraDirs];
  const suffixes = process.platform === 'win32' ? ['.exe', '.cmd', '.ps1', ''] : [''];

  const candidates = dirs.flatMap(dir => names.flatMap(name => suffixes.map(ext =>
    path.resolve(dir.replace(/^"|"$/g, ''), name + ext))));
  const files = await Promise.all(candidates.map(file => fs.stat(file).then(stat => stat.isFile(), () => false)));
  const found: string[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < candidates.length; i++) {
    if (!files[i]) continue;
    const file = candidates[i];
    const norm = process.platform === 'win32' ? file.toLowerCase() : file;
    if (seen.has(norm)) continue;
    seen.add(norm);
    found.push(file);
  }
  return found;
}

async function findExecutable(names: string[], extraDirs: string[] = []): Promise<string | null> {
  return (await findExecutables(names, extraDirs))[0] ?? null;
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

async function loadCodexModels(): Promise<LocalAgentModelOption[]> {
  const homes = [process.env.CODEX_HOME, path.join(os.homedir(), '.codex')].filter(Boolean) as string[];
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

async function loadAntigravityModels(executable: string): Promise<LocalAgentModelOption[]> {
  try {
    const { stdout } = await execFileAsync(executable, ['models'], {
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
      cachedModels.antigravity = list;
      return list;
    }
  } catch {
    // fallback below
  }
  return cachedModels.antigravity ?? [];
}

async function loadOpenCodeModels(executable: string): Promise<LocalAgentModelOption[]> {
  try {
    const resolved = await resolveNativeWrapperExe(executable, [
      path.join('node_modules', 'opencode-ai', 'bin', 'opencode.exe'),
    ]);
    const isPs1 = process.platform === 'win32' && /\.ps1$/i.test(resolved);
    const cmd = isPs1 ? 'powershell.exe' : resolved;
    const args = isPs1 ? ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', resolved, 'models'] : ['models'];
    const { stdout } = await execFileAsync(cmd, args, {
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
      cachedModels.opencode = list;
      return cachedModels.opencode;
    }
  } catch {
    // fallback below
  }
  return cachedModels.opencode ?? [];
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

async function describeCodex(agent: LocalAgentInfo, cwd: string) {
  const { connectCodex } = await import('./codex-server.ts');
  const server = await connectCodex(agent.executable!, cwd);
  try {
    const schema = codexPolicies(agent.executable!).catch(() => []);
    const catalog = await server.call('model/list', {}).catch(() => null);
    const native = await server.call('config/read', { cwd }).catch(() => null);
    const requirements = await server.call('configRequirements/read', {}).catch(() => null);
    const policies = await schema;
    if (catalog?.data?.length) {
      agent.models = catalog.data.map((model: { model: string; displayName: string; defaultReasoningEffort?: string; supportedReasoningEfforts: Array<{reasoningEffort: string}> }) =>
        ({ id:model.model, label:model.displayName,
          defaultEffort:(model.model === native?.config?.model ? native.config.model_reasoning_effort : undefined) ?? model.defaultReasoningEffort,
          efforts:model.supportedReasoningEfforts?.map(option => option.reasoningEffort) }));
    }
    agent.defaultModel = native?.config?.model ?? catalog?.data?.find((model: any) => model.isDefault)?.model ?? agent.defaultModel;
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
    if (def.kind === 'codex') {
      const executables = await findExecutables(def.bins, await codexExtraDirs());
      const models = await loadCodexModels();
      if (executables.length === 0) {
        return [{
          kind: def.kind, label: def.label, protocol: def.protocol,
          executable: null, installed: false, supported: def.supported, models, defaultModel: null,
        }];
      }
      return executables.map((executable) => ({
        kind: def.kind, label: def.label, protocol: def.protocol,
        executable, installed: true, supported: def.supported,
        models: models.map((m) => ({ ...m })), defaultModel: null,
      }));
    }
    const agent = await resolveLocalAgent(def.kind);
    return agent ? [agent] : [];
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
      if (agent.kind === 'antigravity') agent.models = await loadAntigravityModels(agent.executable);
      if (agent.kind === 'opencode') agent.models = await loadOpenCodeModels(agent.executable);
    }));
  }
  return agents;
}

export async function resolveLocalAgent(kind: LocalAgentKind, preferredExecutable?: string | null): Promise<LocalAgentInfo | null> {
  const def = AGENT_DEFS.find(entry => entry.kind === kind);
  if (!def) return null;
  const bundled: string[] = [];
  const extra = kind === 'codex' ? await codexExtraDirs() : [...(def.extraDirs?.() ?? []), ...bundled];
  let executable: string | null = null;
  if (preferredExecutable) {
    const exists = await fs.stat(preferredExecutable).then(stat => stat.isFile(), () => false);
    if (exists) executable = preferredExecutable;
  }
  if (!preferredExecutable) {
    executable = await findExecutable(def.bins, extra);
  }
  const models = kind === 'codex' ? await loadCodexModels() : cachedModels[kind] ?? [];
  return {kind, label:def.label, protocol:def.protocol, executable, installed:!!executable,
    supported:def.supported, models, defaultModel:null};
}

export async function listModels(kind:LocalAgentKind) {
  const info = await resolveLocalAgent(kind);
  if (!info?.executable) return [];
  if (kind==='opencode') return loadOpenCodeModels(info.executable);
  if (kind==='antigravity') return loadAntigravityModels(info.executable);
  return info.models ?? [];
}
