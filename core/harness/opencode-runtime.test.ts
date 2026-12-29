import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { once } from 'node:events';

import { createUsageTap, extractUsage, runNativeTurn, type UsageTotals } from './opencode-runtime.ts';

async function pipeTap(isSse: boolean, chunks: Buffer[]): Promise<{ out: Buffer; usages: UsageTotals[] }> {
  const usages: UsageTotals[] = [];
  const tap = createUsageTap(isSse, (u) => usages.push(u));
  const out: Buffer[] = [];
  tap.on('data', (c: Buffer) => out.push(c));
  for (const chunk of chunks) tap.write(chunk);
  tap.end();
  await once(tap, 'end');
  return { out: Buffer.concat(out), usages };
}

test('extractUsage parses OpenAI, DeepSeek, and fallback fields while ignoring empty usage', () => {
  assert.deepEqual(
    extractUsage({ usage: { prompt_tokens: 100, completion_tokens: 20, total_tokens: 0, prompt_tokens_details: { cached_tokens: 15 } } }),
    { promptTokens: 100, completionTokens: 20, cachedTokens: 15, totalTokens: 120 },
  );
  assert.deepEqual(
    extractUsage({ usage: { prompt_tokens: 80, completion_tokens: 10, prompt_cache_hit_tokens: 30 } }),
    { promptTokens: 80, completionTokens: 10, cachedTokens: 30, totalTokens: 90 },
  );
  assert.deepEqual(
    extractUsage({ usage: { input_tokens: 50, output_tokens: 5, cache_read_input_tokens: 10, total_tokens: 55 } }),
    { promptTokens: 50, completionTokens: 5, cachedTokens: 10, totalTokens: 55 },
  );
  assert.equal(extractUsage({ usage: null }), null);
  assert.equal(extractUsage({ usage: {} }), null);
  assert.equal(extractUsage({ usage: { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 } }), null);
});

test('createUsageTap handles split SSE UTF-8, duplicate cumulative chunks, oversize lines, and early close', async () => {
  const payload = [
    'data: {"choices":[{"delta":{"content":"你好世界"}}],"usage":{"prompt_tokens":100,"completion_tokens":5,"total_tokens":105}}\r\n\r\n',
    'data: {"choices":[],"usage":{"prompt_tokens":100,"completion_tokens":20,"total_tokens":120,"prompt_tokens_details":{"cached_tokens":10}}}\n\n',
    'data: {"choices":[],"usage":null}\n\n',
    'data: [DONE]\n\n',
  ].join('');
  const raw = Buffer.from(payload, 'utf8');
  const split: Buffer[] = [];
  for (let i = 0; i < raw.length; i += 7) split.push(raw.subarray(i, i + 7));
  const { out, usages } = await pipeTap(true, split);
  assert.deepEqual(out, raw);
  assert.deepEqual(usages, [{ promptTokens: 100, completionTokens: 20, cachedTokens: 10, totalTokens: 120 }]);

  // Oversize line is skipped without corrupting stream or dropping later usage
  const huge = Buffer.from(`data: {"text":"${'x'.repeat(1_100_000)}"}\n\ndata: {"usage":{"prompt_tokens":12,"completion_tokens":3,"total_tokens":15}}\n\n`);
  const over = await pipeTap(true, [huge]);
  assert.equal(over.out.length, huge.length);
  assert.deepEqual(over.usages, [{ promptTokens: 12, completionTokens: 3, cachedTokens: 0, totalTokens: 15 }]);

  // Early destroy after usage commits once without duplicating
  const earlyUsages: UsageTotals[] = [];
  const earlyTap = createUsageTap(true, (u) => earlyUsages.push(u));
  earlyTap.on('error', () => {});
  earlyTap.resume();
  earlyTap.write(Buffer.from('data: {"usage":{"prompt_tokens":9,"completion_tokens":2,"total_tokens":11}}\n\n'));
  earlyTap.destroy();
  assert.deepEqual(earlyUsages, [{ promptTokens: 9, completionTokens: 2, cachedTokens: 0, totalTokens: 11 }]);
});

