import type {LocalAgentKind} from './types.ts';
import { listModels,resolveLocalAgent } from './agents.ts';

if(process.argv[2]==="detect"){
 const agents=await Promise.all((["opencode","codex","antigravity","claude","cursor"] as LocalAgentKind[]).map(async kind=>{
   const agent=await resolveLocalAgent(kind);
   return [kind,!!agent?.installed];
 }));
 console.log(JSON.stringify({installed:Object.fromEntries(agents)}))
}else{
const rows = await listModels(process.argv[2] as LocalAgentKind);
console.log(JSON.stringify({models: rows.map(row=>row.id), efforts:Object.fromEntries(rows.filter(r=>r.efforts?.length).map(r=>[r.id,r.efforts]))}));
}
