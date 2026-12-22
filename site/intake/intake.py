"""CPA website intake. Only nginx can submit. Administrative commands use local OS access."""

import argparse
import hashlib
import json
import os
import re
import secrets
import socket
import socketserver
import sqlite3
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path

STATE = Path("/var/lib/cpa-intake")
ORIGIN = "https://cpa.aishui.ren"
GOALS = ("接入测试", "联合教程", "生态墙展示")
LIMIT = 24576
DAY = 86400
LABEL = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
EMAIL = re.compile(
    r"[a-z0-9_+%-]+(?:\.[a-z0-9_+%-]+)*@(?:" + LABEL + r"\.)+[a-z]{2,63}", re.IGNORECASE | re.ASCII
)
PRIVATE = re.compile(
    r"\b(?:(?:sk|cr)[-_][a-z0-9_-]{10,}|cpa_[a-z0-9_-]{20,}|cpa-[a-z0-9]{24,})|bearer\s+\S{8,}|-----BEGIN [A-Z ]*PRIVATE KEY"
    r"|(?:密钥|密码|password|api[_ -]?key|access[_ -]?token)\s*[=:：]\s*\S{5,}",
    re.IGNORECASE,
)
CODES = {"invalid": 400, "private": 422, "limit": 429}


class Invalid(ValueError):
    pass


def normalize(payload):
    if not isinstance(payload, dict) or set(payload) != {"intro", "email", "goals"}:
        raise Invalid("invalid")
    text, mail, goals = payload["intro"], payload["email"], payload["goals"]
    if not isinstance(text, str) or not isinstance(mail, str) or not isinstance(goals, list):
        raise Invalid("invalid")
    if len(goals) > 3 or not all(item in GOALS for item in goals) or len(set(goals)) != len(goals):
        raise Invalid("invalid")
    if re.search(r"[\x00-\x08\x0b-\x1f\x7f\u202a-\u202e\u2066-\u2069\ud800-\udfff]", text):
        raise Invalid("invalid")
    if (
        len(mail) > 254
        or not EMAIL.fullmatch(mail)
        or len(mail.split("@")[0]) > 64
        or re.search(r"[@.]example\.(com|org|net)$", mail, re.IGNORECASE)
    ):
        raise Invalid("invalid")
    text = text.strip()
    if (
        not 2 <= len(text) <= 4000
        or EMAIL.fullmatch(text)
        or "云帆 API 希望接入 Codex 和 Claude Code" in text
    ):
        raise Invalid("invalid")
    if PRIVATE.search(text) or PRIVATE.search(mail):
        raise Invalid("private")
    return {"intro": text, "email": mail, "goals": [g for g in GOALS if g in goals]}


def database(directory=STATE):
    db = sqlite3.connect(directory / "requests.db", timeout=3, isolation_level=None)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA secure_delete=ON")
    db.execute("""CREATE TABLE IF NOT EXISTS requests(
        number TEXT PRIMARY KEY, created INTEGER NOT NULL, fingerprint TEXT NOT NULL,
        source TEXT NOT NULL, contact TEXT NOT NULL, data TEXT,
        status TEXT NOT NULL DEFAULT 'queued', message TEXT UNIQUE, reply TEXT UNIQUE)""")
    db.execute("CREATE INDEX IF NOT EXISTS recent ON requests(created)")
    db.execute("CREATE INDEX IF NOT EXISTS identical ON requests(fingerprint)")
    return db


def cleanup(db, now):
    # No long-term local copy of correspondence. Unresolved work remains visible until reviewed.
    db.execute('DELETE FROM requests WHERE created<? AND status IN ("closed","hold")', (now - 30 * DAY,))
    db.execute("UPDATE requests SET source='',contact='' WHERE created<? AND source!=''", (now - DAY,))


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def receive(db, payload, source, now):
    item = normalize(payload)
    data = json.dumps(item, ensure_ascii=False)
    fingerprint = digest(json.dumps({**item, "email": item["email"].lower()}, ensure_ascii=False))
    contact = digest(item["email"].lower())
    db.execute("BEGIN IMMEDIATE")
    with db:
        cleanup(db, now)
        existing = db.execute(
            "SELECT number FROM requests WHERE fingerprint=? AND created>=?", (fingerprint, now - DAY)
        ).fetchone()
        if existing:
            return existing[0]
        # A keyed, short-lived network identifier, never a stored raw IP.
        db.execute("CREATE TABLE IF NOT EXISTS salt (id INTEGER PRIMARY KEY, value TEXT)")
        db.execute("INSERT OR IGNORE INTO salt VALUES(1,?)", (secrets.token_hex(32),))
        network = digest(db.execute("SELECT value FROM salt WHERE id=1").fetchone()[0] + source)
        totals = db.execute(
            """SELECT count(*),sum(source=? AND created>?),sum(contact=?)
                            FROM requests WHERE created>=?""",
            (network, now - 3600, contact, now - DAY),
        ).fetchone()
        if totals[0] >= 100 or (totals[1] or 0) >= 6 or (totals[2] or 0) >= 3:
            raise Invalid("limit")
        number = "CPA-" + secrets.token_hex(8).upper()
        db.execute(
            """INSERT INTO requests(number,created,fingerprint,source,contact,data)
                     VALUES (?,?,?,?,?,?)""",
            (number, now, fingerprint, network, contact, data),
        )
        return number


