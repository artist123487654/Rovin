import { connectStdio } from './stdio-rpc.ts';
import { codexLaunch } from './agents.ts';
import type { LocalAgentTurn } from './local-agent-runtime.ts';

export async function connectCodex(executable:string, cwd:string, env = process.env, events?:Parameters<typeof connectStdio>[5], skillRoot?: string, signal?: AbortSignal) {
  const launch = codexLaunch(executable, ['app-server'], env);
  const {call,send,close} = connectStdio(launch.command, launch.args,
    cwd, launch.env, 'Codex', events, false, launch.shell);
  const stop = () => close();
  signal?.addEventListener('abort', stop, {once: true});
  try {
    await call('initialize',{clientInfo:{name:'yourradar',title:'Rovin',version:'0.1.0'}});
    send({method:'initialized'});
    if (skillRoot) {
      await call('skills/extraRoots/set', { extraRoots: [skillRoot] }).catch(error => {
        // Older App Servers discover the aliases through their native directories.
        if (!/unknown|not found|unsupported/i.test(String(error))) throw error;
      });
    }
    return {call, close() {
      signal?.removeEventListener('abort', stop);
      close();
    }};
  } catch(error) { close(); throw error; }
}

export async function runCodexTurn(opts:LocalAgentTurn, env:NodeJS.ProcessEnv, prompt:string,
  connect = connectCodex) {
  let threadId = '', turnId = '', text = '';
  const pending = new Map<string,string>();
  let summaryItem = '', summaryIndex = -1, summary = '';
  let finish!: (error?: Error) => void;
  const completed = new Promise<Error|undefined>(resolve => { finish = resolve; });
  const matches = (p:any) => !!threadId && p.threadId === threadId && (!turnId || !p.turnId || p.turnId === turnId);
  const server = await connect(opts.executable,opts.cwd,env,{
    disconnected:finish,
    async request(method,p) {
      const permissions = method === 'item/permissions/requestApproval';
      const files = method === 'item/fileChange/requestApproval';
      if (!permissions && !files && method !== 'item/commandExecution/requestApproval') throw Error('Unsupported request');
      const network = p.networkApprovalContext;
      const subject = permissions ? JSON.stringify(p.permissions,null,2)
        : network ? JSON.stringify(network) : files ? pending.get(p.itemId) ?? p.grantRoot : p.command ?? pending.get(p.itemId);
      const canAccept = !p.availableDecisions || p.availableDecisions.includes('accept');
      const detail = [p.cwd ?? opts.cwd,subject,p.reason].filter(Boolean).join('\n\n');
      if (!permissions && opts.onChoice && matches(p) && !opts.signal.aborted && p.availableDecisions?.length) {
        const choices = p.availableDecisions.map((decision: unknown, index: number) => ({
          optionId: String(index), name: typeof decision === 'string' ? decision : JSON.stringify(decision),
          kind: typeof decision === 'string' ? decision : Object.keys(decision as object)[0],
        }));
        const selected = await opts.onChoice(detail, choices);
        return {decision: selected !== undefined && !opts.signal.aborted && matches(p)
          ? p.availableDecisions[Number(selected)] ?? 'cancel' : 'cancel'};
      }
      let accepted = false;
      if (matches(p) && subject && canAccept && !opts.signal.aborted) {
        const title = permissions ? 'permissions' : network ? 'network' : files ? 'files' : 'command';
        accepted = await opts.onApproval?.({title,detail}) ?? false;
      }
      accepted &&= !opts.signal.aborted && matches(p);
      return permissions ? {permissions:accepted ? p.permissions : {},scope:'turn'}
        : {decision: accepted ? 'accept' : 'decline'};
    },
    notify(method,p) {
      if (!matches(p)) return;
      if (method === 'error') {
        const reason = p.error?.message || 'Model connection failed';
        if (p.willRetry) {
          opts.onRetry?.(reason);
          opts.onStatus?.('Codex is retrying…');
        }
        else finish(Error(reason));
      } else if (method === 'turn/completed' && (!turnId || turnId === p.turn?.id)) {
        finish(p.turn?.status === 'completed' ? undefined : Error(p.turn?.error?.message || (p.turn?.status === 'interrupted' ? 'Codex was interrupted' : 'Codex did not complete the turn (' + (p.turn?.status || 'unknown') + ')')));
      } else if (method === 'item/reasoning/summaryTextDelta' && typeof p.delta==='string') {
        if (summaryItem!==p.itemId || summaryIndex!==p.summaryIndex) summary='';
        summaryItem=p.itemId;
        summaryIndex=p.summaryIndex;
        summary=(summary+p.delta).slice(0,600);
        opts.onSummary?.(summary);
      } else if (method === 'item/agentMessage/delta') {
        if (!text) opts.onStatus?.(undefined);
        text += p.delta ?? '';
        opts.onText(text);
      } else if (method === 'thread/tokenUsage/updated') {
        const t = p.tokenUsage?.total;
        if (t) opts.onUsage({promptTokens:t.inputTokens,completionTokens:t.outputTokens,cachedTokens:t.cachedInputTokens,
          totalTokens:t.totalTokens,estimated:false});
      } else if (method === 'thread/compacted' || /compact/i.test(method)) {
        opts.onStatus?.('Conversation context compacted');
      } else if (method === 'item/started' || method === 'item/completed') {
        const item = p.item;
        if (!item?.id) return;
        const done = method === 'item/completed';
        if (item.type === 'contextCompaction' || /compact/i.test(String(item.type ?? ''))) {
          opts.onStatus?.('Conversation context compacted');
          return;
        }
        if (item.type === 'reasoning') {
          const last = Array.isArray(item.summary) && item.summary.at(-1);
          if (done && typeof last==='string' && last.trim()) opts.onSummary?.(last.slice(0,600));
          return;
        }
        if (item.type === 'agentMessage') {
          if (done && item.text) opts.onText(text = item.text);
          return;
        }
        if (item.type === 'userMessage') return;
        opts.onStatus?.(undefined);
        const label = item.command ?? item.changes?.map?.((change:any) => change.path).join('\n') ??
          item.query ?? (item.server && item.tool ? item.server + ' / ' + item.tool : item.tool) ?? item.type;
        if (done) {pending.delete(item.id);}
        else if (label) {pending.set(item.id,label);}
        opts.onTool?.({id:item.id,name:item.type,summary:label, detail:label === item.type ? undefined : label,
          status:!done?'running':item.status === 'failed' || item.status === 'declined' || item.error || item.exitCode ? 'error':'done'});
      }
    },
  }, opts.skillRoot);
  const abort = () => {
    if (turnId) void server.call('turn/interrupt',{threadId,turnId}).catch(()=>{});
    finish(Object.assign(Error('Cancelled'),{name:'AbortError'}));
  };
  opts.signal.addEventListener('abort',abort,{once:true});
  try {
    opts.signal.throwIfAborted();
    const isolated = opts.forkWorkspaceIsolated === true;
    const full = !isolated && opts.commandPolicy === 'danger-full-access';
    const review = isolated
      ? { approvalPolicy: 'on-request' }
      : full ? { approvalPolicy: 'never' }
      : opts.commandPolicy === 'auto_review'
        ? { approvalPolicy: 'on-request', approvalsReviewer: 'auto_review' }
        : opts.commandPolicy === 'manual_review'
          ? { approvalPolicy: 'on-request', approvalsReviewer: 'user' } : undefined;
    const sandbox = isolated ? 'workspace-write' : full ? 'danger-full-access' : undefined;
    const params = {
      cwd: opts.cwd,
      model: opts.model || undefined,
      ...review,
      ...(sandbox ? { sandbox } : {}),
    };
    const isFork = Boolean(opts.forkFrom?.sessionId);
    opts.onStatus?.(
      isFork ? 'Forking the Codex session…'
        : opts.sessionId ? 'Resuming the Codex session…' : 'Starting a Codex session…',
    );
    const binding = isFork
      ? await server.call('thread/fork', { ...params, threadId: opts.forkFrom!.sessionId })
      : await server.call(opts.sessionId ? 'thread/resume' : 'thread/start',
          opts.sessionId ? { ...params, threadId: opts.sessionId }
            : opts.ephemeral ? { ...params, ephemeral: true } : params);
    threadId = binding.thread?.id;
    if (!threadId) throw Error('Codex did not return a session ID');
    await opts.onSession(threadId);
    opts.signal.throwIfAborted();
    opts.onStatus?.('Sending to Codex…');
    const started = await server.call('turn/start', {
      threadId,
      cwd: opts.cwd,
      effort: opts.effort === 'auto' ? undefined : opts.effort,
      ...(review ?? { approvalPolicy: opts.commandPolicy || undefined }),
      ...(isolated
        ? {
            sandboxPolicy: {
              type: 'workspaceWrite',
              writableRoots: [opts.cwd, ...(opts.harnessWorkspaceDir ? [opts.harnessWorkspaceDir] : [])],
            },
          }
        : full ? { sandboxPolicy: { type: 'dangerFullAccess' } } : {}),
      input: [{ type: 'text', text: prompt }, ...(opts.referenceImages ?? []).map(url => ({ type: 'image', url }))],
    });
    turnId = started.turn.id;
    if (!text) opts.onStatus?.('Waiting for the model to respond…');
    const error = await completed;
    if (error) throw error;
  } finally {
    opts.signal.removeEventListener('abort',abort);
    server.close();
  }
}
