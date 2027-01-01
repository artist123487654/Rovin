import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { promisify } from 'node:util';
import {
  detectAllInstances,
  detectLocalAgentInstances,
  listModels,
  mergeInstanceEnv,
  resolveLocalAgentInstance,
  UnknownHarnessInstanceError,
} from './agents.ts';

const execFileAsync = promisify(execFile);
const HARNESS_DIR = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const MODELS_TS = path.join(HARNESS_DIR, 'models.ts');
const TURN_TS = path.join(HARNESS_DIR, 'turn.ts');
const HEX_ID_RE = /^[0-9a-f]{16,64}$/;

async function makeFakeCodexScript(dir: string, tag: string, failServer = false): Promise<string> {
  const jsFile = path.join(dir, `fake-codex-${tag}.mjs`);
  const script = failServer
    ? `process.exit(1);\n`
    : `
import { createInterface } from 'node:readline';
import path from 'node:path';

const codexHome = process.env.CODEX_HOME || '(default)';
const homeTag = path.basename(codexHome);
const rl = createInterface({ input: process.stdin });
const send = (msg) => process.stdout.write(JSON.stringify(msg) + '\\n');

for await (const line of rl) {
  if (!line.trim()) continue;
  const req = JSON.parse(line);
  if (req.method === 'initialize') {
    send({ id: req.id, result: { serverInfo: { name: 'fake-codex' } } });
  } else if (req.method === 'model/list') {
    send({
      id: req.id,
      result: {
        data: [
          {
            model: \`model-\${${JSON.stringify(tag)}}-\${homeTag}\`,
            displayName: \`Model \${${JSON.stringify(tag)}} \${homeTag}\`,
            isDefault: true,
            supportedReasoningEfforts: [{ reasoningEffort: 'medium' }],
          },
        ],
      },
    });
  } else if (req.method === 'thread/start') {
    if ((req.params.model === 'ephemeral-test') !== (req.params.ephemeral === true)) {
      send({id:req.id,error:{code:-1,message:'Unexpected persistence'}});
      continue;
    }
    send({ id: req.id, result: { thread: { id: \`thr-\${homeTag}\` } } });
  } else if (req.method === 'turn/start') {
    const turnId = 'turn-1';
    send({ id: req.id, result: { turn: { id: turnId } } });
    if (req.params.input[0].text.includes('fake-502')) {
      const params = { threadId: 'thr-'+homeTag, turnId,
        error: { message: 'unexpected status 502 https://example.test/private' } };
      send({method:'error',params:{...params,willRetry:true}});
      send({method:'error',params:{...params,willRetry:false}});
      continue;
    }
    send({
      method: 'item/agentMessage/delta',
      params: { threadId: \`thr-\${homeTag}\`, turnId, delta: \`CODEX_HOME=\${codexHome};TAG=\${${JSON.stringify(tag)}}\` },
    });
    send({
      method: 'turn/completed',
      params: { threadId: \`thr-\${homeTag}\`, turn: { id: turnId, status: 'completed' } },
    });
  } else if (req.id !== undefined) {
    send({ id: req.id, result: {} });
  }
}
`;
  await fs.writeFile(jsFile, script, 'utf8');
  if (process.platform === 'win32') {
    const cmdFile = path.join(dir, 'codex.cmd');
    await fs.writeFile(cmdFile, `@echo off\r\n"${process.execPath}" "${jsFile}" %*\r\n`, 'utf8');
    return cmdFile;
  }
  const shFile = path.join(dir, 'codex');
  await fs.writeFile(shFile, `#!/bin/sh\nexec "${process.execPath}" "${jsFile}" "$@"\n`, { mode: 0o755 });
  return shFile;
}

