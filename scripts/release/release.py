"""Assemble the exact assets consumed by the CPA mirror and publish only on tag pushes."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import zipfile
from tempfile import TemporaryDirectory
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
    kit = DIST / mirror.kit_name(version)
    if not kit.exists():
        with zipfile.ZipFile(kit, "x", compression=zipfile.ZIP_STORED) as z:
            for name in mirror.channel_names(version):
                z.write(DIST / name, name)
    with TemporaryDirectory() as td:
        metadata = mirror.unpack_kit(kit, version, Path(td))
        for channel in mirror.CHANNELS:
            mirror.channel_page(Path("site/downloads/index.html").read_text(encoding="utf-8"),
                                version, channel, metadata)
    assets[kit.name] = {"digest": "sha256:" + checksum(kit), "size": kit.stat().st_size}
    # A future template change must not silently break the mirror.
    mirror.render(Path("site/downloads/index.html").read_text(encoding="utf-8"), version, assets)
    manifest = DIST / mirror.SUMS
    manifest.write_text(mirror.checksum_text(version, assets), encoding="ascii")
    mirror.check_manifest(manifest, version, assets)
    print(manifest.read_text())
    return [DIST / name for name in names] + [manifest, kit]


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
             "直接下载 EXE 或 DMG 即为不含渠道统计的通用版。自动更新也使用通用版。\n\n"
             "渠道压缩包供官网分发。渠道版仅在安装后首次启动时统计来源、系统和版本，不发送设备编号、Key 或配置。\n\n"
             "支持修改 API URL、自动检查和安装有签名的更新。v0.2.4 及更早版本请先手动升级一次。\n\n"
             "Windows 安装包未签名，macOS 使用临时签名，未经 Apple 公证。\n\n"
             "附件包含 SHA256SUMS.txt。官网校验完成后会同步更新。\n\n" + SITE)
    highlights = Path("docs/releases") / f"{tag}.md"
    if highlights.is_file():
        notes = highlights.read_text(encoding="utf-8").strip() + "\n\n" + notes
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


def verify_feed(data, version):
    mac, win = (checksum(DIST / name) for name in mirror.installer_names(version))
    feed = json.loads(data)
    signature = bytes.fromhex(feed.pop("signature"))
    if len(data) > 4096 or len(signature) != 64 or feed != dict(version=version, windows=win, macos=mac):
        raise ValueError("update feed disagrees with the release")
    # Verify with the same pinned Ed25519 public key as installed clients.
    key = "945938fddf84d0ae4f087e4c33f0a821a109cd504640e352f64a34186389836c"
    with TemporaryDirectory() as folder:
        pub, body, sig = (Path(folder) / name for name in ("public.der", "body", "signature"))
        pub.write_bytes(bytes.fromhex("302a300506032b6570032100" + key))
        body.write_bytes(f"CPA Client update v1\n{version}\n{win}\n{mac}\n".encode("ascii"))
        sig.write_bytes(signature)
        subprocess.run(["openssl", "pkeyutl", "-verify", "-rawin", "-pubin",
                        "-inkey", pub, "-keyform", "DER", "-in", body, "-sigfile", sig], check=True)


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
                        with urlopen(SITE + "/downloads/update.json", timeout=15) as feed:
                            verify_feed(feed.read(4097), version)
                        for name in names:
                            with urlopen(SITE + "/downloads/" + name, timeout=90) as stream:
                                if hashlib.file_digest(stream, "sha256").hexdigest() != checksum(DIST / name):
                                    raise ValueError(f"public checksum mismatch: {name}")
                        print(f"Verified {SITE} v{version} with signed update feed and both installers")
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
