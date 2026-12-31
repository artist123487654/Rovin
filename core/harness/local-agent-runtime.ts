
import { createInterface } from 'node:readline';
import { runAcpTurn } from './acp.ts';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { runCodexTurn } from './codex-server.ts';
import { resolveNativeWrapperExe } from './agents.ts';

import type { ChatMessage, LocalAgentKind, ThinkingEffort, ToolCallEntry } from './types.ts';

export interface LocalAgentTurn {
  kind: LocalAgentKind;
  executable: string;
  cwd: string;
  model: string;
  effort: ThinkingEffort;
  commandPolicy?: string;
  onNativeControls?: (controls: import('./types.ts').NativeSelect[]) => void;
  sessionId?: string;
  ephemeral?: boolean;
  /** Native same-Harness fork source (executed via thread/fork, --fork-session, or session/fork). */
  forkFrom?: { sessionId: string; sourceCwd?: string };
  /** When forked from another project directory, enforce strict writing-workspace write sandbox. */
  forkWorkspaceIsolated?: boolean;
  /** Session harness workspace dir (e.g. ~/.yourradar/harness/<key>/workspace) where working copies live. */
  harnessWorkspaceDir?: string;
  skillRoot?: string;
  referenceImages?: string[];
  text: string;
  cliBridge?: { url: string; token: string } | null;
  signal: AbortSignal;
  onSession: (id: string) => Promise<void>;
  onText: (text: string) => void;
  onSummary?: (value:string) => void;
  onStatus?: (note: string | undefined) => void;
  onRetry?: (reason: string) => void;
  onChoice?: (detail:string,options:Array<{name:string;optionId:string;kind:string}>)=>Promise<string|undefined>;
  onApproval?: (request:{title:string;detail:string}) => Promise<boolean>;
  onTool?: (entry: ToolCallEntry) => void;
  onUsage: (usage: NonNullable<ChatMessage['usage']>) => void;
}

export function referenceImage(url:string) {
  const match = /^data:image\/(png|jpe?g|webp|gif);base64,([a-z0-9+/=]+)$/i.exec(url);
  if (!match) throw Error('Unsupported reference image. Use PNG, JPEG, WebP or GIF.');
  return {type:'image',mimeType:'image/'+(match[1]==='jpg'?'jpeg':match[1]),data:match[2]};
}

function abortError(): Error {
  return Object.assign(new Error('Cancelled'), { name: 'AbortError' });
}