async function setupFixture(opts?: { failServer?: boolean }) {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'rovin-harness-inst-'));
  const binDefault = path.join(root, 'bin-default');
  const binAlt = path.join(root, 'bin-alt');
  const binClaude = path.join(root, 'bin-claude');
  const homeDir = path.join(root, 'home');
  const defaultCodexHome = path.join(homeDir, '.codex');
  const plusCodexHome = path.join(root, 'codex-plus');
  const paseoDir = path.join(homeDir, '.paseo');

  await Promise.all([
    fs.mkdir(binDefault, { recursive: true }),
    fs.mkdir(binAlt, { recursive: true }),
    fs.mkdir(binClaude, { recursive: true }),
    fs.mkdir(defaultCodexHome, { recursive: true }),
    fs.mkdir(plusCodexHome, { recursive: true }),
    fs.mkdir(paseoDir, { recursive: true }),
  ]);

  await makeFakeCodexScript(binDefault, 'primary', opts?.failServer);
  await makeFakeCodexScript(binAlt, 'alt', opts?.failServer);

  // Create duplicate npm-style wrappers in the same directory for claude
  if (process.platform === 'win32') {
    await fs.writeFile(path.join(binClaude, 'claude.cmd'), '@echo off\r\n', 'utf8');
    await fs.writeFile(path.join(binClaude, 'claude.ps1'), '# ps1\n', 'utf8');
    await fs.writeFile(path.join(binClaude, 'claude'), '#!/bin/sh\n', 'utf8');
  } else {
    await fs.writeFile(path.join(binClaude, 'claude'), '#!/bin/sh\n', { mode: 0o755 });
  }

  // Distinct offline model caches for default vs codex-plus
  await fs.writeFile(
    path.join(defaultCodexHome, 'models_cache.json'),
    JSON.stringify({ models: [{ slug: 'cache-default-only', display_name: 'Default Only' }] }),
    'utf8',
  );
  await fs.writeFile(
    path.join(plusCodexHome, 'models_cache.json'),
    JSON.stringify({ models: [{ slug: 'cache-plus-only', display_name: 'Plus Only' }] }),
    'utf8',
  );

  // Paseo config with codex-plus, a disabled entry, a missing dir entry, and secrets that must NOT be copied
  const paseoConfigPath = path.join(paseoDir, 'config.json');
  await fs.writeFile(
    paseoConfigPath,
    JSON.stringify({
      agents: {
        providers: {
          'codex-plus': {
            extends: 'codex',
            label: 'Codex Plus',
            enabled: true,
            env: {
              CODEX_HOME: plusCodexHome,
              OPENAI_API_KEY: 'sk-should-never-be-read',
            },
          },
          'codex-disabled': {
            extends: 'codex',
            label: 'Codex Disabled',
            enabled: false,
            env: { CODEX_HOME: plusCodexHome },
          },
          'codex-missing': {
            extends: 'codex',
            label: 'Codex Missing',
            enabled: true,
            env: { CODEX_HOME: path.join(root, 'does-not-exist') },
          },
          'claude-openrouter': {
            extends: 'claude',
            label: 'Claude OpenRouter',
            enabled: true,
            env: {
              ANTHROPIC_API_KEY: 'sk-ant-should-never-be-read',
              ANTHROPIC_AUTH_TOKEN: 'tok-should-never-be-read',
            },
          },
        },
      },
    }),
    'utf8',
  );

  const env: NodeJS.ProcessEnv = {
    ...process.env,
    PATH: [binDefault, binAlt, binClaude, path.dirname(process.execPath)].join(path.delimiter),
    Path: [binDefault, binAlt, binClaude, path.dirname(process.execPath)].join(path.delimiter),
    HOME: homeDir,
    USERPROFILE: homeDir,
    LOCALAPPDATA: path.join(root, 'localappdata'),
  };
  delete env.CODEX_HOME;

  return {
    root,
    homeDir,
    defaultCodexHome,
    plusCodexHome,
    paseoConfigPath,
    env,
    options: { env, homeDir, paseoConfigPath },
    cleanup: () => fs.rm(root, { recursive: true, force: true }),
  };
}

