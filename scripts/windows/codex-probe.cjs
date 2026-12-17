// Only fixed, non-sensitive checks are reported. The app server sees the same
// model/list query as the picker, including API-key visibility filtering.
const {spawn,spawnSync}=require('node:child_process');
const path=require('node:path');
const fs=require('node:fs');
const readline=require('node:readline');
const assert=require('node:assert/strict');
const cli=process.argv[2], mode=process.argv[3];
const home=process.env.CODEX_HOME;
if(!home || !path.isAbsolute(home)) throw new Error("set explicit CODEX_HOME");
const cfg=path.join(home,"config.toml");
const expected="gpt-6.3-astra";
async function pick(){
 const p=spawn(cli,['app-server'],{cwd:home,windowsHide:true,stdio:['pipe','pipe','ignore']});
 const rl=readline.createInterface({input:p.stdout});
 const pending=new Map();
 rl.on("line",line=>{try{let x=JSON.parse(line);if(pending.has(x.id)){pending.get(x.id)(x);pending.delete(x.id)}}catch{}});
 const send=x=>p.stdin.write(JSON.stringify(x)+"\n");
 const call=(id,method,params)=>new Promise((resolve,reject)=>{
  const timeout=setTimeout(()=>reject(new Error("timeout "+method)),45000);
  pending.set(id,x=>{clearTimeout(timeout);if(x.error)reject(new Error("RPC failed "+method+" "+x.error.code));else resolve(x.result)});
  send({id,method,params});
 });
 try{
  await call(1,'initialize',{clientInfo:{name:"cpa_acceptance",version:"0.2.2"}});
  send({method:'initialized'});
  const cfg=(await call(2,'config/read',{includeLayers:false})).config;
  console.log("effective provider",cfg.model_provider,"model",cfg.model);
  const list=await call(3,'model/list',{includeHidden:false,limit:200});
  const names=list.data.map(m=>m.id);
  console.log("model/list",names.length,names.join(", "));
  if (cfg.model!==expected||!names.includes(expected))throw new Error('default missing');
  if(mode!=="schema-only"&&cfg.model_provider!=="cpa_aishui")throw new Error("wrong provider");
  if(mode!=="schema-only"){
   const toml=fs.readFileSync(path.join(home,'config.toml'),'utf8');
   const line=toml.split(/\r?\n/).find(l=>l.startsWith('model_catalog_json = '));
   const raw=line.split(' = ')[1];
   const catalog=raw.startsWith("'")?raw.slice(1,-1):JSON.parse(raw);
   const rows=JSON.parse(fs.readFileSync(catalog,"utf8")).models;
   const pickable=rows.filter(m=>m.visibility==="list"&&m.supported_in_api).map(m=>m.slug);
   if(pickable.some(x=>!names.includes(x)))throw new Error('missing selectable models');
   console.log("catalog rows",rows.length,"expected selectable",pickable.length,"all selectable present");
  }
 }finally{rl.close();p.stdin.end();p.kill()}
}
function request(){
 const out=spawnSync(cli,['exec','--sandbox','read-only','--ephemeral','--skip-git-repo-check','--json','Reply only with CPA_READY. Do not use any tools.'],{cwd:require("node:os").tmpdir(),encoding:'utf8',timeout:120000,windowsHide:true,maxBuffer:8*1024*1024});
 const events=(out.stdout||'').split(/\r?\n/).flatMap(l=>{try{return [JSON.parse(l)]}catch{return []}});
 const answer=events.some(e=>e.type==="item.completed"&&e.item?.type==="agent_message"&&e.item.text?.trim()==="CPA_READY");
 const success=events.some(e=>e.type==="turn.completed");
 const diagnostic=[String(out.stderr),...events.filter(e=>/error|failed/.test(e.type)).map(e=>JSON.stringify(e))].join('\n');
 const tags=['401','403','429','500','502','503','504','timeout','model not found','api.openai.com','cpa.aishui.ren','unknown field','invalid type','missing field','command failed','command exited','not logged in','Unauthorized','credential','TLS','failed to load','catalog'].filter(x=>diagnostic.toLowerCase().includes(x.toLowerCase()));
 console.log("real Responses end-to-end",JSON.stringify({exit:out.status,completed:success,matched:answer,diagnostic:tags}));
 assert.ok(out.status===0 && answer && success,"end-to-end response failed");
}
(async()=>{await pick();if(mode==="inference")request()})().catch(e=>{console.error("Probe failed:",e.message.slice(0,100));process.exitCode=1});