test('runNativeTurn sums streaming + non-streaming multi-request usage, preserves live streaming, and closes relay', async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'yourradar-opencode-usage-'));
  let releaseChunk2!: () => void;
  const chunk2Gate = new Promise<void>((r) => { releaseChunk2 = r; });
  let step = 0;
  const upstream = http.createServer(async (req, res) => {
    const chunks: Buffer[] = [];
    for await (const c of req) chunks.push(c);
    if (req.url === '/release') { releaseChunk2(); res.writeHead(200).end('ok'); return; }
    assert.equal(req.headers.authorization, 'Bearer secret-upstream-key');
    step++;
    if (step === 1) {
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      res.write('data: {"choices":[{"delta":{"content":"part1"}}],"usage":{"prompt_tokens":100,"completion_tokens":5,"total_tokens":105}}\n\n');
      await chunk2Gate;
      res.write('data: {"choices":[{"delta":{"content":"-part2"}}],"usage":{"prompt_tokens":100,"completion_tokens":20,"total_tokens":120,"prompt_tokens_details":{"cached_tokens":10}}}\n\n');
      res.write('data: [DONE]\n\n');
      res.end();
    } else if (step === 2) {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({
        choices: [{ message: { role: 'assistant', content: 'tool-2' } }],
        usage: { prompt_tokens: 250, completion_tokens: 30, total_tokens: 280, prompt_cache_hit_tokens: 50 },
      }));
    } else {
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      res.end('data: {"choices":[{"delta":{"content":"final"}}],"usage":{"prompt_tokens":400,"completion_tokens":40,"total_tokens":440,"prompt_tokens_details":{"cached_tokens":100}}}\n\n');
    }
  });
  upstream.listen(0, '127.0.0.1');
  await once(upstream, 'listening');
  const upstreamPort = (upstream.address() as import('node:net').AddressInfo).port;
  let relayUrl = '';

  const acpScript = `
    const readline = require('node:readline');
    const cfg = JSON.parse(process.env.OPENCODE_CONFIG_CONTENT);
    const provider = Object.values(cfg.provider)[0];
    const base = provider.options.baseURL;
    const key = provider.options.apiKey;
    const send = (v) => process.stdout.write(JSON.stringify(v) + '\\n');
    readline.createInterface({ input: process.stdin }).on('line', async (line) => {
      const { method, id } = JSON.parse(line);
      if (method === 'initialize') return send({ id, result: {} });
      if (method === 'session/new') return send({ id, result: { sessionId: 's1', models: { currentModelId: cfg.model, availableModels: [{ modelId: cfg.model }] } } });
      if (method === 'session/prompt') {
        send({ method: 'session/update', params: { sessionId: 's1', update: { sessionUpdate: 'agent_message_chunk', content: { type: 'text', text: base } } } });
        // Security checks on relay
        const badAuth = await fetch(base + '/chat/completions', { method: 'POST', headers: { authorization: 'Bearer wrong' }, body: '{}' });
        if (badAuth.status !== 403) throw new Error('badAuth ' + badAuth.status);
        const badOrigin = await fetch(base + '/chat/completions', { method: 'POST', headers: { authorization: 'Bearer ' + key, origin: 'https://evil.example' }, body: '{}' });
        if (badOrigin.status !== 403) throw new Error('badOrigin ' + badOrigin.status);
        // Req 1: verify true streaming (chunk 1 arrives before chunk 2 is released)
        const r1 = await fetch(base + '/chat/completions', {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key },
          body: JSON.stringify({ model: 'm-test', stream: true, messages: [] }),
        });
        const reader = r1.body.getReader();
        const first = await reader.read();
        const firstText = Buffer.from(first.value).toString('utf8');
        if (!firstText.includes('part1')) throw new Error('stream buffered');
        await fetch('http://127.0.0.1:${upstreamPort}/release');
        let rest = firstText;
        for (;;) {
          const next = await reader.read();
          if (next.done) break;
          rest += Buffer.from(next.value).toString('utf8');
        }
        if (!rest.includes('-part2')) throw new Error('missing part2');
        // Req 2: non-streaming JSON
        const r2 = await fetch(base + '/chat/completions', {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key },
          body: JSON.stringify({ model: 'm-test', stream: false, messages: [] }),
        });
        const j2 = await r2.json();
        if (j2.choices[0].message.content !== 'tool-2') throw new Error('bad json');
        // Req 3: streaming SSE without [DONE]
        const r3 = await fetch(base + '/chat/completions', {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key },
          body: JSON.stringify({ model: 'm-test', stream: true, messages: [] }),
        });
        await r3.text();
        // Mimic real OpenCode ACP bug: only reports last step's usage
        return send({ id, result: { stopReason: 'end_turn', usage: { inputTokens: 300, outputTokens: 40, cachedReadTokens: 100, totalTokens: 440 } } });
      }
      send({ id, result: {} });
    });
  `;
  await fs.writeFile(path.join(dir, 'acp'), acpScript, 'utf8');

  const usages: Array<Record<string, number | boolean | undefined>> = [];
  try {
    await runNativeTurn({
      kind: 'opencode',
      executable: process.execPath,
      cwd: dir,
      root: dir,
      endpoint: `http://127.0.0.1:${upstreamPort}/v1`,
      apiKey: 'secret-upstream-key',
      model: 'm-test',
      effort: 'auto',
      text: 'hi',
      signal: AbortSignal.timeout(15000),
      onSession: async () => {},
      onText: (t) => { relayUrl = t; },
      onUsage: (u) => usages.push(u),
    });
    assert.deepEqual(usages, [{
      promptTokens: 750,
      completionTokens: 90,
      cachedTokens: 160,
      totalTokens: 840,
      estimated: false,
    }]);
    // Relay must be closed after turn completes (no port/connection leak)
    await assert.rejects(() => fetch(relayUrl + '/chat/completions', { method: 'POST' }));
  } finally {
    upstream.close();
    upstream.closeAllConnections();
    await fs.rm(dir, { recursive: true, force: true, maxRetries: 10, retryDelay: 50 });
  }
});

