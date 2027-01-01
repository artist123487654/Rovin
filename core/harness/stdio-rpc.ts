import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
interface Events {
  notify(method:string, params:any): void;
  request(method:string, params:any): Promise<object>;
  disconnected(error:Error): void;
}

/** Single-flight RPC. Server requests have their own ID space and can arrive during any call. */
export function connectStdio(command:string, args:string[], cwd:string, env:NodeJS.ProcessEnv,
  label:string, events?:Events, acp=false, shell=process.platform === 'win32' && /\.(cmd|bat)$/i.test(command)) {
  const spawnCmd = shell && /\s/.test(command) && !command.startsWith('"') ? `"${command}"` : command;
  const child = spawn(spawnCmd, args, {
    cwd, env, windowsHide:true, shell,
    stdio:['pipe','pipe','pipe'],
  });
  let stderrTail = '';
  child.stderr?.on('data', (chunk: Buffer | string) => {
    stderrTail = (stderrTail + String(chunk)).slice(-2048);
  });
  let id = 0, closed = false;
  let failure: Error | undefined;
  let pending: {resolve(value:unknown):void; reject(e:Error):void} | undefined;
  const fail = (error:Error) => {
    if (closed || failure) return;
    failure = error;
    pending?.reject(error);
    events?.disconnected(error);
  };
  child.on('error',fail);
  child.stdin.on('error',fail);
  child.stdout.on('error',fail);
  child.on('close', (code, signal) => {
    const detail = [
      code !== null ? `exit=${code}` : null,
      signal ? `signal=${signal}` : null,
      stderrTail.trim() ? `stderr=${stderrTail.trim().slice(-240)}` : null,
    ].filter(Boolean).join(', ');
    fail(Error(`${label} exited${detail ? ` (${detail})` : ''}. Check the CLI version.`));
  });
  const lines = createInterface({input:child.stdout});
  const send = (data:object) => {
    if (!closed && !failure) child.stdin.write(JSON.stringify(acp ? {jsonrpc:'2.0',...data} : data)+'\n');
  };
  lines.on('line', line => {
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg?.method) {
      if (msg.id == null) events?.notify(msg.method,msg.params ?? {});
      else if (events) void events.request(msg.method,msg.params ?? {}).then(
        result => send({id:msg.id,result}),
        (err) => send({
          id: msg.id,
          error: {
            code: -32000,
            message: err instanceof Error ? err.message : 'Request handler failed',
          },
        }));
      else send({id:msg.id,error:{code:-32601,message:'Unsupported request'}});
    } else if (pending && msg?.id === id) {
      if (msg.error) pending.reject(Error(msg.error.data?.message || msg.error.message || label+' RPC error'));
      else pending.resolve(msg.result);
      pending = undefined;
    }
  });
  const call = (method:string,params:object) => new Promise<any>((resolve,reject) => {
    if (failure || closed || pending) return reject(failure ?? Error(label+' connection unavailable'));
    const timer = method === 'session/prompt' ? undefined : setTimeout(()=>fail(Error(label+' timed out on '+method)),30000);
    pending = {
      resolve(value) { clearTimeout(timer); resolve(value); },
      reject(error) { clearTimeout(timer); reject(error); },
    };
    send({method,id:++id,params});
  });
  const close = () => {
    closed = true;
    pending?.reject(Error(label+' connection closed'));
    lines.close(); child.stdin.end(); child.stdout.destroy(); child.kill();
  };
  return {call,send,close};
}
