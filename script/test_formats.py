"""Independent file-format checks using Python 3.11+, system Ruby/Psych and a CPA_TESTING driver.
Run on macOS with python3 script/test_formats.py build/preview-test. No upstream requests.
"""
import json
import secrets
import subprocess
import sys
import tempfile
import threading
import tomllib
import http.server
import os
from pathlib import Path
from test_preview import Gateway

def yaml_doc(path):
    raw = subprocess.run(['/usr/bin/ruby','--disable-gems','-ryaml','-rjson','-e',
                         'print JSON.generate(YAML.safe_load(STDIN.read))'],
                         input=path.read_bytes(),capture_output=True,check=True)
    return json.loads(raw.stdout)

def inspect(tool, folder, g):
    def read(name):
        return json.loads((folder/name).read_text())
    mid=g.model
    provider='aishui-cpa'
    base=f'http://127.0.0.1:{g.server_port}'
    if tool in ('workbuddy','codebuddy'):
        doc=read('models.json')
        row=doc['models'][0]
        assert row['id']==mid and row['apiKey']==g.key and row['url']==base+'/v1/chat/completions'
    elif tool=='gemini':
        doc=read('settings.json')
        assert doc['security']['auth']['selectedType']=='gemini-api-key' and doc['model']['name']==mid
        assert 'GOOGLE_GEMINI_BASE_URL='+base+'\n' in (folder/'.env').read_text()
    elif tool=='desktop':
        meta=read('_meta.json')
        assert meta['entries'][0]['id']==meta['appliedId']
        p=read(meta['appliedId']+'.json')
        assert p['inferenceGatewayApiKey']==g.key and p['inferenceModels'][0]['name']==mid
        assert p['inferenceGatewayBaseUrl']==base
    elif tool in ('grok','kimi'):
        doc=tomllib.loads((folder/'config.toml').read_text())
        if tool=='grok':
            p=doc['model'][doc['models']['default']]
            assert p['api_backend']=='responses' and p['model']==mid
        else:
            assert doc['models'][doc['default_model']]['model']==mid
            p=doc['providers'][provider]
        assert p['base_url']==base+'/v1' and p['api_key']==g.key
    elif tool=='dsh':
        p=yaml_doc(folder/'profiles/desktop/cordis.patch.yml')[0]['config']['providers'][provider]
        cred=yaml_doc(folder/'.credentials.yaml')
        assert cred['version']==1 and cred['refs'][p['apiKeyEnv']]==g.key
        assert p['models'][0]['id']==mid and p['baseURL']==base+'/v1'
    elif tool=='mcode':
        p=yaml_doc(folder/'config.yaml')['custom_provider'][provider]
        assert p['options']['apiKey']==g.key and p['options']['baseURL']==base+'/v1' and mid in p['models']
    elif tool in ('omp','stepcode'):
        doc=yaml_doc(folder/'models.yml') if tool=='omp' else read('models.json')
        p=doc['providers'][provider]
        assert p['models'][0]['id']==mid and p['apiKey']==g.key and p['baseUrl']==base+'/v1'
    elif tool=='agy':
        p=read('config.json')
        assert p['gateway']['url']==base and p['gateway']['apiKey']==g.key
        assert p['models']['defaultModelId']==mid and p['models']['list'][0]['modelId']==mid
    elif tool=='copilot':
        p=read('providers.json')
        assert p['providers'][0]['apiKey']==g.key and p['models'][0]==dict(id=mid,provider=provider)
    elif tool=='qoder':
        p=read('settings.json')
        assert p['providers'][provider]['models'][0]['model']==mid and p['model']['name']==provider+'/'+mid
    elif tool=='zcode':
        p=read('provider_config.json')['providerConfigRules']['providerRules'][0]['config']
        assert p['api']['baseUrl']==base+'/v1' and p['access']['apiKey']==g.key and p['personalModelIds']==[mid]
    else:
        raise ValueError('unknown tool')
    for f in folder.rglob('*'):
        if f.is_file():
            assert not f.stat().st_mode & 0o077 and 'hidden-model' not in f.read_text()

def main():
    tools='workbuddy codebuddy gemini desktop grok kimi dsh mcode omp stepcode agy copilot qoder zcode'.split()
    with tempfile.TemporaryDirectory() as path, http.server.ThreadingHTTPServer(('127.0.0.1',0),Gateway) as g:
        root=Path(path).resolve()
        (root/'.isolated').touch()
        g.key=secrets.token_hex(24)
        threading.Thread(target=g.serve_forever,daemon=True).start()
        try:
            def apply(tool, step='configure', success=True):
                env=dict(HOME=str(root),PATH='/usr/bin:/bin',CPA_TEST_ROOT=str(root),
                         CPA_LOOPBACK=f'http://127.0.0.1:{g.server_port}/v1',CPA_TEST_TOOL=tool)
                r=subprocess.run([str(Path(sys.argv[1]).resolve()),step],input=g.key+'\n',text=True,
                                 env=env,cwd=root,timeout=20,capture_output=True)
                assert r.returncode==(0 if success else 4), (tool,step)
            for t in tools:
                folder=root/('.'+t)
                g.model={'desktop':'claude-sonnet','gemini':'gemini-2.5-flash'}.get(t,'gpt-test')
                g.protocol='embedding'
                apply(t,success=False)
                assert not folder.exists()
                g.protocol={'desktop':'anthropic','gemini':'gemini','grok':'responses'}.get(t,'openai')
                apply(t)
                inspect(t,folder,g)
                print(t, 'contract OK')
            for t in tools:
                apply(t,'restore')
                assert not any(f.is_file() for f in (root/('.'+t)).rglob('*'))
                for other in tools[tools.index(t)+1:]:
                    assert any(f.is_file() for f in (root/('.'+other)).rglob('*'))
            print('All isolated configurations restored independently')
        finally:
            g.shutdown()

if __name__=='__main__':
    main()