test('runNativeTurn falls back to ACP usage when upstream omits usage and preserves spent usage on error', async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'yourradar-opencode-fallback-'));
  let mode: 'fallback' | 'partial' = 'fallback';
  let partialStep = 0;
  const upstream = http.createServer(async (req, res) => {
    for await (const _ of req) {}
    if (mode === 'fallback') {
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      res.end('data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n');
    } else if (++partialStep === 1) {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ choices: [{ message: { content: 's1' } }], usage: { prompt_tokens: 120, completion_tokens: 15, total_tokens: 135 } }));
    } else {
      res.writeHead(500, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ error: 'boom', usage: { prompt_tokens: 999, completion_tokens: 999, total_tokens: 1998 } }));
    }
  });
  upstream.listen(0, '127.0.0.1');
  await once(upstream, 'listening');
  const upstreamPort = (upstream.address() as import('node:net').AddressInfo).port;

  await fs.writeFile(path.join(dir, 'acp'), `
    const readline = require('node:readline');
    const cfg = JSON.parse(process.env.OPENCODE_CONFIG_CONTENT);
    const provider = Object.values(cfg.provider)[0];
    const base = provider.options.baseURL;
    const key = provider.options.apiKey;
    const send = (v) => process.stdout.write(JSON.stringify(v) + '\\n');
    readline.createInterface({ input: process.stdin }).on('line', async (line) => {
      const { method, id, params } = JSON.parse(line);
      if (method === 'initialize') return send({ id, result: {} });
      if (method === 'session/new') return send({ id, result: { sessionId: 's1', models: { currentModelId: cfg.model, availableModels: [{ modelId: cfg.model }] } } });
      if (method === 'session/prompt') {
        const text = params.prompt[0].text;
        const call = () => fetch(base + '/chat/completions', {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key },
          body: JSON.stringify({ model: 'm-test', stream: text === 'fallback', messages: [] }),
        }).then((r) => r.text());
        await call();
        if (text === 'partial') {
          await call();
          return send({ id, result: { stopReason: 'max_tokens' } });
        }
        send({ method: 'session/update', params: { sessionId: 's1', update: { sessionUpdate: 'agent_message_chunk', content: { type: 'text', text: 'ok' } } } });
        return send({ id, result: { stopReason: 'end_turn', usage: { inputTokens: 70, outputTokens: 10, cachedReadTokens: 5, totalTokens: 80 } } });
      }
      send({ id, result: {} });
    });
  `, 'utf8');

  try {
    const u1: Array<Record<string, number | boolean | undefined>> = [];
    await runNativeTurn({
      kind: 'opencode', executable: process.execPath, cwd: dir, root: dir,
      endpoint: `http://127.0.0.1:${upstreamPort}/v1`, apiKey: 'k', model: 'm-test', effort: 'auto',
      text: 'fallback', signal: AbortSignal.timeout(15000),
      onSession: async () => {}, onText: () => {}, onUsage: (u) => u1.push(u),
    });
    assert.deepEqual(u1, [{ promptTokens: 70, completionTokens: 10, cachedTokens: 5, totalTokens: 80, estimated: false }]);

    mode = 'partial';
    const u2: Array<Record<string, number | boolean | undefined>> = [];
    await assert.rejects(() => runNativeTurn({
      kind: 'opencode', executable: process.execPath, cwd: dir, root: dir,
      endpoint: `http://127.0.0.1:${upstreamPort}/v1`, apiKey: 'k', model: 'm-test', effort: 'auto',
      text: 'partial', signal: AbortSignal.timeout(15000),
      onSession: async () => {}, onText: () => {}, onUsage: (u) => u2.push(u),
    }), /Incomplete ACP turn/);
    assert.deepEqual(u2, [{ promptTokens: 120, completionTokens: 15, cachedTokens: 0, totalTokens: 135, estimated: false }]);
  } finally {
    upstream.close();
    upstream.closeAllConnections();
    await fs.rm(dir, { recursive: true, force: true, maxRetries: 10, retryDelay: 50 });
  }
});
