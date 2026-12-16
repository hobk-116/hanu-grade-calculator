#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
python3 - "$@" <<'PY'
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import re
from urllib.parse import quote
import zipfile

parser = argparse.ArgumentParser(description="Tạo tệp mô tả bản phát hành")
parser.add_argument("--build-dir", type=Path, default=Path("build"))
parser.add_argument("--output", type=Path, default=Path("build/update-manifest.json"))
args = parser.parse_args()
with (args.build_dir / "HANU Student Dashboard.app/Contents/Info.plist").open("rb") as f:
    info = plistlib.load(f)
version = str(info.get("AppReleaseVersion") or info["CFBundleShortVersionString"])
build = int(info["CFBundleVersion"])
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
manifest = {
    "schemaVersion": 1, "version": version, "build": build,
    "publishedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "releasePageURL": f"{base}/tag/v{quote(version, safe='')}", "notes": match.group(1).strip(),
    "macOS": {"fullArchive": artifact(args.build_dir / f"HANUStudentDashboard-{version}-macOS.zip"), "deltas": deltas},
    "iOS": {"ipa": artifact(args.build_dir / f"HANUStudentDashboard-{version}-unsigned.ipa")},
}
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"Đã tạo tệp mô tả bản phát hành: {args.output}")
PY
