import crypto from 'node:crypto';
import http from 'node:http';
import path from 'node:path';
import { once } from 'node:events';
import { Readable, Transform } from 'node:stream';
import { StringDecoder } from 'node:string_decoder';

import { runLocalAgentTurn, type LocalAgentTurn } from './local-agent-runtime.ts';
import type { ChatMessage } from './types.ts';


export interface DomainTool {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
}
export interface ToolResult {
  previewPath?: string;
  content: Array<{ type: 'text'; text: string } | { type: 'image'; data: string; mimeType: string }>;
  isError?: boolean;
}
export interface NativeTurn extends LocalAgentTurn {
  root: string;

  endpoint: string;
  apiKey: string;
}
export interface UsageTotals {
  promptTokens: number; completionTokens: number; cachedTokens: number; totalTokens: number;
}

const MAX_SSE_LINE_BYTES = 1024 * 1024;
const MAX_JSON_BODY_BYTES = 4 * 1024 * 1024;
const nonNeg = (v: unknown) => typeof v === 'number' && Number.isFinite(v) && v >= 0 ? v : undefined;

export function extractUsage(payload: unknown): UsageTotals | null {
  const u = payload && typeof payload === 'object' ? (payload as Record<string, unknown>).usage : null;
  if (!u || typeof u !== 'object') return null;
  const r = u as Record<string, unknown>;
  const p = nonNeg(r.prompt_tokens) ?? nonNeg(r.input_tokens);
  const c = nonNeg(r.completion_tokens) ?? nonNeg(r.output_tokens);
  const t = nonNeg(r.total_tokens);
  if (p === undefined && c === undefined && t === undefined) return null;
  const promptTokens = p ?? 0, completionTokens = c ?? 0;
  const d = (r.prompt_tokens_details ?? r.input_tokens_details) as Record<string, unknown> | undefined;
  const cachedTokens = nonNeg(r.prompt_cache_hit_tokens) ?? nonNeg(d?.cached_tokens) ??
    nonNeg(r.cache_read_input_tokens) ?? nonNeg(r.cached_tokens) ?? 0;
  const totalTokens = t && t > 0 ? t : promptTokens + completionTokens;
  return promptTokens || completionTokens || totalTokens ? { promptTokens, completionTokens, cachedTokens, totalTokens } : null;
}

