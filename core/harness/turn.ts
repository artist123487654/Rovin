import {mergeInstanceEnv, resolveLocalAgentInstance, UnknownHarnessInstanceError} from './agents.ts';
import {runNativeTurn} from './opencode-runtime.ts';
import {runLocalAgentTurn} from './local-agent-runtime.ts';
import {createInterface} from 'node:readline';
import path from 'node:path';

const lines = createInterface({input:process.stdin});
const events = lines[Symbol.asyncIterator]();
const emit = (event:object) => process.stdout.write(JSON.stringify(event)+'\n');
const request = JSON.parse((await events.next()).value);
const {engine,agent,endpoint,key,text,sessionId,nativeId}=request;
const kind = engine === 'api' ? 'opencode' : engine;
const language = request.contentLanguage === 'en' ? 'en' : 'zh';
const approvals: Record<string, {en:string, zh:string}> = {
  permissions: {en:'Request permissions for this turn', zh:'请求本轮权限'},
  network: {en:'Access the network', zh:'访问网络'},
  files: {en:'Modify files', zh:'修改文件'},
  command: {en:'Run command', zh:'执行命令'},
  operation: {en:'Perform action', zh:'执行操作'},
};
class HarnessUnavailable extends Error {}
const controller = new AbortController();
const waiting = new Map<number,(answer:boolean)=>void>();
let serial=0;
let retries=0;
let lastHttp: string | undefined;
// Never send raw provider responses, request IDs or URLs to the UI.
function httpCode(reason: string) {
  return reason.match(/\b(?:401|403|408|429|500|502|503|504)\b/)?.[0];
}
function approve({title,detail}:{title:string;detail:string}):Promise<boolean>{
  if(!request.review||controller.signal.aborted||!detail||detail.length>24000){
    emit({blocked:true});return Promise.resolve(false);
  }
  const id=++serial;
  return new Promise(resolve=>{
    waiting.set(id,resolve);
    emit({approval:{code:title,title:approvals[title]?.[language] ?? title,detail,id}});
  });
}
controller.signal.addEventListener('abort',()=>{for(const answer of waiting.values())answer(false);waiting.clear()});
process.on('SIGTERM',()=>controller.abort());
(async()=>{
  for (;;) {
    const line=await events.next();
    if (line.done || line.value==='cancel') {controller.abort();return;}
    const response=JSON.parse(line.value);
    waiting.get(response.id)?.(response.allow===true);
    waiting.delete(response.id);
  }
})();
try {
  const local=await resolveLocalAgentInstance(kind, nativeId);
  if (!local?.executable) throw new HarnessUnavailable();
  const cwd=process.cwd();
  const instanceEnv=mergeInstanceEnv(process.env, local.env);
  const opts={
    ephemeral:request.ephemeral === true,
    kind, cwd, executable:local.executable, sessionId, model:engine!=="api"&&agent==="使用原生默认模型"?"":agent,
    skillRoot:path.join(cwd,'skills'), text, effort:request.effort||'auto',signal:controller.signal,
    onRetry:(reason:string)=>{
      lastHttp=httpCode(String(reason));
      emit({retry:{count:++retries,http:lastHttp}});
    },
    onText:(value:string)=>{lastHttp=undefined;emit({text:value});}, onUsage:(usage:unknown)=>emit({usage}),
    onTool:({id,name,status,summary,elapsedMs}:import('./types.ts').ToolCallEntry)=>
      emit({tool:{id,name,status,summary:summary?.slice(0,300),elapsedMs}}),
    onSession:async(id:string)=>{emit({session:id});},
    onApproval:approve,
    commandPolicy:kind==='codex'&&request.review?'manual_review':undefined,
  };
  if(engine==='api') await runNativeTurn({...opts,root:cwd,apiKey:key,endpoint});
  else await runLocalAgentTurn(opts, undefined, instanceEnv);
  emit({done:true});
} catch(error) {
  const msg=String(error);
  const http=httpCode(msg) || lastHttp;
  const failure = error instanceof UnknownHarnessInstanceError
    ? {en:'The host could not find the selected '+kind+' instance.', zh:'主机找不到已选 ' + kind + ' 实例'}
    : error instanceof HarnessUnavailable
      ? {en:'The host could not find '+kind+'. Check PATH.', zh:'主机找不到 '+kind}
      : http ? {en:'The model request failed (HTTP '+http+').', zh:'模型服务请求失败（HTTP '+http+'）。'}
      : retries ? {en:'The model service did not respond after retries.', zh:'模型服务重试后仍未响应。'}
      : {en:'Check the native login, model ID, permissions and endpoint.', zh:'调用失败，请检查原生登录、模型 ID、权限或服务地址。'};
  emit({error:failure[language]});
  process.exitCode=1;
} finally {
  lines.close();
  process.stdin.destroy();
}
