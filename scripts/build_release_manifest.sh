#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
python3 - "$@" <<'PY'
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from urllib.parse import quote
import zipfile

parser = argparse.ArgumentParser(description="Tạo tệp mô tả bản phát hành")
parser.add_argument("--build-dir", type=Path, default=Path("build"))
parser.add_argument("--output", type=Path, default=Path("build/update-manifest.json"))
parser.add_argument("--ipa-source-stable", type=Path, default=Path("source.json"))
parser.add_argument("--ipa-source-beta", type=Path, default=Path("source-beta.json"))
parser.add_argument("--skip-ipa-source", action="store_true")
args = parser.parse_args()
with (args.build_dir / "HANU Student Dashboard.app/Contents/Info.plist").open("rb") as f:
    info = plistlib.load(f)
version = str(info.get("AppReleaseVersion") or info["CFBundleShortVersionString"])
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?", version):
    raise ValueError(f"Phiên bản không hợp lệ: {version}")
expected_version = os.environ.get("RELEASE_VERSION")
if expected_version is not None and expected_version != version:
    raise ValueError(f"RELEASE_VERSION {expected_version} không khớp phiên bản ứng dụng {version}")
build = int(info["CFBundleVersion"])
mac_path = args.build_dir / f"HANUStudentDashboard-{version}-macOS.zip"
ios_path = args.build_dir / f"HANUStudentDashboard-{version}-unsigned.ipa"
if not mac_path.is_file() and not ios_path.is_file():
    raise ValueError(f"Không tìm thấy gói macOS hoặc iOS cho phiên bản {version}")

for package, plist_path in (
    (mac_path, "HANU Student Dashboard.app/Contents/Info.plist"),
    (ios_path, "Payload/HANU Student Dashboard.app/Info.plist"),
):
    if not package.is_file():
        continue
    with zipfile.ZipFile(package) as archive:
        packaged = plistlib.loads(archive.read(plist_path))
    packaged_version = packaged.get("AppReleaseVersion") or packaged["CFBundleShortVersionString"]
    if packaged_version != version or int(packaged["CFBundleVersion"]) != build:
        raise ValueError(f"Gói {package.name} không khớp phiên bản {version} hoặc build {build}")

base = f"https://github.com/hobk-116/hanu-grade-calculator/releases"
download = f"{base}/download/v{quote(version, safe='')}"

def artifact(path):
    if not path.is_file():
        return None
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return {"filename": path.name, "url": f"{download}/{quote(path.name)}", "size": path.stat().st_size, "sha256": h.hexdigest()}

deltas = []
for path in sorted(args.build_dir.glob(f"HANUStudentDashboard-*-to-{version}-macOS.delta.zip")):
    with zipfile.ZipFile(path) as archive:
        delta = json.loads(archive.read("delta-manifest.json"))
    if delta["toVersion"] != version or delta.get("toBuild") != build:
        raise ValueError(f"Gói Delta không khớp phiên bản hoặc build: {path}")
    deltas.append({"fromVersion": delta["fromVersion"], "fromBuild": delta.get("fromBuild"), **artifact(path)})
changelog = Path("CHANGELOG.md").read_text(encoding="utf-8")
match = re.search(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## |\Z)", changelog, re.MULTILINE | re.DOTALL)
if not match:
    raise ValueError(f"Không tìm thấy phiên bản {version} trong CHANGELOG.md")
published_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
manifest = {
    "schemaVersion": 1, "version": version, "build": build,
    "publishedAt": published_at,
    "releasePageURL": f"{base}/tag/v{quote(version, safe='')}", "notes": match.group(1).strip(),
    "macOS": {"fullArchive": artifact(mac_path), "deltas": deltas},
    "iOS": {"ipa": artifact(ios_path)},
}
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"Đã tạo tệp mô tả bản phát hành: {args.output}")
if not args.skip_ipa_source:
    if ios_path.is_file():
        subprocess.run(
            [
                sys.executable,
                str(Path("scripts/update_ipa_source.py")),
                "--ipa", str(ios_path),
                "--changelog", "CHANGELOG.md",
                "--published-at", published_at,
                "--version", version,
                "--stable-output", str(args.ipa_source_stable),
                "--beta-output", str(args.ipa_source_beta),
            ],
            check=True,
        )
    else:
        print(f"Không có gói IPA cho phiên bản {version}; giữ nguyên nguồn IPA.")
PY