export function createUsageTap(isSse: boolean, onUsage: (usage: UsageTotals) => void): Transform {
  let committed = false, latest: UsageTotals | null = null;
  const commit = () => { if (!committed) { committed = true; if (latest) onUsage(latest); } };
  if (isSse) {
    const decoder = new StringDecoder('utf8');
    let lineBuf = '', lineOver = false, eventData: string[] = [], eventBytes = 0, eventOver = false;
    const clear = () => { lineBuf = ''; eventData = []; eventBytes = 0; };
    const parseRaw = (raw: string) => {
      if (raw.includes('"usage"')) { try { const u = extractUsage(JSON.parse(raw)); if (u) latest = u; } catch {} }
    };
    const dispatch = () => {
      const lines = eventData, over = eventOver;
      eventData = []; eventBytes = 0; eventOver = false;
      if (over || !lines.length) return;
      const raw = lines.join('\n').trim();
      if (!raw) return;
      if (raw === '[DONE]') { commit(); return; }
      if (!raw.includes('"usage"')) return;
      try { const u = extractUsage(JSON.parse(raw)); if (u) latest = u; }
      catch { for (const item of lines) parseRaw(item.trim()); }
    };
    const handleLine = (rawLine: string) => {
      const line = rawLine.endsWith('\r') ? rawLine.slice(0, -1) : rawLine;
      if (!line) { dispatch(); return; }
      if (!line.startsWith('data:')) return;
      const part = line[5] === ' ' ? line.slice(6) : line.slice(5);
      if (part.trim() === '[DONE]') { dispatch(); commit(); return; }
      if (eventOver) return;
      if ((eventBytes += part.length) > MAX_SSE_LINE_BYTES) { eventOver = true; eventData = []; return; }
      eventData.push(part);
    };
    const feed = (text: string) => {
      let start = 0;
      for (let nl = text.indexOf('\n'); nl !== -1; nl = text.indexOf('\n', start)) {
        const seg = text.slice(start, nl); start = nl + 1;
        if (lineOver) { lineOver = false; lineBuf = ''; continue; }
        if (lineBuf.length + seg.length > MAX_SSE_LINE_BYTES) { lineBuf = ''; continue; }
        handleLine(lineBuf + seg); lineBuf = '';
      }
      const rest = text.slice(start);
      if (!rest || lineOver) return;
      if (lineBuf.length + rest.length > MAX_SSE_LINE_BYTES) { lineOver = true; lineBuf = ''; }
      else lineBuf += rest;
    };
    const finish = () => {
      if (committed) return;
      const tail = decoder.end();
      if (tail) feed(tail);
      if (!lineOver && lineBuf) handleLine(lineBuf);
      dispatch(); commit();
    };
    return new Transform({
      transform(chunk, _enc, cb) {
        try { if (!committed) feed(decoder.write(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk))); } catch {}
        cb(null, chunk);
      },
      flush(cb) { try { finish(); } catch {} clear(); cb(); },
      destroy(err, cb) { try { finish(); } catch {} clear(); cb(err); },
    });
  }
  let chunks: Buffer[] = [], bytes = 0, over = false;
  const clear = () => { chunks = []; bytes = 0; };
  return new Transform({
    transform(chunk, _enc, cb) {
      try {
        if (!over) {
          const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
          if ((bytes += buf.length) > MAX_JSON_BODY_BYTES) { over = true; chunks = []; }
          else chunks.push(buf);
        }
      } catch {}
      cb(null, chunk);
    },
    flush(cb) {
      try { if (!over && chunks.length) { latest = extractUsage(JSON.parse(Buffer.concat(chunks).toString('utf8'))); commit(); } } catch {}
      clear(); cb();
    },
    destroy(err, cb) { clear(); cb(err); },
  });
}

function inferApiModelLimits(modelId: string): { context: number; output: number } {
  const id = modelId.toLowerCase();
  if (/gemini/.test(id)) return { context: 1_000_000, output: 32_768 };
  if (/claude/.test(id)) return { context: 200_000, output: 16_384 };
  if (/gpt-5|o1|o3|o4/.test(id)) return { context: 200_000, output: 32_768 };
  if (/deepseek/.test(id)) return { context: 128_000, output: 16_384 };
  if (/qwen|glm|kimi|moonshot|minimax/.test(id)) return { context: 128_000, output: 16_384 };
  return { context: 128_000, output: 16_384 };
}

