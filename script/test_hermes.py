"""Run installed Hermes against a disposable loopback gateway, with no provider overrides.
Usage: python3 script/test_hermes.py TEST_DRIVER HERMES_EXECUTABLE
"""
import http.server
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import tempfile
import threading
import time


class Gateway(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, payload, status=200, streaming=False):
        body = payload if streaming else json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/event-stream" if streaming else "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self):
        valid = self.headers.get("Authorization") == "Bearer " + self.server.token
        if not valid:
            # Native Hermes 0.21 probes /models anonymously even with discover_models=false.
            # Keep denying that probe. Never tolerate a missing/invalid credential during
            # CPA sync, on a chat request, or when a non-empty credential was supplied.
            if (self.server.chatting and self.command == "GET" and self.path == "/v1/models"
                    and "Authorization" not in self.headers):
                self.server.probes += 1
            else:
                self.server.rejections += 1
            self.reply({"error": "invalid test credential"}, 401)
        return valid

    def do_GET(self):
        if not self.authorized():
            return
        if self.path != "/v1/models":
            return self.reply({}, 404)
        self.server.lookups += 1
        ids = [self.server.model, self.server.model, "z-test", "image-do-not-sync"]
        self.reply({"object": "list", "data": [{"id": m, "object": "model"} for m in ids]})

    def do_POST(self):
        if not self.authorized():
            return
        if self.path != "/v1/chat/completions":
            return self.reply({}, 404)
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        ok = req["model"] == self.server.model
        self.server.calls.append(ok)
        if not ok:
            return self.reply({"error": "wrong model"}, 400)
        msg = {"role": "assistant", "content": self.server.answer}
        data = dict(id="chatcmpl-local", created=int(time.time()), model=self.server.model)
        if req.get("stream"):
            parts = []
            for delta, finish in [(msg, None), ({}, "stop")]:
                row = dict(data, object="chat.completion.chunk", choices=[dict(index=0, delta=delta, finish_reason=finish)])
                parts.append("data: " + json.dumps(row) + "\n\n")
            return self.reply(("".join(parts) + "data: [DONE]\n\n").encode(), streaming=True)
        self.reply(dict(data, object="chat.completion", choices=[dict(index=0, message=msg, finish_reason="stop")],
                        usage={"prompt_tokens": 2, "completion_tokens": 1, "total_tokens": 3}))