test('detects default, Paseo codex-plus, and secondary install with stable opaque hex IDs and no secret leakage', async () => {
  const fx = await setupFixture();
  try {
    const first = await detectAllInstances(fx.options);
    const second = await detectAllInstances(fx.options);

    assert.equal(first.installed.codex, true);
    assert.equal(first.installed.claude, true);
    assert.deepEqual(first.instances, second.instances);

    const codexInstances = first.instances.filter((i) => i.engine === 'codex');
    assert.equal(codexInstances.length, 3);
    assert.equal(codexInstances[0].id, '');
    assert.equal(codexInstances[0].label, 'Codex');

    const plus = codexInstances.find((i) => i.label === 'Codex Plus');
    assert.ok(plus, 'Codex Plus instance should be detected');
    assert.match(plus.id, HEX_ID_RE);

    const alt = codexInstances.find((i) => i.id !== '' && i.id !== plus.id);
    assert.ok(alt, 'Secondary codex executable should be detected');
    assert.match(alt.id, HEX_ID_RE);

    // Claude npm wrappers in the same dir must collapse into a single default instance,
    // and claude-openrouter (no distinct executable, only secrets) must not be added.
    const claudeInstances = first.instances.filter((i) => i.engine === 'claude');
    assert.equal(claudeInstances.length, 1);
    assert.equal(claudeInstances[0].id, '');

    // Verify internal resolved instance carries ONLY CODEX_HOME, never secret env keys
    const resolvedPlus = await resolveLocalAgentInstance('codex', plus.id, fx.options);
    assert.ok(resolvedPlus);
    assert.equal(resolvedPlus.codexHome, fx.plusCodexHome);
    assert.deepEqual(resolvedPlus.env, { CODEX_HOME: fx.plusCodexHome });
    assert.equal(resolvedPlus.env?.OPENAI_API_KEY, undefined);
  } finally {
    await fx.cleanup();
  }
});

test('resolveLocalAgentInstance strictly rejects unknown IDs, client paths, and cross-engine IDs without fallback', async () => {
  const fx = await setupFixture();
  try {
    const codexInstances = await detectLocalAgentInstances('codex', fx.options);
    const plus = codexInstances.find((i) => i.label === 'Codex Plus');
    assert.ok(plus);

    // Default works with empty string or undefined
    const def1 = await resolveLocalAgentInstance('codex', '', fx.options);
    const def2 = await resolveLocalAgentInstance('codex', undefined, fx.options);
    assert.equal(def1?.id, '');
    assert.equal(def2?.id, '');

    // Unknown hex ID must throw, never fall back
    await assert.rejects(
      () => resolveLocalAgentInstance('codex', 'deadbeefdeadbeefdeadbeef', fx.options),
      UnknownHarnessInstanceError,
    );

    // Client path injection must throw
    await assert.rejects(
      () => resolveLocalAgentInstance('codex', fx.plusCodexHome, fx.options),
      UnknownHarnessInstanceError,
    );
    await assert.rejects(
      () => resolveLocalAgentInstance('codex', '../.codex', fx.options),
      UnknownHarnessInstanceError,
    );

    // Uppercase hex must throw
    await assert.rejects(
      () => resolveLocalAgentInstance('codex', plus.id.toUpperCase(), fx.options),
      UnknownHarnessInstanceError,
    );

    // Cross-engine ID must throw
    await assert.rejects(
      () => resolveLocalAgentInstance('claude', plus.id, fx.options),
      UnknownHarnessInstanceError,
    );
  } finally {
    await fx.cleanup();
  }
});

