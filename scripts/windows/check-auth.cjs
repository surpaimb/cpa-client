const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const home = fs.mkdtempSync(path.join(require('node:os').tmpdir(),'cpa-auth-contract-'));
const cli = process.argv[2];
const s = http.createServer((req,res)=>{
 console.log("local request", req.url.split("?")[0], "command auth", req.headers.authorization==='Bearer cpa-fixture-only');
 res.writeHead(400,{'Content-Type':'application/json'});res.end('{"error":{"message":"dry run"}}');
});
s.listen(0,'127.0.0.1',()=>{
 fs.writeFileSync(path.join(home,'config.toml'),[
  'model = "gpt-6.3-astra"', 'model_provider = "cpa_aishui"',
  '[model_providers.cpa_aishui]', 'name = "CPA"', 'base_url = "http://127.0.0.1:'+s.address().port+'/v1"', 'wire_api = "responses"','requires_openai_auth = false','supports_websockets = false', 'request_max_retries = 0', 'stream_max_retries = 0',
  '[model_providers.cpa_aishui.auth]', 'command = '+JSON.stringify(process.execPath), "args = ['-p', '\"cpa-fixture-only\"']"
 ].join('\n'));
 let log='';
 let p=spawn(cli,['exec','--ephemeral','--skip-git-repo-check','--sandbox','read-only','test local request only'],{env:{...process.env,CODEX_HOME:home},cwd:home,timeout:24000,windowsHide:true});
 p.stdin.end();p.stderr.on('data',c=>log+=c);p.stdout.resume();
 p.on('close',code=>{console.log('fixture exit (400 expected)',code,log.split('\n').filter(l=>/config|error|auth|invalid|provider/i.test(l)).map(x=>x.slice(0,120)).slice(-6));s.close();fs.rmSync(home,{recursive:true,force:true,maxRetries:3})});
});
