from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import tempfile, os, sys, shutil, threading, subprocess, json, urllib.parse, uuid


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, body, code=200, sse=False):
        content = body.encode() if sse else json.dumps(body).encode()
        self.send_response(code)
        self.send_header(
            "Content-Type", "text/event-stream" if sse else "application/json"
        )
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path).path
        if not path.endswith("/models"):
            return self.send({}, 404)
        assert self.headers.get("Authorization") == "Bearer " + fixture
        requests.append("models")
        self.send({"data": [{"id": "gpt-6.3-astra"}, {"id": model}]})

    def do_POST(self):
        path = urllib.parse.urlsplit(self.path).path
        if not path.endswith(("/messages", "/count_tokens")):
            return self.send({}, 404)
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
        paired = (
            self.headers.get("x-api-key") == fixture
            or self.headers.get("Authorization") == "Bearer " + fixture
        )
        requests.append((path, paired, body.get("model") == model))
        if not paired:
            return self.send({}, 401)
        if path.endswith("/count_tokens"):
            if reject:
                return self.send({}, 404)
            return self.send({"input_tokens": 1})
        msg = dict(
            id="msg_example",
            type="message",
            role="assistant",
            model=model,
            content=[],
            stop_reason=None,
            stop_sequence=None,
            usage=dict(input_tokens=2, output_tokens=1),
        )
        if not body.get("stream"):
            return self.send(
                {
                    **msg,
                    "content": [dict(type="text", text="CPA_OK")],
                    "stop_reason": "end_turn",
                }
            )
        events = [
            dict(type="message_start", message=msg),
            dict(
                type="content_block_start",
                index=0,
                content_block=dict(type="text", text=""),
            ),
            dict(
                type="content_block_delta",
                index=0,
                delta=dict(type="text_delta", text="CPA_OK"),
            ),
            dict(type="content_block_stop", index=0),
            dict(
                type="message_delta",
                delta=dict(stop_reason="end_turn", stop_sequence=None),
                usage=dict(output_tokens=4),
            ),
            dict(type="message_stop"),
        ]
        self.send(
            "".join(
                "event: " + e["type"] + "\ndata: " + json.dumps(e) + "\n\n"
                for e in events
            ),
            sse=True,
        )


model = "claude-sonnet-4-5-20250929"
fixture = "test-" + uuid.uuid4().hex
exe = Path(sys.argv[1])
q = exe.parent
requests = []
reject = False
with (
    tempfile.TemporaryDirectory(dir=q) as tmp,
    ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server,
):
    threading.Thread(target=server.serve_forever, daemon=True).start()
    home = Path(tmp)
    conf = home / ".claude"
    conf.mkdir()
    url = "http://127.0.0.1:" + str(server.server_address[1]) + "/custom"
    path = conf / "settings.json"
    env = dict(
        HOME=tmp,
        PATH=os.getenv("PATH"),
        CLAUDE_CONFIG_DIR=str(conf),
        CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1",
        DISABLE_AUTOUPDATER="1",
        DISABLE_TELEMETRY="1",
        DISABLE_ERROR_REPORTING="1",
        CLAUDE_CODE_DISABLE_1M_CONTEXT="1",
        API_TIMEOUT_MS="5000",
        CLAUDE_CODE_MAX_RETRIES="0",
        NO_PROXY="127.0.0.1",
    )
    env.update(CPA_TEST_ROOT=str(home / "profiles"), CODEX_HOME=str(home / ".codex"))
    codex = home / ".codex"
    codex.mkdir()
    (codex / "config.toml").write_bytes(b'model = "preserve"\n')
    (codex / "auth.json").write_bytes(b"{}")
    original = (
        b'{"permissions":{"allow":[]},"env":{"PRESERVE":"yes"},"model":"previous"}\n'
    )

    def run(*args, ok=True):
        proc = subprocess.run(
            [str(exe), *args],
            env=env,
            cwd=tmp,
            capture_output=True,
            input=fixture.encode() if args[0] == "prepare" else b"",
            timeout=30,
        )
        assert (proc.returncode == 0) == ok and not proc.stdout, (
            args[0],
            proc.returncode,
        )

    def files():
        return {
            p: p.read_bytes()
            for root in [codex, home / "profiles"]
            for p in root.rglob("*")
            if p.is_file() and not p.relative_to(root).parts[0].startswith("claude-")
        }

    run("prepare", url + "/v1")
    baseline = files()
    run("add", url + "/other/v1", ok=False)
    assert not requests and not path.exists()
    path.write_bytes(b'{"apiKeyHelper":"existing"}')
    run("add", url + "/v1", ok=False)
    assert not requests and path.read_bytes() == b'{"apiKeyHelper":"existing"}'
    path.write_bytes(original)
    reject = True
    run("add", url + "/v1", ok=False)
    assert path.read_bytes() == original
    reject = False
    requests.clear()
    run("add", url + "/v1")
    assert requests == ["models", ("/custom/v1/messages/count_tokens", True, True)]
    active = path.read_bytes()
    assert "model" not in json.loads(active)
    assert json.loads(active)["env"]["ANTHROPIC_MODEL"] == model
    assert (
        fixture.encode() not in active
        and json.loads(active)["env"]["PRESERVE"] == "yes"
    )
    assert baseline == files()
    run("sync")
    assert path.read_bytes() == active
    helper = json.loads(active)["apiKeyHelper"]
    check = subprocess.run(
        ["/bin/sh", "-c", helper], env=env, cwd=tmp, capture_output=True
    )
    assert check.returncode == 0 and check.stdout == fixture.encode()
    mismatch = subprocess.run(
        ["/bin/sh", "-c", helper],
        env={**env, "ANTHROPIC_BASE_URL": "https://wrong.invalid"},
        cwd=tmp,
        capture_output=True,
    )
    assert mismatch.returncode != 0 and not mismatch.stdout
    if "--mock-only" not in sys.argv:
        cli = shutil.which("claude")
        assert cli, "Claude Code CLI required"
        result = subprocess.run(
            [
                cli,
                "-p",
                "Reply only with CPA_OK",
                "--no-session-persistence",
                "--setting-sources",
                "user",
                "--output-format",
                "json",
                "--tools",
                "",
            ],
            cwd=tmp,
            env=env,
            capture_output=True,
            timeout=45,
        )
        assert (
            ("/custom/v1/messages", True, True) in requests
            and result.returncode == 0
            and b"CPA_OK" in result.stdout
        ), (result.returncode, requests)
        print(
            "Claude Code CLI: scoped helper, correct URL, authenticated Messages response OK"
        )
    assert json.loads(path.read_bytes()) == json.loads(active)
    path.write_bytes(active.replace(model.encode(), b"changed"))
    run("restore", ok=False)
    run("sync", ok=False)
    assert b"changed" in path.read_bytes()
    path.write_bytes(active)
    run("restore")
    assert path.read_bytes() == original
    path.unlink()
    run("add", url + "/v1")
    model = "gpt-6.3-astra"
    run("sync")
    doc = json.loads(path.read_bytes())
    assert doc["env"]["ANTHROPIC_MODEL"] == model
    doc["theme"] = "dark"
    path.write_text(json.dumps(doc))
    run("sync")
    run("restore")
    assert json.loads(path.read_bytes()) == {"theme": "dark"}
    assert baseline == files()
    print(
        "Claude Code: address binding, no-write failures, sync, conflict, restore, Codex unchanged OK"
    )
