import hashlib
import io
import json
import subprocess
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import sync_release as sync


TEMPLATE = Path(__file__).resolve().parents[1] / "downloads/index.html"


class Response(io.BytesIO):
    status = 200

    def geturl(self):
        return self.url


def fixture(version, *, manifest=True, extra=b""):
    mac, win = sync.installer_names(version)
    files = {
        mac: b"d" * 2_300_000 + b"koly" + bytes(508),
        win: b"MZ" + b"w" * 6_100_000 + extra,
    }
    if manifest:
        files[sync.SUMS] = "".join(
            f"{hashlib.sha256(value).hexdigest()}  {name}\n" for name, value in files.items()
        ).encode()
    assets = [
        dict(name=name, id=i, state="uploaded", size=len(value),
             digest="sha256:" + hashlib.sha256(value).hexdigest())
        for i, (name, value) in enumerate(files.items(), 1)
    ]
    return dict(tag_name="v" + version, assets=assets, prerelease=False, draft=False), files


class SyncTests(unittest.TestCase):
    def test_kit_and_channel_pages(self):
        import io, zipfile
        version = "0.2.10"
        release, files = fixture(version, manifest=False)
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as z:
            for name in sync.channel_names(version):
                z.writestr(name, (b"koly"+bytes(508)) if name.endswith("dmg") else b"MZ")
        kit = sync.kit_name(version)
        files[kit] = buf.getvalue()
        release["assets"].append(dict(name=kit, id=3, state="uploaded",
                                      digest="sha256:"+hashlib.sha256(files[kit]).hexdigest(),
                                      size=len(files[kit])))
        self.publish(release, files)
        self.assertNotIn("渠道版", (self.current/"index.html").read_text())
        for channel in sync.CHANNELS:
            html = (self.current/f"channel-{channel}.html").read_text()
            self.assertIn('href="/">下载不含统计的通用版', html)
            self.assertEqual(html.count(f"/downloads/CPA-{version}-{channel}-"), 2)
            self.assertIn(f"/downloads/CPA-{version}-channels.sha256", html)
        self.publish(release, files)
        with zipfile.ZipFile(buf, "a") as z:
            z.writestr("../outside", b"")
        buf.seek(0)
        with self.assertRaises(sync.InvalidRelease):
            sync.unpack_kit(buf, version, self.root)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.current = self.root / "current"
        self.publish(*fixture("0.2.2"))

    def publish(self, release, files, key=None):
        def fetch(url, bounds=None):
            self.assertTrue(url.startswith(sync.DOWNLOAD + "/"))
            body = files[release["assets"][int(url.rsplit("/", 1)[-1]) - 1]["name"]]
            if not bounds or sync.SUMS not in files:
                response = Response(body)
                response.url = url
                return response
            start, end = bounds
            response = Response(body[start:end+1])
            response.url = url
            response.status = 206
            response.headers = {"Content-Range": f"bytes {start}-{end}/{len(body)}"}
            return response

        with patch.object(sync, "fetch", fetch):
            return sync.sync(self.root, TEMPLATE, release, key)

    def test_signed_feed_and_failed_signing(self):
        private, public = self.root / "private", self.root / "public"
        subprocess.run(["openssl", "genpkey", "-algorithm", "ED25519", "-out", private], check=True)
        subprocess.run(["openssl", "pkey", "-in", private, "-pubout", "-out", public], check=True)
        for version in ("0.2.2", "0.2.5"):
            release, files = fixture(version)
            self.publish(release, files, private)
            feed = json.loads((self.current / "update.json").read_text())
            mac, win = [hashlib.sha256(files[name]).hexdigest() for name in sync.installer_names(version)]
            self.assertEqual((feed["version"], feed["windows"], feed["macos"]), (version, win, mac))
            sig, payload = self.root / "sig", self.root / "message"
            sig.write_bytes(bytes.fromhex(feed["signature"]))
            payload.write_bytes(f"CPA Client update v1\n{version}\n{win}\n{mac}\n".encode())
            subprocess.run(["openssl", "pkeyutl", "-verify", "-rawin", "-pubin",
                            "-inkey", public, "-sigfile", sig, "-in", payload], check=True)
        with patch.object(sync, "update_feed", side_effect=RuntimeError), self.assertRaises(RuntimeError):
            self.publish(*fixture("0.2.6"), key=private)
        self.assertEqual(self.current.readlink(), Path("0.2.5"))
        self.assertFalse((self.root / "0.2.6").exists())

    def test_switch_and_keep_old_links(self):
        self.publish(*fixture("0.2.10", manifest=False))
        self.assertEqual(self.current.readlink(), Path("0.2.10"))
        page = (self.current / "index.html").read_text()
        self.assertIn("releases/tag/v0.2.10", page)
        self.assertIn("<span>v0.2.10</span>", page)
        self.assertIn("随手点（上海）广告有限公司版权所有", page)
        self.assertIn('href="http://beian.miit.gov.cn"', page)
        self.assertEqual(page.count("沪ICP备16027901号"), 1)
        self.assertIn("/downloads/CPA-0.2.10-SHA256SUMS.txt", page)
        self.assertNotIn("0.2.2", page)
        for name in sync.installer_names("0.2.10"):
            self.assertIn("/downloads/" + name, page)
            digest = hashlib.sha256((self.current / name).read_bytes()).hexdigest()
            self.assertIn(digest + "  " + name, (self.current / sync.SUMS).read_text())
        for name in sync.installer_names("0.2.2"):
            self.assertTrue((self.root / "0.2.2" / name).is_file())
        for size in ("2.3 MB", "6.1 MB"):
            self.assertEqual(page.count(size), 2)

    def test_retry_transient_errors_only(self):
        with patch.object(sync.time, "sleep") as sleep:
            operation = Mock(side_effect=[TimeoutError(), ConnectionError(), "ok"])
            self.assertEqual(sync.retry(operation), "ok")
            self.assertEqual(sleep.call_count, 2)
            operation = Mock(side_effect=sync.InvalidRelease("mismatch"))
            with self.assertRaises(sync.InvalidRelease):
                sync.retry(operation)
            self.assertEqual(operation.call_count, 1)

    def test_retry_body_timeout_including_first_range(self):
        release, files = fixture("0.2.4")
        asset = release["assets"][1]
        data = files[asset["name"]]
        width = (len(data) + 3) // 4

        class Interrupted(Response):
            def read(self, n):
                if self.tell():
                    raise TimeoutError
                return super().read(n)

        for mode in ("ranges", "ignored", "manifest"):
            with self.subTest(mode=mode), patch.object(sync.time, "sleep"):
                calls = []
                item = release["assets"][2] if mode == "manifest" else asset

                def fetch(url, bounds=None):
                    calls.append(bounds)
                    if mode != "ranges":
                        body = files[item["name"]]
                        response = Interrupted(body) if len(calls) == 1 else Response(body)
                    else:
                        start, end = bounds
                        kind = Interrupted if start in (0, width) else Response
                        response = kind(data[start:end+1])
                        response.status = 206
                        response.headers = {"Content-Range": f"bytes {start}-{end}/{len(data)}"}
                    response.url = url
                    return response

                path = self.root / mode
                with patch.object(sync, "fetch", fetch):
                    sync.download("v0.2.4", item, path)
                self.assertEqual(path.read_bytes(), files[item["name"]])
                if mode == "ranges":
                    self.assertIn((65536, width - 1), calls)
                    self.assertIn((width + 65536, 2 * width - 1), calls)
                    self.assertEqual(len(calls), 6)
                else:
                    self.assertEqual(len(calls), 2)

    def test_invalid_range_does_not_publish(self):
        release, _ = fixture("0.2.3", manifest=False)

        def bad_range(url, bounds):
            response = Response(b"invalid")
            response.url = url
            response.status = 206
            response.headers = {"Content-Range": "bytes 1-7/30"}
            return response
        with patch.object(sync, "fetch", bad_range), self.assertRaises(sync.InvalidRelease):
            sync.sync(self.root, TEMPLATE, release)
        self.assertEqual(self.current.readlink(), Path("0.2.2"))
        self.assertFalse((self.root / "0.2.3").exists())

    def test_no_redownload_or_downgrade(self):
        for version in ("0.2.2", "0.2.1"):
            self.publish(fixture(version)[0], {})
            self.assertEqual(self.current.readlink(), Path("0.2.2"))
        with self.assertRaises(sync.InvalidRelease):
            self.publish(*fixture("0.2.2", extra=b"changed"))
        self.assertEqual(self.current.readlink(), Path("0.2.2"))

    def test_bad_metadata(self):
        for changes in (dict(draft=True), dict(prerelease=True), dict(tag_name="../evil"),
                        dict(tag_name="v1.0.0-rc.1"), dict(assets=[])):
            release, files = fixture("1.0.0")
            with self.subTest(changes=changes), self.assertRaises(sync.InvalidRelease):
                self.publish(release | changes, files)
        self.assertEqual(self.current.readlink(), Path("0.2.2"))

    def test_failure_does_not_expose_partial_files(self):
        for failure in ("missing", "digest", "manifest", "short", "size", "network", "storage"):
            release, files = fixture("1.0.0")
            win = release["assets"][1]
            with self.subTest(failure=failure), patch.object(sync, "RESERVE", 2**65 if failure == "storage" else 0):
                if failure == "missing":
                    release["assets"].pop(1)
                if failure == "digest":
                    files[win["name"]] = b"MZ" + bytes(win["size"] - 2)
                if failure == "manifest":
                    bad = files[sync.SUMS].replace(b"  CPA-", b"  XXX-")
                    files[sync.SUMS] = bad
                    release["assets"][2]["digest"] = "sha256:" + hashlib.sha256(bad).hexdigest()
                if failure == "short":
                    files[win["name"]] = b"MZ"
                if failure == "size":
                    win["size"] = sync.MAX_INSTALLER + 1
                if failure == "network":
                    del files[win["name"]]
                with self.assertRaises(KeyError if failure == "network" else sync.InvalidRelease):
                    self.publish(release, files)
                self.assertEqual(self.current.readlink(), Path("0.2.2"))
                self.assertFalse((self.root / "1.0.0").exists())
                self.assertFalse(list(self.root.glob(".sync-*")))


if __name__ == "__main__":
    unittest.main()
