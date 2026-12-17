"""Choose the tag version and stamp an isolated CI checkout, never the source branch."""
import json
import os
from pathlib import Path
import plistlib
import re
import sys


def version_for(ref, preview=""):
    if ref.startswith("refs/tags/"):
        tag = ref.removeprefix("refs/tags/")
    else:
        tag = "v" + (preview or json.loads(Path("package.json").read_text())["version"])
    if not re.fullmatch(r"v(0|[1-9][0-9]{0,4})(?:\.(0|[1-9][0-9]{0,4})){2}", tag):
        raise ValueError("Expected a stable vX.Y.Z tag")
    if any(int(part) > 65535 for part in tag[1:].split(".")):
        raise ValueError("NSIS version component exceeds 65535")
    return tag[1:]


def stamp(version, build):
    # Work on bytes to retain the exact line endings of pinned Windows build inputs.
    patterns = {
        "package.json": rb'^  "version": "([0-9.]+)",\r?$',
        "src-tauri/tauri.conf.json": rb'^  "version": "([0-9.]+)",\r?$',
        "src-tauri/Cargo.toml": rb'^version = "([0-9.]+)"\r?$',
        "Cargo.lock": rb'^name = "cpa-cloud-employee-config"\r?\nversion = "([0-9.]+)"\r?$',
    }
    for name, pattern in patterns.items():
        path = Path(name)
        data = path.read_bytes()
        match, = re.finditer(pattern, data, re.M)
        path.write_bytes(data[:match.start(1)] + version.encode() + data[match.end(1):])
    plist = Path("macos/Info.plist")
    info = plistlib.loads(plist.read_bytes())
    info["CFBundleShortVersionString"] = version
    info["CFBundleVersion"] = str(22 + int(build))
    plist.write_bytes(plistlib.dumps(info, sort_keys=False))


if __name__ == "__main__":
    if sys.argv[1:] == ["select"]:
        version = version_for(os.environ["GITHUB_REF"], os.getenv("PREVIEW_VERSION"))
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            print(f"version={version}", file=output)
        print(f"CPA v{version}")
    elif sys.argv[1:] == ["stamp"]:
        stamp(version_for("", os.environ["CPA_VERSION"]), os.environ["GITHUB_RUN_NUMBER"])
    else:
        sys.exit("Expected select or stamp")
