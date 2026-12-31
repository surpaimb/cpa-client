"""Exercise the installed desktop engine and CLI in an isolated home with a local test server.
No credential, URL or model override is given to either tool, except WorkBuddy's model picker ID.
"""
import http.server, json, os, secrets, shutil, subprocess, sys, tempfile, threading
from pathlib import Path
from urllib.parse import urlsplit, parse_qs

class Gateway(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, payload, stream=False, code=200):
        data = payload.encode() if stream else json.dumps(payload).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'text/event-stream' if stream else 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == '/v1/models' and self.headers.get('Authorization') == 'Bearer ' + self.server.key:
            self.reply({'data':[{'id':self.server.model, 'supported_endpoint_types':[self.server.protocol]},
                                {'id':'hidden-model','supported_endpoint_types':['embedding']}]})
        else:
            self.reply({},code=403)

    def do_POST(self):
        url = urlsplit(self.path)
        body = json.loads(self.rfile.read(int(self.headers.get('Content-Length','0'))))
        gem = self.server.protocol == 'gemini'
        valid = self.headers.get('Authorization') == 'Bearer ' + self.server.key
        if gem:
            valid = (self.headers.get('x-goog-api-key') == self.server.key or
                     self.server.key in parse_qs(url.query).get('key',[]))
        matched = (('/models/'+self.server.model+':') in url.path if gem else
                   url.path == '/v1/chat/completions' and body.get('model') == self.server.model)
        self.server.calls.append((matched,valid))
        if not (matched and valid):
            return self.reply({},code=403)
        if gem:
            obj={'candidates':[{'content':{'parts':[{'text':self.server.answer}],'role':'model'},
                                  'finishReason':'STOP','index':0}],
                  'usageMetadata':{'promptTokenCount':3,'candidatesTokenCount':3,'totalTokenCount':6}}
            if 'streamGenerateContent' in url.path:
                return self.reply('data: '+json.dumps(obj)+'\n\n',True)
            return self.reply(obj)
        msg={'role':'assistant','content':self.server.answer}
        meta={'id':'chatcmpl-local-test','model':self.server.model,'created':123}
        if body.get('stream'):
            chunks=[dict(meta,object='chat.completion.chunk',choices=[dict(index=0,delta=delta,finish_reason=finish)])
                    for delta,finish in [(msg,None),({},'stop')]]
            self.reply(''.join('data: '+json.dumps(c)+'\n\n' for c in chunks)+'data: [DONE]\n\n',True)
        else:
            self.reply(dict(meta,object='chat.completion',choices=[dict(index=0,message=msg,finish_reason='stop')]))

def run(tool,cli):
    with tempfile.TemporaryDirectory() as path, http.server.ThreadingHTTPServer(('127.0.0.1',0),Gateway) as g:
        root=Path(path).resolve()
        (root/'.isolated').touch()
        g.key=secrets.token_hex(24)
        g.answer='LOOPBACK_'+secrets.token_hex(5)
        g.model='gemini-2.5-flash' if tool=='gemini' else 'test-buddy'
        g.protocol='gemini' if tool=='gemini' else 'openai'
        g.calls=[]
        threading.Thread(target=g.serve_forever,daemon=True).start()
        env=dict(HOME=str(root),PATH=os.environ['PATH'],TMPDIR=str(root),LANG='en_US.UTF-8')
        windows = os.name == 'nt'
        if windows:
            for k in ['SystemRoot', 'WINDIR', 'ComSpec', 'PATHEXT', 'PROGRAMDATA']:
                if k in os.environ:
                    env[k]=os.environ[k]
            env.update(TEMP=str(root),TMP=str(root),USERPROFILE=str(root),APPDATA=str(root/'Roaming'),
                       LOCALAPPDATA=str(root/'Local'))
        driver=dict(env,CPA_TEST_ROOT=str(root),CPA_LOOPBACK=f'http://127.0.0.1:{g.server_port}/v1',CPA_TEST_TOOL=tool)
        def config(action):
            driver['CPA_TEST_STEP']=action
            args=[str(Path(sys.argv[1]).resolve())]+(['--ignored','--exact','tools::tests::preview_cli_driver'] if windows else [action])
            tested=subprocess.run(args,input=g.key+'\n' if action=='configure' else '',
                           text=True,env=driver,cwd=root,timeout=30,check=True,capture_output=True)
            if windows:
                assert '1 passed' in tested.stdout
        config('configure')
        config('sync')
        folder=root/(tool if windows else '.'+tool)
        config_file=folder/('settings.json' if tool=='gemini' else 'models.json')
        assert 'hidden-model' not in config_file.read_text()
        if not windows:
            assert config_file.stat().st_mode & 0o077 == 0
        env.update(NO_PROXY='127.0.0.1,localhost',
                   DO_NOT_TRACK='1',CI='true')
        args=[cli,'-p','Return the local test value. Do not use tools.']
        if tool in ('workbuddy','codebuddy'):
            env.update(CODEBUDDY_CONFIG_DIR=str(folder))
            if tool=='workbuddy':
                env.update(WORKBUDDY_CONFIG_DIR=str(folder))
            args=['node',cli,'--model','custom-local:'+g.model,'--tools','','--strict-mcp-config',
                  '--no-session-persistence','--max-turns','1']+args[1:]
        # Prevent telemetry, update checks and fallback requests to remote providers.
        policy = '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))(allow network-outbound (remote ip "localhost:'+str(g.server_port)+'"))'
        if tool == 'gemini':
            args=['/usr/bin/sandbox-exec','-p',policy]+args
        else:
            env.update(HTTPS_PROXY='http://127.0.0.1:1',HTTP_PROXY='http://127.0.0.1:1')
        try:
            p=subprocess.run(args,env=env,cwd=root,stdin=subprocess.DEVNULL,capture_output=True,timeout=42)
            received=g.answer.encode() in p.stdout
            passed=received and (True,True) in g.calls and p.returncode==0
            diagnostic=(p.stderr+p.stdout).decode(errors='replace').lower()
            flags=[x for x in ['login','authentication','unknown option','invalid','not found','not logged',
                                 '401','403','network','model','timed out','error','unauthorized','unknown model',
                                 'permission','configuration','proxy'] if x in diagnostic]
            print(tool,'exit',p.returncode,'request(model,auth)',g.calls[:4],'reply',received,'hints',flags,flush=True)
        except subprocess.TimeoutExpired as exc:
            passed=False
            print(tool,'timeout; requests',g.calls[:4],flush=True)
        finally:
            g.shutdown()
            try:
                config('restore')
                assert not config_file.exists()
                print(tool,'restore ok',flush=True)
            except (AssertionError,subprocess.CalledProcessError):
                print(tool,'restore conflict',flush=True)
                passed=False
        return passed

if __name__=='__main__':
    tools={'workbuddy':sys.argv[2],'gemini':shutil.which('gemini')}
    if os.environ.get("CODEBUDDY_TEST_CLI"):
        tools["codebuddy"]=os.environ["CODEBUDDY_TEST_CLI"]
    selected=sys.argv[3:] or list(tools)
    results=[run(t,tools[t]) for t in selected]
    sys.exit(0 if all(results) else 1)