test('listModels isolates CODEX_HOME and executable per instance (live server and offline cache fallback)', async () => {
  const fxLive = await setupFixture({ failServer: false });
  try {
    const codexInstances = await detectLocalAgentInstances('codex', fxLive.options);
    const plus = codexInstances.find((i) => i.label === 'Codex Plus')!;
    const alt = codexInstances.find((i) => i.id !== '' && i.id !== plus.id)!;

    const defModels = await listModels('codex', '', fxLive.options);
    const plusModels = await listModels('codex', plus.id, fxLive.options);
    const altModels = await listModels('codex', alt.id, fxLive.options);

    assert.deepEqual(defModels.map((m) => m.id), ['model-primary-(default)']);
    assert.deepEqual(plusModels.map((m) => m.id), ['model-primary-codex-plus']);
    assert.deepEqual(altModels.map((m) => m.id), ['model-alt-(default)']);

    await assert.rejects(
      () => listModels('codex', '0000000000000000deadbeef', fxLive.options),
      UnknownHarnessInstanceError,
    );
  } finally {
    await fxLive.cleanup();
  }

  // Offline fallback must read ONLY that instance's CODEX_HOME cache (no cross-talk)
  const fxOffline = await setupFixture({ failServer: true });
  try {
    const codexInstances = await detectLocalAgentInstances('codex', fxOffline.options);
    const plus = codexInstances.find((i) => i.label === 'Codex Plus')!;

    const defModels = await listModels('codex', '', fxOffline.options);
    const plusModels = await listModels('codex', plus.id, fxOffline.options);

    assert.deepEqual(defModels.map((m) => m.id), ['cache-default-only']);
    assert.deepEqual(plusModels.map((m) => m.id), ['cache-plus-only']);
  } finally {
    await fxOffline.cleanup();
  }
});

test('models.ts CLI contract: detect, per-instance query, and non-zero error on unknown nativeId', async () => {
  const fx = await setupFixture({ failServer: false });
  try {
    const { stdout: detectOut } = await execFileAsync(process.execPath, [MODELS_TS, 'detect'], {
      env: fx.env,
      windowsHide: true,
    });
    const detected = JSON.parse(detectOut) as {
      installed: Record<string, boolean>;
      instances: Array<{ engine: string; id: string; label: string }>;
    };
    assert.equal(detected.installed.codex, true);
    const plus = detected.instances.find((i) => i.engine === 'codex' && i.label === 'Codex Plus');
    assert.ok(plus);
    assert.match(plus.id, HEX_ID_RE);

    // Ensure no secret or raw path leaked into detect JSON
    assert.ok(!detectOut.includes('sk-should-never-be-read'));
    assert.ok(!detectOut.includes(fx.plusCodexHome));

    // Default model query (no nativeId)
    const { stdout: defOut } = await execFileAsync(process.execPath, [MODELS_TS, 'codex'], {
      env: fx.env,
      windowsHide: true,
    });
    assert.deepEqual(JSON.parse(defOut).models, ['model-primary-(default)']);

    // Instance model query with nativeId
    const { stdout: plusOut } = await execFileAsync(process.execPath, [MODELS_TS, 'codex', plus.id], {
      env: fx.env,
      windowsHide: true,
    });
    assert.deepEqual(JSON.parse(plusOut).models, ['model-primary-codex-plus']);

    // Unknown nativeId must exit non-zero and not output models
    await assert.rejects(
      () => execFileAsync(process.execPath, [MODELS_TS, 'codex', '0000000000000000deadbeef'], {
        env: fx.env,
        windowsHide: true,
      }),
      (err: any) => {
        assert.notEqual(err.code, 0);
        assert.equal(err.stdout.trim(), '');
        return true;
      },
    );
  } finally {
    await fx.cleanup();
  }
});

