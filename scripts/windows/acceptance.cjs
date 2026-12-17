// Run against a dedicated, empty CODEX_HOME. Pass the user's CPA test key via a pipe, never argv.
const fs=require("node:fs"), path=require("node:path"), {spawnSync}=require("node:child_process");
const assert=require("node:assert/strict");
const app=process.argv[2],cli=process.argv[3];
const home=process.env.CODEX_HOME;
assert.ok(home && path.isAbsolute(home) && !fs.existsSync(home) && path.basename(home).startsWith("cpa-qa-"),"fresh cpa-qa-* directory required");
fs.mkdirSync(home);
const cfg=path.join(home,"config.toml");
const orig='# untouched\r\nmodel = "old-test-default"\r\n[projects."D:/demo"]\r\ntrust_level = "trusted"\r\n';
fs.writeFileSync(cfg,orig);
fs.writeFileSync(path.join(home,"auth.json"),'{}');
const input=fs.readFileSync(0,"utf8").trim();
assert.ok(input.length>0);
function run(cmd,key,fail=false){
 const r=spawnSync(app,[cmd],{input:key||"",timeout:90000,windowsHide:true,encoding:'utf8'});
 if(fail){assert.notEqual(r.status,0);return}
 if(r.status!==0){
   const detail=String(r.stderr||"").replaceAll(input,"[redacted]").split("\n")[0].slice(0,100);
   throw new Error(cmd+" code="+r.status+" "+detail)
 }
 return JSON.parse(r.stdout);
}
function check(b,msg){if(!b)throw new Error(msg);console.log("PASS",msg)}
try{
 check(!run('--status').configured,"clean home");
 run('--apply-stdin','invalid key with spaces',true);
 check(fs.readFileSync(cfg,'utf8')===orig,"bad key no write");
 const s=run('--apply-stdin',input);
 check(s.model==='gpt-6.3-astra' && s.models.includes(s.model),"one-click default replaces other model");
 const applied=fs.readFileSync(cfg,'utf8');
 check(applied.includes('https://cpa.aishui.ren/v1')&&!applied.includes(input)&&applied.includes("trusted"),"gateway, credential isolation, project preserved");
 check(fs.readFileSync(path.join(home,'auth.json'),'utf8')==='{}',"existing auth unchanged");
 const raw=applied.split(/\r?\n/).find(l=>l.startsWith('model_catalog_json = ')).split(' = ')[1];
 const catalog=raw.startsWith("'")?raw.slice(1,-1):JSON.parse(raw);
 const full=JSON.parse(fs.readFileSync(catalog,"utf8"));
 check(full.models.length===s.total,"catalog count "+s.total);
 fs.writeFileSync(catalog,JSON.stringify({models:full.models.slice(1)}));
 const sync=run('--sync');
 check(sync.changed&&JSON.parse(fs.readFileSync(catalog,"utf8")).models.length===s.total,"sync repairs incomplete catalog");
 const again=run('--sync');
 check(!again.changed,"repeated sync idempotent");
 const probe=spawnSync(process.execPath,[path.join(__dirname,"codex-probe.cjs"),cli,"inference"],{timeout:195000,encoding:"utf8",windowsHide:true});
 console.log(probe.stdout?.trim());
 check(probe.status===0,"desktop engine model/list and Responses");
}finally{
 const s=run('--status');
 if(s.configured)run('--restore');
 check(fs.readFileSync(cfg,'utf8')===orig,"restore byte-for-byte");
}