/** The CLI receives a short-lived loopback credential. Only Electron has the provider key. */
export async function runNativeTurn(opts: NativeTurn) {
  const {apiKey,endpoint,root,...turn} = opts;
  const token = crypto.randomBytes(32).toString('hex');
  const target = endpoint.replace(/\/+$/, '');
  const url = target.endsWith('/chat/completions') ? target : target+'/chat/completions';
  const provider = 'yourradar-'+crypto.createHash('sha256').update(url).digest('hex').slice(0,12);
  const totals: UsageTotals = { promptTokens: 0, completionTokens: 0, cachedTokens: 0, totalTokens: 0 };
  let usageCount = 0, finalized = false;
  let fallbackUsage: NonNullable<ChatMessage['usage']> | undefined;
  const relayAbort = new AbortController();
  const addUsage = (u: UsageTotals) => {
    if (finalized) return;
    totals.promptTokens += u.promptTokens;
    totals.completionTokens += u.completionTokens;
    totals.cachedTokens += u.cachedTokens;
    totals.totalTokens += u.totalTokens;
    usageCount += 1;
  };
  const relay = http.createServer(async (req,res)=>{
    if (req.method!=='POST' || req.url!=='/v1/chat/completions' || req.headers.origin ||
        req.headers.authorization!=='Bearer '+token || opts.signal.aborted) {
      res.writeHead(403).end(); return;
    }
    const controller = new AbortController();
    res.once('close',()=>controller.abort());
    try {
      const chunks: Buffer[] = [];
      for await (const chunk of req) chunks.push(chunk);
      let body=Buffer.concat(chunks);
      const payload=JSON.parse(body.toString());
      if (opts.effort && opts.effort!=='auto') {
        payload.reasoning_effort=opts.effort;
        body=Buffer.from(JSON.stringify(payload));
      }
      if (payload.model!==opts.model) { res.writeHead(403).end(); return; }
      const isAnthropic = /^https:\/\/api\.anthropic\.com(?:\/|$)/i.test(url);
      const response = await fetch(url,{
        method:'POST',redirect:'error',body,
        signal:AbortSignal.any([controller.signal,relayAbort.signal,opts.signal]),
        headers:{
          'content-type':'application/json',
          authorization:'Bearer '+apiKey,
          ...(isAnthropic ? {'x-api-key':apiKey,'anthropic-version':'2023-06-01'} : {}),
        },
      });
      const contentType = response.headers.get('content-type') || 'application/json';
      res.writeHead(response.status,{'content-type':contentType});
      if (!response.body) { res.end(); return; }
      const upstream = Readable.fromWeb(response.body as never);
      if (!response.ok) { upstream.on('error',()=>res.destroy()).pipe(res); return; }
      const isSse = /text\/event-stream/i.test(contentType) || (payload.stream === true && !/json/i.test(contentType));
      const tap = createUsageTap(isSse, addUsage);
      upstream.on('error',()=>{ tap.destroy(); res.destroy(); });
      tap.on('error',()=>{ upstream.destroy(); res.destroy(); });
      res.once('close',()=>{ if (!res.writableFinished) { upstream.destroy(); tap.destroy(); } });
      upstream.pipe(tap).pipe(res);
    } catch {
      if (!res.headersSent) res.writeHead(502);
      res.end('Provider connection failed');
    }
  });
  opts.signal.throwIfAborted();
  relay.listen(0,'127.0.0.1');
  await once(relay,'listening');
  try {
    const port=(relay.address() as import('node:net').AddressInfo).port;
    const inherited=process.env.OPENCODE_CONFIG_CONTENT;
    const config=inherited ? JSON.parse(inherited) : {};
    const model=provider+'/'+opts.model;
    const harnessDir = root;
    const harnessPosix = harnessDir.replace(/\\/g, '/');
    const existingExt = typeof config.permission?.external_directory === 'object' && config.permission.external_directory
      ? config.permission.external_directory
      : {};
    const content={...config,model,
      permission:{
        ...config.permission,
        external_directory:{
          ...existingExt,
          [harnessDir]:'allow',
          [harnessDir + path.sep + '*']:'allow',
          [harnessPosix]:'allow',
          [harnessPosix + '/*']:'allow',
        },
      },
      provider:{...config.provider,[provider]:{
      npm:'@ai-sdk/openai-compatible',name:'Rovin',
      options:{baseURL:'http://127.0.0.1:'+port+'/v1',apiKey:token},
      models:{[opts.model]:{
        name:opts.model,
        attachment:true,
        reasoning:true,
        temperature:true,
        tool_call:true,
        limit:inferApiModelLimits(opts.model),
        modalities:{input:['text','image','pdf'],output:['text']},
      }},
    }}};
    await runLocalAgentTurn(
      {...turn,model,onUsage:(u)=>{ fallbackUsage = u; }},
      undefined,
      {...process.env,OPENCODE_CONFIG_CONTENT:JSON.stringify(content)},
    );
  } finally {
    finalized = true;
    relayAbort.abort();
    relay.close();
    relay.closeAllConnections();
    if (usageCount > 0) turn.onUsage?.({...totals, estimated: false});
    else if (fallbackUsage) turn.onUsage?.(fallbackUsage);
  }
}
