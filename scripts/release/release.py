"""Assemble the exact assets consumed by the CPA mirror and publish only on tag pushes."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import urlopen

from version import version_for

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "site/sync"))
import sync_release as mirror

DIST = Path("release")
SITE = "https://cpa.aishui.ren"


def checksum(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def assemble(version):
    assets = {}
    names = mirror.installer_names(version)
    for name in names:
        path = DIST / name
        if not path.is_file() or path.is_symlink() or not 0 < path.stat().st_size <= mirror.MAX_INSTALLER:
            raise ValueError(f"invalid installer {name}")
        asset = {"digest": "sha256:" + checksum(path), "size": path.stat().st_size}
        mirror.verify_file(path, asset)
        assets[name] = asset
    # A future template change must not silently break the mirror.
    mirror.render(Path("site/downloads/index.html").read_text(encoding="utf-8"), version, assets)
    manifest = DIST / mirror.SUMS
    manifest.write_text(mirror.checksum_text(version, assets), encoding="ascii")
    mirror.check_manifest(manifest, version, assets)
    print(manifest.read_text())
    return [DIST / name for name in names] + [manifest]


def gh(*args):
    return subprocess.check_output(["gh", *args], text=True).strip()


def api(path):
    return json.loads(gh("api", f"repos/{mirror.REPO}/{path}"))


def publish(version, paths):
    tag = f"v{version}"
    if (os.environ.get("GITHUB_EVENT_NAME") != "push" or
            os.environ.get("GITHUB_REF") != f"refs/tags/{tag}" or
            os.environ.get("GITHUB_REPOSITORY") != mirror.REPO):
        raise ValueError("only a pushed CPA release tag may publish")
    if api(f"commits/{tag}")["sha"] != os.environ["GITHUB_SHA"]:
        raise ValueError("tag moved after checkout")
    latest = api("releases/latest")["tag_name"]
    if mirror.version_tuple(version) <= mirror.version_tuple(latest.removeprefix("v")):
        raise ValueError(f"release must be newer than {latest}")
    # Keep incomplete uploads private. Do not overwrite an existing release.
    notes = ("Windows x64 · macOS 12+（Apple 芯片和 Intel）\n\n"
             "Windows 缺少 WebView2 时会自动联网补装。两端启动时检测 Codex，支持查看安装指南和重新检测。\n\n"
             "Windows 安装包未签名，macOS 使用临时签名，未经 Apple 公证。\n\n"
             "附件包含 SHA256SUMS.txt。官网校验完成后会同步更新。\n\n" + SITE)
    gh("release", "create", tag, *map(str, paths), "--repo", mirror.REPO,
       "--draft", "--verify-tag", "--title", f"CPA Client {tag}", "--notes", notes)
    draft = json.loads(gh("release", "view", tag, "--repo", mirror.REPO,
                          "--json", "databaseId,isDraft,tagName"))
    if not draft["isDraft"] or draft["tagName"] != tag:
        raise ValueError("expected this tag's draft")
    release = api(f"releases/{draft['databaseId']}")
    uploaded = mirror.selected_assets(release, version)
    for path in paths:
        mirror.verify_file(path, uploaded[path.name])
    if api(f"commits/{tag}")["sha"] != os.environ["GITHUB_SHA"]:
        raise ValueError("tag changed during upload")
    print(gh("release", "edit", tag, "--repo", mirror.REPO, "--draft=false", "--latest"))


def verify_site(version):
    manifest = (DIST / mirror.SUMS).read_bytes()
    names = mirror.installer_names(version)
    for attempt in range(50):
        try:
            with urlopen(SITE + "/", timeout=15) as response:
                page = response.read(128 * 1024).decode()
            if f"<span>v{version}</span>" in page and all("/downloads/" + n in page for n in names):
                with urlopen(SITE + "/downloads/SHA256SUMS.txt", timeout=15) as response:
                    if response.read(65536) == manifest:
                        for name in names:
                            with urlopen(SITE + "/downloads/" + name, timeout=90) as stream:
                                if hashlib.file_digest(stream, "sha256").hexdigest() != checksum(DIST / name):
                                    raise ValueError(f"public checksum mismatch: {name}")
                        print(f"Verified {SITE} v{version} and both installers")
                        return
        except (TimeoutError, URLError, ConnectionError) as exc:
            print(f"Waiting for mirror: {type(exc).__name__}")
        if attempt != 49:
            time.sleep(30)
    raise RuntimeError("Release published; mirror not yet confirmed. Check cpa-release-sync.")


if __name__ == "__main__":
    version = version_for("", os.environ["CPA_VERSION"])
    paths = assemble(version)
    if sys.argv[1:] == ["publish"]:
        publish(version, paths)
    elif sys.argv[1:] == ["verify-site"]:
        verify_site(version)
    elif sys.argv[1:] != ["assemble"]:
        sys.exit("Expected assemble, publish or verify-site")