class Intake(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(6)
        super().setup()

    def log_message(self, *args):
        pass  # Never log submissions, address or request headers.

    def result(self, status, **body):
        data = json.dumps(body).encode()
        self.send_response_only(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        if self.path != "/partners/apply" or self.headers.get("Origin") != ORIGIN:
            return self.result(403, error="invalid")
        if self.headers.get_content_type() != "application/json":
            return self.result(415, error="invalid")
        length = self.headers.get("Content-Length", "")
        if not re.fullmatch("[0-9]{1,5}", length) or not 1 <= int(length) <= LIMIT:
            return self.result(413, error="invalid")
        try:
            data = self.rfile.read(int(length))
            if len(data) != int(length):
                raise Invalid("invalid")
            item = json.loads(data.decode("utf-8"))
            number = receive(
                self.server.db, item, self.headers["X-Intake-Source"] or "", int(time.time())
            )
        except Invalid as exc:
            return self.result(CODES[str(exc)], error=str(exc))
        except (ValueError, RecursionError):
            return self.result(400, error="invalid")
        except sqlite3.Error:
            return self.result(503, error="unavailable")
        self.result(202, number=number)


class Server(socketserver.UnixStreamServer):
    def handle_error(self, request, client_address):
        print("intake request interrupted", file=sys.stderr)


def serve(db):
    if os.environ.get("LISTEN_PID") != str(os.getpid()) or os.environ.get("LISTEN_FDS") != "1":
        raise SystemExit("Expected systemd socket")
    with Server(None, Intake, bind_and_activate=False) as server:
        server.socket.close()
        server.socket = socket.socket(fileno=3)
        server.db = db
        server.serve_forever()


def queue(db, action, number=None, receipt=None):
    """Private CLI only. Claim before external delivery, reconcile uncertain sends by ID."""
    if action == "pending":
        cleanup(db, int(time.time()))
        return [
            dict(row)
            for row in db.execute(
                "SELECT number,created,status,message FROM requests WHERE status IN ('queued','sending','received') ORDER BY created"
            )
        ]
    if not number or not re.fullmatch("CPA-[A-F0-9]{16}", number):
        raise SystemExit("Invalid number")
    db.execute("BEGIN IMMEDIATE")
    with db:
        row = db.execute("SELECT * FROM requests WHERE number=?", (number,)).fetchone()
        if not row:
            raise SystemExit("Unknown number")
        if action == "show":
            return {
                "number": number,
                "status": row["status"],
                "message": row["message"],
                "reply": row["reply"],
                "form": json.loads(row["data"]) if row["data"] else None,
            }
        before, after = {
            "claim": ("queued", "sending"),
            "received": ("sending", "received"),
            "close": ("received", "closed"),
            "hold": ("received", "hold"),
        }[action]
        if row["status"] != before:
            raise SystemExit("STOP already handled or out of order")
        if action in ("received", "close") and (
            not receipt or not re.fullmatch("[a-f0-9]{12,24}", receipt) or receipt == row["message"]
        ):
            raise SystemExit("Invalid Gmail receipt")
        if action == "received":
            db.execute("UPDATE requests SET message=? WHERE number=?", (receipt, number))
        if action in ("close", "hold"):
            db.execute("UPDATE requests SET data=NULL,reply=? WHERE number=?", (receipt, number))
        db.execute("UPDATE requests SET status=? WHERE number=?", (after, number))
        return {"number": number, "status": after}


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    ops = parser.add_subparsers(dest="action", required=True)
    for name in ("serve", "pending", "show", "claim", "received", "close", "hold"):
        op = ops.add_parser(name)
        if name not in ("serve", "pending"):
            op.add_argument("number")
        if name in ("received", "close"):
            op.add_argument("receipt")
    args = vars(parser.parse_args())
    db = database()
    if args["action"] == "serve":
        serve(db)
    else:
        print(json.dumps(queue(db, **args), ensure_ascii=False))


if __name__ == "__main__":
    main()
