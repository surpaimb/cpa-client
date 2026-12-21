#!/usr/bin/env python3
"""Mirror one public CPA release without executing code from the release."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import zipfile
from http.client import IncompleteRead
from urllib.error import URLError
from urllib.parse import urlsplit
from urllib.request import build_opener, HTTPRedirectHandler, ProxyHandler, Request

REPO = "surpaimb/cpa-client"
LATEST = f"https://api.github.com/repos/{REPO}/releases/latest"
DOWNLOAD = f"https://api.github.com/repos/{REPO}/releases/assets"
VERSION = r"(?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2}"
SUFFIXES = ("macos-universal.dmg", "windows-x64-setup.exe")
SUMS = "SHA256SUMS.txt"
MAX_INSTALLER = 512 * 1024**2
RESERVE = 1024**3


class InvalidRelease(Exception):
    pass


def require(condition, message):
    if not condition:
        raise InvalidRelease(message)


class GitHubRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        url = urlsplit(newurl)
        require(url.scheme == "https" and url.netloc in {
            "release-assets.githubusercontent.com", "objects.githubusercontent.com",
        }, "unexpected asset redirect")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


http = build_opener(ProxyHandler({}), GitHubRedirect())


def fetch(url, byte_range=None):
    headers = {"User-Agent": "cpa-client-release-sync"}
    if byte_range:
        headers["Range"] = f"bytes={byte_range[0]}-{byte_range[1]}"
    headers["Accept"] = "application/vnd.github+json" if url == LATEST else "application/octet-stream"
    return http.open(Request(url, headers=headers), timeout=60)


def retry(operation):
    for attempt in range(3):
        try:
            return operation()
        except (TimeoutError, ConnectionError, URLError, IncompleteRead) as exc:
            if attempt == 2 or getattr(exc, "code", 500) < 500:
                raise
            print(f"retrying after {type(exc).__name__}", flush=True)
            time.sleep(2 ** (attempt + 1))


def latest():
    with fetch(LATEST) as response:
        require(response.status == 200, "release lookup failed")
        data = response.read(2 * 1024**2 + 1)
        require(len(data) <= 2 * 1024**2, "release metadata too large")
        return json.loads(data)


def installer_names(version):
    return [f"CPA-{version}-{suffix}" for suffix in SUFFIXES]


CHANNELS = ("csdn", "wx", "xhs", "jj", "zh", "bili", "dy", "check")


def kit_name(version):
    return f"CPA-{version}-channels.zip"


def channel_names(version):
    return [f"CPA-{version}-{ch}-{suffix}" for ch in CHANNELS for suffix in SUFFIXES]


def unpack_kit(archive, version, dest):
    # Exactly the fixed installer set. Never use archive paths as filesystem destinations.
    manifest = {}
    with zipfile.ZipFile(archive) as z:
        expected = channel_names(version)
        require(sorted(z.namelist()) == sorted(expected), "unexpected channel inventory")
        for name in expected:
            info = z.getinfo(name)
            require(info.compress_type == zipfile.ZIP_STORED and 0 < info.file_size <= 64 * 1024**2,
                    "invalid channel package")
            path = dest / name
            with z.open(info) as src, path.open("xb") as out:
                copy_exact(src, out, info.file_size)
            with path.open("rb") as f:
                digest = hashlib.file_digest(f, "sha256").hexdigest()
            manifest[name] = dict(size=info.file_size, digest="sha256:" + digest)
            verify_file(path, manifest[name])
    return manifest


def channel_page(template, version, ch, metadata):
    targets = {name: name.replace(f"CPA-{version}-", f"CPA-{version}-{ch}-")
               for name in installer_names(version)}
    page = render(template, version, {name: metadata[other] for name, other in targets.items()})
    for name, other in targets.items():
        page = page.replace("/downloads/" + name, "/downloads/" + other)
    require(page.count("</main>") == 1, "missing main")
    return page.replace("</main>", '<p class="channel-notice">渠道版首次从安装位置启动时，仅统计一次来源、系统和版本。'
                        '<a href="/">下载不含统计的通用版</a></p></main>')


def version_tuple(version):
    require(re.fullmatch(VERSION, version), "expected a stable version number")
    return tuple(map(int, version.split(".")))


def selected_assets(release, version):
    names = installer_names(version)
    assets = {}
    for asset in release["assets"]:
        name = asset["name"]
        if name not in (*names, SUMS, kit_name(version)):
            continue
        require(name not in assets and asset["state"] == "uploaded", "incomplete or duplicate asset")
        require(0 < asset["size"] <= (65536 if name == SUMS else MAX_INSTALLER),
                "invalid asset size")
        require(re.fullmatch(r"sha256:[0-9a-f]{64}", asset.get("digest") or ""),
                "missing GitHub SHA-256 digest")
        require(type(asset["id"]) is int and asset["id"] > 0, "invalid GitHub asset ID")
        assets[name] = asset
    require(all(n in assets for n in names), "waiting for both Windows and macOS installers")
    return assets


def verify_file(path, asset):
    require(path.is_file() and not path.is_symlink(), "missing regular file")
    require(path.stat().st_size == asset["size"], "asset size mismatch")
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
        require(asset["digest"] == "sha256:" + digest, f"SHA-256 mismatch for {path.name}")
        if path.suffix == ".exe":
            stream.seek(0)
            require(stream.read(2) == b"MZ", "invalid Windows installer")
        if path.suffix == ".dmg":
            require(asset["size"] >= 512, "truncated DMG")
            stream.seek(-512, os.SEEK_END)
            require(stream.read(4) == b"koly", "invalid DMG")


def copy_exact(response, out, remaining):
    while chunk := response.read(min(remaining + 1, 64 * 1024)):
        remaining -= len(chunk)
        require(remaining >= 0, "oversized asset")
        out.write(chunk)
    require(remaining == 0, "truncated asset")


def download(tag, asset, path):
    # Only fetch fixed paths. For larger files, use up to four bounded byte ranges.
    url = f"{DOWNLOAD}/{asset['id']}"
    print(f"fetching {tag} {path.name}", flush=True)
    size = asset["size"]
    path.touch(exist_ok=False)

    def whole(initial=None):
        def transfer():
            nonlocal initial
            with initial or fetch(url) as response, path.open("wb") as out:
                initial = None
                require(response.status == 200, "asset download failed")
                copy_exact(response, out, size)
        retry(transfer)

    if size <= 1024**2:
        whole()
    else:
        def part(bounds, initial=None):
            start, end = bounds

            def transfer():
                nonlocal initial, start
                with initial or fetch(direct_url, (start, end)) as response:
                    initial = None
                    require(response.status == 206 and
                            response.headers.get("Content-Range") == f"bytes {start}-{end}/{size}",
                            "unexpected response range")
                    with path.open("r+b") as out:
                        out.seek(start)
                        try:
                            copy_exact(response, out, end - start + 1)
                        except (TimeoutError, ConnectionError, URLError, IncompleteRead):
                            # Resume only fully written chunks. If EOF verification timed
                            # out, repeat the last byte to check the range boundary.
                            start = min(out.tell(), end)
                            raise

            retry(transfer)

        width = (size + 3) // 4
        bounds = [(i, min(i + width, size) - 1) for i in range(0, size, width)]
        with retry(lambda: fetch(url, bounds[0])) as first:
            direct_url = first.geturl()
            if first.status == 200:  # Server ignored Range.
                whole(first)
            else:
                with ThreadPoolExecutor(max_workers=3) as pool:
                    others = [pool.submit(part, b) for b in bounds[1:]]
                    part(bounds[0], first)
                    for task in others:
                        task.result()
    verify_file(path, asset)


def manifest_names(version, assets):
    names = installer_names(version)
    return names + ([kit_name(version)] if kit_name(version) in assets else [])


def checksum_text(version, assets):
    return "".join(f"{assets[n]['digest'][7:]}  {n}\n" for n in manifest_names(version, assets))


def check_manifest(path, version, assets):
    hashes = {}
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        if not line.strip():
            continue
        match = re.fullmatch(r"([0-9a-fA-F]{64}) [ *](.+)", line)
        require(match and match[2] not in hashes, "invalid SHA256SUMS.txt")
        hashes[match[2]] = match[1].lower()
    for name in manifest_names(version, assets):
        require(hashes.get(name) == assets[name]["digest"][7:], "checksums disagree with GitHub")


def render(html, version, assets):
    # The checked-in HTML is also a working, build-free offline preview.
    html, count = re.subn(r"(v|CPA-)" + VERSION, lambda m: m[1] + version, html)
    require(count == 5, "unexpected version fields in the page template")
    for name in installer_names(version):
        pattern = r'<a class="download" href="/downloads/' + re.escape(name) + r'"[^>]*>.*?</a>'
        anchor = re.search(pattern, html, re.S)
        require(anchor, "missing download link in template")
        size = f"{assets[name]['size'] / 1_000_000:.1f} MB"
        label, count = re.subn(r"\d+\.\d+ MB", size, anchor[0])
        require(count == 2, "expected visible and accessible file sizes")
        html = html.replace(anchor[0], label)
    require(html.count('/downloads/SHA256SUMS.txt') == 1, "missing checksum link")
    return html.replace('/downloads/SHA256SUMS.txt', f'/downloads/CPA-{version}-SHA256SUMS.txt')


def update_feed(version, assets, key):
    # Only called after both files match GitHub's release digests and the manifest.
    mac, win = (assets[name]["digest"][7:] for name in installer_names(version))
    message = f"CPA Client update v1\n{version}\n{win}\n{mac}\n".encode("ascii")
    with tempfile.TemporaryDirectory() as td:
        payload = Path(td) / "payload"
        payload.write_bytes(message)
        signature = subprocess.check_output([
            "openssl", "pkeyutl", "-sign", "-rawin", "-inkey", str(key), "-in", str(payload)
        ], timeout=10)
    require(len(signature) == 64, "invalid Ed25519 signature length")
    return json.dumps(dict(version=version, windows=win, macos=mac, signature=signature.hex())) + "\n"


def sync(root, template, release, key=None):
    require(release["draft"] is False and release["prerelease"] is False, "not a stable release")
    tag = release["tag_name"]
    require(re.fullmatch("v" + VERSION, tag), "expected tag vX.Y.Z")
    version = tag[1:]
    current = root / "current"
    target = root / version
    require(not current.exists() or current.is_symlink(), "invalid current link")
    previous = os.readlink(current) if current.is_symlink() else None
    if previous and version_tuple(version) < version_tuple(previous):
        return f"ignoring older {tag}; serving v{previous}"
    assets = selected_assets(release, version)
    checksums = checksum_text(version, assets)
    page = render(template.read_text(encoding="utf-8"), version, assets)
    kit = kit_name(version)
    if target.exists():
        require(target.is_dir() and not target.is_symlink(), "invalid release directory")
        require((target / SUMS).read_text() == checksums, "same tag has different assets; publish a new version")
        for name in installer_names(version):
            verify_file(target / name, assets[name])
        require((target / "index.html").read_text(encoding="utf-8") == page, "stored page differs from template")
        if kit in assets:
            require((target / "channels.sha256").is_file(), "missing installed channels")
        if key:
            # Backfill an existing verified release, e.g. when enabling updates.
            feed = update_feed(version, assets, key)
            output = target / "update.json"
            if not output.exists() or output.read_text() != feed:
                with tempfile.TemporaryDirectory(dir=root, prefix=".sync-") as tmp:
                    pending = Path(tmp) / "update.json"
                    pending.write_text(feed)
                    pending.chmod(0o644)
                    pending.replace(output)
        if previous == version:
            return f"already serving {tag}"
    else:
        needed = sum(a["size"] for a in assets.values())
        require(shutil.disk_usage(root).free >= needed + RESERVE, "insufficient free disk space")

    # Download and verify privately, then rename on the same filesystem.
    with tempfile.TemporaryDirectory(dir=root, prefix=".sync-") as tmp:
        stage = Path(tmp)
        if not target.exists():
            dest = stage / version
            dest.mkdir()
            if SUMS in assets:
                download(tag, assets[SUMS], stage / SUMS)
                check_manifest(stage / SUMS, version, assets)
            for name in installer_names(version):
                download(tag, assets[name], dest / name)
            if kit in assets:
                download(tag, assets[kit], stage / kit)
                meta = unpack_kit(stage / kit, version, dest)
                sums = "".join(f"{a['digest'][7:]}  {n}\n" for n, a in meta.items())
                (dest / "channels.sha256").write_text(sums, encoding="ascii")
                for ch in CHANNELS:
                    content = channel_page(template.read_text(encoding="utf-8"), version, ch, meta)
                    content = content.replace(f"/downloads/CPA-{version}-SHA256SUMS.txt",
                                              f"/downloads/CPA-{version}-channels.sha256")
                    (dest / f"channel-{ch}.html").write_text(content, encoding="utf-8")
            (dest / SUMS).write_text(checksums, encoding="ascii")
            (dest / "index.html").write_text(page, encoding="utf-8")
            if key:
                (dest / "update.json").write_text(update_feed(version, assets, key))
            for file in dest.iterdir():
                file.chmod(0o644)
            dest.chmod(0o755)
            dest.rename(target)
        next_link = stage / "current"
        next_link.symlink_to(version)
        next_link.replace(current)
    return f"published {tag}"


def interrupted(signum, frame):
    raise SystemExit("sync interrupted")


def main():
    signal.signal(signal.SIGTERM, interrupted)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="dedicated releases directory")
    parser.add_argument("template", type=Path, help="local downloads/index.html")
    args = parser.parse_args()
    with (args.root / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        credentials = os.environ.get("CREDENTIALS_DIRECTORY")
        key = Path(credentials) / "cpa-update.key" if credentials else None
        print(sync(args.root, args.template, retry(latest), key))


if __name__ == "__main__":
    try:
        main()
    except InvalidRelease as exc:
        sys.exit(f"release not published: {exc}")
    except Exception as exc:
        # Do not put temporary signed download URLs in the journal.
        sys.exit(f"release sync failed: {type(exc).__name__} {getattr(exc, 'code', '')}")
