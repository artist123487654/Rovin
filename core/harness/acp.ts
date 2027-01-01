import { connectStdio } from './stdio-rpc.ts';
import type { LocalAgentTurn } from './local-agent-runtime.ts';
import type { NativeSelect } from './types.ts';

function nativeOptions(options: any[]): NativeSelect[] {
  return options.filter(entry => typeof entry?.id === 'string' && Array.isArray(entry.options)).map(entry => ({
    id:entry.id, name:entry.name || entry.id, category:entry.category, currentValue:entry.currentValue,
    options:entry.options.flatMap((item:any) => Array.isArray(item.options) ? item.options : [item])
      .filter((item:any) => typeof item.value === 'string')
      .map((item:any) => ({value:item.value,name:item.name || item.value})),
  }));
}

export async function runAcpTurn(opts:LocalAgentTurn, command:string, env:NodeJS.ProcessEnv, prompt:object[]) {
  let sessionId = '', text = '';
  const calls = new Map<string,string>();
  const commands = new Map<string,string>();
  const failed = new Set<string>();
  const rpc = connectStdio(command,['acp'],opts.cwd,env,opts.kind,{
    disconnected() {}, // a pending RPC is rejected by the transport
    async request(method,p) {
      if (method !== 'session/request_permission') throw Error('Unsupported request');
      const once = p.options?.find((o:any)=>o.kind === 'allow_once');
      const reject = p.options?.find((o:any)=>o.kind === 'reject_once');
      const tool = p.toolCall;
      const title = tool?.title || calls.get(tool?.toolCallId);
      const detail = [opts.cwd,title,tool?.rawInput && JSON.stringify(tool.rawInput,null,2)].filter(Boolean).join('\n\n');
      if (opts.onChoice && sessionId && p.sessionId===sessionId && !opts.signal.aborted) {
        const id = await opts.onChoice(detail,p.options);
        return {outcome:!opts.signal.aborted && p.options.some((o:any)=>o.optionId===id)
          ? {outcome:'selected',optionId:id} : {outcome:'cancelled'}};
      }
      const allowed = once && sessionId && p.sessionId === sessionId && title &&
        !opts.signal.aborted && await opts.onApproval?.({title:'operation',detail});
      const choice = allowed && !opts.signal.aborted ? once : reject;
      return {outcome:choice ? {outcome:'selected',optionId:choice.optionId} : {outcome:'cancelled'}};
    },
    notify(method,p) {
      // session/load can replay every message, including old tool calls.
      if (!sessionId || p.sessionId !== sessionId || method !== 'session/update') return;
      const u = p.update;
      if (u?.sessionUpdate === 'config_option_update' && Array.isArray(u.configOptions)) {
        opts.onNativeControls?.(nativeOptions(u.configOptions));
      }
      if (
        u?.sessionUpdate === 'compaction' ||
        u?.sessionUpdate === 'context_compaction' ||
        (typeof u?.sessionUpdate === 'string' && /compact/i.test(u.sessionUpdate)) ||
        (typeof u?.status === 'string' && /compact/i.test(u.status))
      ) {
        opts.onStatus?.('Conversation context compacted');
      }
      if (u?.sessionUpdate === 'agent_message_chunk' && u.content?.type === 'text') {
        opts.onText(text += u.content.text);
      } else if (u?.sessionUpdate === 'tool_call' || u?.sessionUpdate === 'tool_call_update') {
        const id = u.toolCallId;
        const title = u.title || calls.get(id) || u.kind || 'tool';
        calls.set(id,title);
        if (/compact/i.test(String(title)) || /compact/i.test(String(u.kind ?? ''))) {
          opts.onStatus?.('Conversation context compacted');
        }
        if (typeof u.rawInput?.command === 'string' && u.rawInput.command) commands.set(id,u.rawInput.command);
        const command = commands.get(id);
        const exit = u.rawOutput?.exitCode ?? u.rawOutput?.metadata?.exit ?? u.rawOutput?.exit;
        if (failed.has(id)) return;
        if (u.status === 'failed' || (command && Number.isInteger(exit) && exit !== 0)) failed.add(id);
        if (u.sessionUpdate === 'tool_call_update' && !u.status && !failed.has(id)) return;
        opts.onTool?.({id,name:u.kind || title,summary:command || title,detail:command,
          status:failed.has(id) ? 'error' : u.status === 'completed' ? 'done' : 'running'});
      }
    },
  },true);
  const abort = () => {
    if (sessionId) rpc.send({method:'session/cancel',params:{sessionId}});
    rpc.close();
  };
  opts.signal.addEventListener('abort',abort,{once:true});
  try {
    opts.signal.throwIfAborted();
    await rpc.call('initialize',{protocolVersion:1,clientInfo:{name:'yourradar',version:'0.1.0'},clientCapabilities:{}});
    const isFork = Boolean(opts.forkFrom?.sessionId);
    const binding = isFork
      ? await rpc.call('session/fork', { sessionId: opts.forkFrom!.sessionId, cwd: opts.cwd, mcpServers: [] })
      : await rpc.call(opts.sessionId ? 'session/load' : 'session/new',
          { sessionId: opts.sessionId, cwd: opts.cwd, mcpServers: [] });
    sessionId = isFork ? binding.sessionId : (opts.sessionId || binding.sessionId);
    if (!sessionId) throw Error('Native agent did not return a session ID.');
    await opts.onSession(sessionId);
    let config = nativeOptions(binding.configOptions ?? []);
    const publishControls = () => opts.onNativeControls?.([
      ...config,
      ...(config.some(entry => entry.category === 'model' || entry.id === 'model') || !binding.models?.availableModels?.length ? [] : [{
        id:'session/set_model', name:'Model', category:'model', currentValue:binding.models.currentModelId,
        options:binding.models.availableModels.map((model:any) => ({value:model.modelId,name:model.name ?? model.modelId})),
      }]),
      ...(config.some((entry:any) => entry.category === 'mode') || !binding.modes?.availableModes?.length ? [] : [{
        id:'session/set_mode', name:'Mode', category:'mode', currentValue:binding.modes.currentModeId,
        options:binding.modes.availableModes.map((mode:any) => ({value:mode.id,name:mode.name})),
      }]),
    ]);
    publishControls();
    const set = async (configId:string,value:string) => {
      const result = await rpc.call('session/set_config_option',{sessionId,configId,value});
      if (Array.isArray(result.configOptions)) config = nativeOptions(result.configOptions);
      publishControls();
    };
    if (opts.model) {
      if (binding.models?.availableModels?.some((m:any)=>m.modelId===opts.model)) {
        await rpc.call('session/set_model',{sessionId,modelId:opts.model});
        binding.models.currentModelId = opts.model;
        publishControls();
      } else {
        const model = config.find(entry=>entry.category === 'model' || entry.id === 'model');
        if (model?.options?.some((entry:any)=>entry.value === opts.model)) await set(model.id,opts.model);
        else if (model?.currentValue!==opts.model && binding.models?.currentModelId!==opts.model)
          throw Error('Requested model is not available');
      }
    }
    const effort = opts.effort;
    const variant = config.find((o:any)=>o.category === 'thought_level');
    if (effort !== 'auto' && variant?.options?.some((o:any)=>o.value === effort)) await set(variant.id,effort);
    const mode = config.find((entry:any)=>entry.category === 'mode');
    const isFullPolicy = (v?: string) => Boolean(v && /full|bypass|yolo|danger/i.test(v));
    const effectivePolicy = opts.forkWorkspaceIsolated && isFullPolicy(opts.commandPolicy)
      ? (mode?.options?.find((o: any) => !isFullPolicy(o.value))?.value ??
          binding.modes?.availableModes?.find((m: any) => !isFullPolicy(m.id))?.id)
      : opts.commandPolicy;
    if (effectivePolicy && mode?.options?.some((entry:any)=>entry.value === effectivePolicy)) {
      await set(mode.id,effectivePolicy);
    } else if (effectivePolicy && !mode && binding.modes?.availableModes?.some((entry:any)=>entry.id === effectivePolicy)) {
      await rpc.call('session/set_mode',{sessionId,modeId:effectivePolicy});
      binding.modes.currentModeId = effectivePolicy;
      publishControls();
    }
    const result = await rpc.call('session/prompt',{sessionId,prompt});
    if (result.stopReason === 'cancelled') throw new DOMException('Cancelled','AbortError');
    if (['refusal','max_tokens','max_turn_requests'].includes(result.stopReason)) {
      throw Error('Incomplete ACP turn: '+result.stopReason);
    }
    const usage = result.usage;
    if (usage) opts.onUsage({promptTokens:usage.inputTokens,completionTokens:usage.outputTokens,
      cachedTokens:usage.cachedReadTokens ?? 0,totalTokens:usage.totalTokens ?? usage.inputTokens+usage.outputTokens,estimated:false});
    if (!text && !calls.size) throw Error(opts.kind+' returned no content ('+result.stopReason+').');
  } finally {
    opts.signal.removeEventListener('abort',abort);
    rpc.close();
    opts.signal.throwIfAborted();
  }
}