def run(root, server, driver, hermes):
    win = os.name == "nt"
    agent = root / "agent"
    agent.mkdir()
    (root / ".isolated").touch()
    config, envfile = agent / "config.yaml", agent / ".env"
    before = "# 团队测试 🌿\r\nmodel:\r\n  default: old\r\n  provider: old\r\n  context_length: 65536\r\nproviders:\r\n  other: {api: 'http://127.0.0.1:1/v1'}\r\n".encode()
    config.write_bytes(before)
    envfile.write_bytes(b"# My setting\nTEST_SETTING=ok")
    env = {k: os.environ[k] for k in ["PATH", "SystemRoot", "SYSTEMROOT", "WINDIR", "TEMP", "TMP", "TMPDIR",
          "LOCALAPPDATA", "APPDATA", "COMSPEC", "PATHEXT", "PROGRAMDATA", "LANG"] if k in os.environ}
    env.update(HOME=str(root), USERPROFILE=str(root), HERMES_HOME=str(agent),
               CPA_TEST_ROOT=str(root), CPA_LOOPBACK="http://127.0.0.1:%d/v1" % server.server_port,
               NO_PROXY="127.0.0.1,localhost", HTTPS_PROXY="http://127.0.0.1:1",
               HTTP_PROXY="http://127.0.0.1:1", PYTHONUTF8="1", PYTHONIOENCODING="utf-8",
               PI_CODING_AGENT_DIR=str(root / "pi"), CODEX_HOME=str(root / "codex"),
               CLAUDE_CONFIG_DIR=str(root / "claude"), OPENCLAW_STATE_DIR=str(root / "claw"),
               XDG_CONFIG_HOME=str(root / "config"))
    env["PATH"] = str(hermes.parent) + os.pathsep + env["PATH"]
    def step(name, refuse=False):
        cmd = [driver, "--ignored", "--exact", "tools::tests::hermes_cli_driver"] if win else [driver, name]
        p = subprocess.run(cmd, input=(server.token + "\n").encode() if name == "apply" else b"",
                           env=dict(env, CPA_TEST_STEP=name), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           cwd=root, timeout=55)
        if bool(p.returncode) != refuse:
            hints = [t for t in ["冲突", "配置", "请求", "目录", "网络", "权限", "格式", "未找到", "detected"]
                     if t.encode() in p.stdout]
            raise AssertionError((name, p.returncode, hints))
        if win and not refuse:
            assert b"1 passed" in p.stdout
    def chat():
        server.calls.clear()
        server.chatting = True
        server.answer = "CPATEST" + secrets.token_hex(5)
        p = subprocess.run([hermes, "chat", "-Q", "-q", "Reply with the test result.", "--max-turns", "1"],
                           env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, cwd=root, timeout=100)
        server.chatting = False
        print("Hermes", p.returncode, "authorized matching requests", sum(server.calls),
              "denied anonymous probes", server.probes, "other rejections", server.rejections, "reply verified", server.answer.encode() in p.stdout, flush=True)
        if not server.calls or server.answer.encode() not in p.stdout:
            print("diagnostics", [t for t in ["timeout", "error", "401", "400", "404", "403", "stream",
                 "credentials", "no api", "toolset", "unknown", "not found", "provider", "argument",
                 "ModuleNotFoundError", "permission"] if t.lower().encode() in p.stdout.lower()])
        assert p.returncode == 0 and server.calls and all(server.calls) and server.answer.encode() in p.stdout
    step("apply")
    pi = (root/"pi"/"models.json").read_bytes()
    for n in range(2):
        if n:
            server.model = "cpa-test-beta"
            step("sync")
        assert server.lookups >= 2+n and not server.rejections
        data = config.read_bytes()
        assert server.model.encode() in data and server.token.encode() not in data
        assert b"image-do-not-sync" not in data and b"other: {api:" in data and b"context_length: 65536" in data
        assert n == 0 or b"cpa-test-alpha" not in data
        assert envfile.read_bytes().count(server.token.encode()) == 1
        if not win:
            assert envfile.stat().st_mode & 0o077 == 0
        chat()
        print("unchanged after chat", data == config.read_bytes(), flush=True)
    assert server.lookups >= 3 and not server.rejections
    saved = envfile.read_bytes()
    envfile.write_bytes(saved + b"# user edit\n")
    step("restore", refuse=True)
    assert envfile.read_bytes() == saved + b"# user edit\n" and config.read_bytes() == data
    envfile.write_bytes(saved)
    step("restore")
    assert config.read_bytes() == before and envfile.read_bytes() == b"# My setting\nTEST_SETTING=ok"
    assert (root/"pi"/"models.json").read_bytes() == pi
    step("finish")
    # Clean first-run lifecycle with neither Hermes file present.
    config.unlink()
    envfile.unlink()
    step("apply")
    assert config.is_file() and envfile.is_file()
    step("restore")
    assert not config.exists() and not envfile.exists()
    step("finish")
    # A collision must never blank or overwrite an existing user's provider.
    bad = b"providers:\n  aishui-cpa: {api: old}\n"
    config.write_bytes(bad)
    step("apply", refuse=True)
    assert config.read_bytes() == bad and not envfile.exists()
    step("finish")
    assert not server.rejections
    print("PASS detection, reuse, sync, chat, conflict, byte-exact restoration and Pi isolation")


if __name__ == "__main__":
    os.umask(0o077)
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Gateway) as srv:
        srv.model = "cpa-test-alpha"
        srv.token = secrets.token_hex(24)
        srv.lookups = srv.rejections = 0
        srv.calls = []
        srv.probes = 0
        srv.chatting = False
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        with tempfile.TemporaryDirectory(prefix="cpa-hermes-") as temp:
            try:
                run(Path(temp).resolve(), srv, Path(sys.argv[1]).resolve(), Path(sys.argv[2]).absolute())
            finally:
                srv.shutdown()