export async function runLocalAgentTurn(opts: LocalAgentTurn, binDir = path.join(opts.cwd, "bin"), environment:NodeJS.ProcessEnv = process.env): Promise<void> {
  opts.signal.throwIfAborted();
  if (!['codex', 'antigravity', 'claude', 'opencode', 'cursor'].includes(opts.kind)) {
    throw new Error(`本机 Agent「${opts.kind}」暂未接入执行器，请改用 Codex、Antigravity、Claude Code、OpenCode、Cursor 或 API 模型。`);
  }
  const prompt = opts.text;
  const searchPath = binDir + path.delimiter + (environment.PATH ?? environment.Path ?? process.env.PATH ?? process.env.Path ?? '');
  const env = {...environment,PATH:searchPath,...(process.platform === 'win32' ? {Path:searchPath} : {}),
  };
  if (opts.kind === 'codex') return runCodexTurn(opts,env,prompt);
  const images = (opts.referenceImages ?? []).map(referenceImage);
  if (opts.kind !== 'claude') {
    const command = opts.kind === 'opencode' ? await resolveNativeWrapperExe(opts.executable,
      [path.join('node_modules','opencode-ai','bin','opencode.exe')]) : opts.executable;
    return runAcpTurn(opts,command,env,[{type:'text',text:prompt},...images]);
  }
  const command = await resolveNativeWrapperExe(opts.executable,
    [path.join('node_modules','@anthropic-ai','claude-code','bin','claude.exe')]);
  const effectivePolicy = opts.forkWorkspaceIsolated && opts.commandPolicy === 'bypassPermissions'
    ? 'default'
    : opts.commandPolicy;
  const args = ['-p','--input-format','stream-json','--output-format','stream-json','--verbose',
    '--permission-prompt-tool','stdio',
    ...(opts.model ? ['--model',opts.model] : []),
    ...(opts.effort !== 'auto' ? ['--effort',opts.effort] : []),
    ...(effectivePolicy ? ['--permission-mode',effectivePolicy] : []),
    ...(opts.forkFrom?.sessionId
      ? ['--resume', opts.forkFrom.sessionId, '--fork-session']
      : opts.sessionId
        ? ['--resume', opts.sessionId]
        : [])];
  const shell = process.platform === 'win32' && /\.(cmd|bat)$/i.test(command);
  if (shell && args.some(arg=>!/^[\w.:/@-]+$/.test(arg))) throw Error('请使用 Claude Code 原生可执行文件。');
  opts.signal.throwIfAborted();
  const child = spawn(command,args,{cwd:opts.cwd,env,windowsHide:true,shell,stdio:['pipe','pipe','pipe']});
  const abort = () => {child.kill();};
  opts.signal.addEventListener('abort',abort,{once:true});
  const send = (value:object) => child.stdin.write(JSON.stringify(value)+'\n');
  const calls = new Map<string,{name:string;summary:string}>();
  let stderr = '', savedSession = false, finished = false, failure = '';
  child.on('error',err=>{failure=err.message;});
  child.stdin.on('error',()=>{});
  child.stderr.on('data',chunk=>{stderr=(stderr+chunk).slice(-600);});
  try {
    const lines = createInterface({input:child.stdout});
    const content = [{type:'text',text:prompt},...images.map(i=>({type:'image',
      source:{type:'base64',media_type:i.mimeType,data:i.data}}))];
    send({type:'user',message:{role:'user',content},parent_tool_use_id:null,session_id:opts.sessionId || ''});
    for await (const line of lines) {
      let event;
      try {event=JSON.parse(line);} catch {continue;}
      if (!savedSession && event.session_id) {
        savedSession = true;
        await opts.onSession(event.session_id);
      }
      if (event.type === 'control_request') {
        const req = event.request;
        const detail = [opts.cwd,req?.tool_name,JSON.stringify(req?.input,null,2)].join('\n\n');
        const allow = req?.subtype === 'can_use_tool' && req.tool_name && req.input &&
          !opts.signal.aborted && await opts.onApproval?.({title:'执行操作',detail});
        send({type:'control_response',response:{subtype:'success',request_id:event.request_id,
          response:allow && !opts.signal.aborted ? {behavior:'allow',updatedInput:req.input} : {behavior:'deny',message:'操作未获授权。'}}});
      } else if (event.type === 'assistant') {
        const chunks:string[] = [];
        for (const block of event.message?.content ?? []) {
          if (block.type === 'text') chunks.push(block.text);
          else if (block.type === 'tool_use') {
            const subject = block.input?.command ?? block.input?.file_path ?? block.input?.path;
            const info = {name:block.name,summary:typeof subject==='string'?subject:block.name,detail:typeof subject==='string'?subject:undefined};
            calls.set(block.id,info);
            opts.onTool?.({id:block.id,...info,status:'running'});
          }
        }
        if (chunks.length) opts.onText(chunks.join(''));
      } else if (event.type === 'user') {
        for (const block of event.message?.content ?? []) {
          const info = calls.get(block.tool_use_id);
          if (info) opts.onTool?.({id:block.tool_use_id,...info,status:block.is_error?'error':'done'});
        }
      } else if (event.type === 'result') {
        finished = true;
        if (event.is_error) failure = event.result || event.errors?.join('\n') || 'Claude Code 执行失败';
        else if (event.result) opts.onText(event.result.trimEnd());
        const u = event.usage;
        if (u) {
          const cachedTokens = u.cache_read_input_tokens ?? 0;
          opts.onUsage({promptTokens:u.input_tokens,completionTokens:u.output_tokens,cachedTokens,separateCache:true,
            totalTokens:u.input_tokens+u.output_tokens+cachedTokens,estimated:false});
        }
        child.stdin.end();
      } else if (event.type === 'error') failure = event.error?.message || event.message;
    }
    opts.signal.throwIfAborted();
    if (failure || !finished) throw Error(failure || stderr || 'Claude Code 未完成本轮请求。');
  } finally {
    opts.signal.removeEventListener('abort',abort);
    if (child.exitCode === null) child.kill();
  }
}
