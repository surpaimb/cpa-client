"""Local tests use no network or real mail."""

import concurrent.futures
import json
import socket
import tempfile
import threading
import time
import unittest
from pathlib import Path

import intake as app


class Tests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.db = app.database(self.dir)
        self.addCleanup(self.db.close)
        self.item = {
            "email": "test+demo@partner.invalid",
            "intro": "联合撰写教程",
            "goals": ["联合教程"],
        }
        self.now = int(time.time())

    def receive(self, **values):
        return app.receive(self.db, {**self.item, **values}, "network", self.now)

    def test_validation(self):
        for key, values in {
            "email": [
                "m@ex",
                "a@a.com\r\nx",
                "a@-test.net",
                "a@b.com,cc@ex.com",
                "team@example.com",
                12,
            ],
            "intro": [" ", "x" * 4001, "\x00", "\ud800", self.item["email"], "密码：" + "x" * 10],
            "goals": [["联合教程", "联合教程"], [{}], ["禁止"], "接入测试", None],
            "extra": ["ignored"],
        }.items():
            for value in values:
                with self.assertRaises(app.Invalid):
                    self.receive(**{key: value})
        self.assertEqual([], app.queue(self.db, "pending"))
        self.receive(intro="测" * 4000, goals=[])

    def test_plus_alias_in_both_fields(self):
        alias = "contact+cpa-intake-check@partner.invalid"
        number = self.receive(email=alias, intro="合作联络 " + alias)
        self.assertEqual(app.queue(self.db, "show", number)["form"]["email"], alias)
        with self.assertRaisesRegex(app.Invalid, "private"):
            self.receive(intro="请联系 cpa_" + "x" * 36)

    def test_repeat_and_limit(self):
        number = self.receive()
        self.assertEqual(self.receive(email=self.item["email"].upper()), number)
        self.receive(intro="另一条")
        self.receive(intro="第三条")
        with self.assertRaisesRegex(app.Invalid, "limit"):
            self.receive(intro="第四条")
        for i in range(3):
            self.receive(email=f"person{i}@partner.invalid")
        with self.assertRaisesRegex(app.Invalid, "limit"):
            self.receive(email="too@partner.invalid")
        self.now += app.DAY + 1
        self.assertNotEqual(self.receive(), number)

    def test_atomic(self):
        def attempt(claim):
            db = app.database(self.dir)
            try:
                if claim:
                    return app.queue(db, "claim", claim)["status"]
                return app.receive(db, self.item, "network", self.now)
            except SystemExit:
                return "blocked"
            finally:
                db.close()

        with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
            numbers = list(pool.map(attempt, [None] * 10))
            self.assertEqual(len(set(numbers)), 1)
            claims = list(pool.map(attempt, numbers))
            self.assertEqual(claims.count("sending"), 1)
        self.assertEqual(len(app.queue(self.db, "pending")), 1)

    def test_stages_and_retention(self):
        n = self.receive()

        def move(action, receipt=None):
            return app.queue(self.db, action, n, receipt)

        self.assertNotIn("email", str(app.queue(self.db, "pending")))
        with self.assertRaises(SystemExit):
            move("received", "1" * 16)
        move("claim")
        with self.assertRaises(SystemExit):
            move("claim")
        with self.assertRaises(SystemExit):
            move("received", "bad")
        self.assertEqual(move("show")["form"], self.item)
        move("received", "1" * 16)
        with self.assertRaises(SystemExit):
            move("close", "1" * 16)
        move("close", "2" * 16)
        self.assertIsNone(move("show")["form"])
        self.assertEqual([], app.queue(self.db, "pending"))
        self.assertEqual(n, self.receive())
        app.cleanup(self.db, self.now + 31 * app.DAY)
        with self.assertRaises(SystemExit):
            move("show")

    def test_socket(self):
        path = str(self.dir / "test.sock")

        def handle():
            db = app.database(self.dir)
            try:
                server.db = db
                server.handle_request()
            finally:
                db.close()

        def post(origin=app.ORIGIN, body=None, content="application/json"):
            body = body if body is not None else json.dumps(self.item).encode()
            head = f"POST /partners/apply HTTP/1.0\r\nContent-Type: {content}\r\nOrigin: {origin}\r\nContent-Length: {len(body)}\r\n\r\n"
            with socket.socket(socket.AF_UNIX) as sock:
                t = threading.Thread(target=handle)
                t.start()
                sock.settimeout(3)
                sock.connect(path)
                sock.sendall(head.encode() + body)
                result = sock.makefile("rb").read()
                t.join(3)
            self.assertNotIn(b"partner.invalid", result)
            return int(result.split()[1])

        with app.Server(path, app.Intake) as server:
            self.assertEqual(post(origin="null"), 403)
            self.assertEqual(post(content="text/plain"), 415)
            self.assertEqual(post(body=b"!"), 400)
            self.assertEqual(post(), 202)
            self.assertEqual(post(), 202)
            self.assertEqual(len(app.queue(self.db, "pending")), 1)


if __name__ == "__main__":
    unittest.main()