test('turn.ts CLI contract: runs selected nativeId with matching CODEX_HOME and errors on unknown nativeId', async () => {
  const fx = await setupFixture({ failServer: false });
  try {
    const codexInstances = await detectLocalAgentInstances('codex', fx.options);
    const plus = codexInstances.find((i) => i.label === 'Codex Plus')!;

    const runTurn = (payload: object) =>
      new Promise<{ code: number | null; events: any[] }>((resolve, reject) => {
        const child = spawn(process.execPath, [TURN_TS], {
          cwd: fx.root,
          env: fx.env,
          windowsHide: true,
          stdio: ['pipe', 'pipe', 'pipe'],
        });
        let stdout = '';
        child.stdout.on('data', (chunk) => { stdout += chunk; });
        child.on('error', reject);
        child.on('close', (code) => {
          const events = stdout.trim().split(/\r?\n/).filter(Boolean).map((line) => JSON.parse(line));
          resolve({ code, events });
        });
        child.stdin.write(JSON.stringify(payload) + '\n');
      });

    // Valid codex-plus nativeId runs with CODEX_HOME=plusCodexHome
    const okRes = await runTurn({
      engine: 'codex',
      nativeId: plus.id,
      agent: 'model-primary-codex-plus',
      text: 'hello',
    });
    assert.equal(okRes.code, 0);
    assert.ok(okRes.events.some((e) => e.done === true));
    const textEvent = okRes.events.find((e) => typeof e.text === 'string');
    assert.ok(textEvent?.text.includes(`CODEX_HOME=${fx.plusCodexHome}`));
    assert.ok(textEvent?.text.includes('TAG=primary'));

    const temp = await runTurn({engine:'codex', nativeId:plus.id, agent:'ephemeral-test', ephemeral:true, text:'auto'});
    assert.equal(temp.code,0);
    assert.ok(temp.events.some(e=>e.done));
    const retry = await runTurn({engine:'codex', nativeId:plus.id, agent:'test', text:'fake-502'});
    assert.equal(retry.code,1);
    assert.deepEqual(retry.events.find(e=>e.retry)?.retry,{count:1,http:'502'});
    assert.ok(retry.events.some(e=>e.error?.includes('HTTP 502')));
    assert.ok(!JSON.stringify(retry.events).includes('example.test'));

    // Unknown nativeId fails immediately without fallback
    const badRes = await runTurn({
      engine: 'codex',
      nativeId: '0000000000000000deadbeef',
      agent: 'model-primary-codex-plus',
      text: 'hello',
    });
    assert.notEqual(badRes.code, 0);
    assert.ok(badRes.events.some((e) => typeof e.error === 'string' && e.error.includes('实例')));
    assert.ok(!badRes.events.some((e) => e.done === true));
    const missingEn = await runTurn({
      engine: 'codex',
      nativeId: '0000000000000000deadbeef',
      agent: 'model-primary-codex-plus',
      contentLanguage: 'en',
      text: 'hello',
    });
    assert.notEqual(missingEn.code, 0);
    assert.ok(missingEn.events.some((e) => e.error === 'The host could not find the selected codex instance.'));
  } finally {
    await fx.cleanup();
  }
});

test('mergeInstanceEnv replaces case-insensitive env keys on win32', () => {
  const merged = mergeInstanceEnv({ codex_home: 'C:\\old' }, { CODEX_HOME: 'D:\\new' }, 'win32');
  assert.equal(merged.CODEX_HOME, 'D:\\new');
  assert.equal(merged.codex_home, undefined);
});

test('launch from a Paseo turn keeps the regular profile and the same Plus id', async () => {
  const fx = await setupFixture();
  try {
    const normal = await detectLocalAgentInstances('codex', fx.options);
    const fromTurn = { ...fx.options, env: { ...fx.env, CODEX_THREAD_ID: 'test', CODEX_HOME: fx.plusCodexHome } };
    const instances = await detectLocalAgentInstances('codex', fromTurn);
    assert.deepEqual(instances.map(i => i.id), normal.map(i => i.id));
    const primary = await resolveLocalAgentInstance('codex', '', fromTurn);
    assert.equal(primary?.env?.CODEX_HOME, fx.defaultCodexHome);
    assert.equal(instances.find(i => i.label === 'Codex Plus')?.env?.CODEX_HOME, fx.plusCodexHome);
  } finally {
    await fx.cleanup();
  }
});
