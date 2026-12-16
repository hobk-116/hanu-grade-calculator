#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
python3 - "$@" <<'PY'
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import stat
import subprocess
import tempfile
import zlib

parser = argparse.ArgumentParser(description="Tạo gói cập nhật Delta cho macOS")
parser.add_argument("--old", required=True, type=Path)
parser.add_argument("--new", required=True, type=Path)
parser.add_argument("--output", type=Path)
args = parser.parse_args()
bsdiff = shutil.which("bsdiff") or next((p for p in ("/opt/homebrew/bin/bsdiff", "/usr/local/bin/bsdiff") if os.path.isfile(p) and os.access(p, os.X_OK)), None)

def app(path, temp):
    if path.is_dir() and path.suffix == ".app":
        return path.resolve()
    if path.is_file() and path.suffix == ".zip":
        temp.mkdir()
        subprocess.run(["/usr/bin/ditto", "-xk", str(path.resolve()), str(temp)], check=True)
        bundles = sorted(p for p in temp.rglob("*.app") if p.is_dir())
        if len(bundles) != 1:
            raise ValueError(f"Cần đúng một ứng dụng trong {path}")
        return bundles[0]
    raise ValueError(f"Không tìm thấy ứng dụng hoặc tệp ZIP hợp lệ: {path}")

def info(bundle):
    with (bundle / "Contents/Info.plist").open("rb") as f:
        data = plistlib.load(f)
    version = str(data.get("AppReleaseVersion") or data["CFBundleShortVersionString"])
    return version, int(data["CFBundleVersion"])

def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

with tempfile.TemporaryDirectory() as tmp:
    temp = Path(tmp)
    old, new = app(args.old, temp / "old"), app(args.new, temp / "new")
    from_version, from_build = info(old)
    to_version, to_build = info(new)
    stage = temp / "stage"
    stage.mkdir()
    entries = []
    for target in sorted(new.rglob("*")):
        if target.is_symlink() or not target.is_file() or target.name == ".DS_Store":
            continue
        relative = target.relative_to(new).as_posix()
        source = old / relative
        entry = {"relativePath": relative, "targetSHA256": digest(target), "permissions": stat.S_IMODE(target.stat().st_mode)}
        if source.is_file() and not source.is_symlink():
            source_hash = digest(source)
            if source_hash == entry["targetSHA256"]:
                entry.update(op="copy", sourceSHA256=source_hash)
            elif bsdiff and target.stat().st_size >= 16384:
                patch = stage / "payload" / (relative + ".bsdiff")
                patch.parent.mkdir(parents=True, exist_ok=True)
                subprocess.run([bsdiff, str(source), str(target), str(patch)], check=True)
                compressor = zlib.compressobj(wbits=-15)
                compressed_size = 0
                with target.open("rb") as f:
                    for chunk in iter(lambda: f.read(1024 * 1024), b""):
                        compressed_size += len(compressor.compress(chunk))
                compressed_size += len(compressor.flush())
                if patch.stat().st_size < compressed_size:
                    entry.update(op="bspatch", patchPath=patch.relative_to(stage).as_posix(), sourceSHA256=source_hash)
                else:
                    patch.unlink()
        if "op" not in entry:
            payload = stage / "payload" / relative
            payload.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(target, payload)
            entry.update(op="replace", payloadPath=payload.relative_to(stage).as_posix())
        entries.append(entry)
    manifest = {"formatVersion": 1, "fromVersion": from_version, "fromBuild": from_build, "toVersion": to_version, "toBuild": to_build, "appBundleName": new.name, "entries": entries}
    (stage / "delta-manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    output = (args.output or Path(f"build/HANUStudentDashboard-{from_version}-to-{to_version}-macOS.delta.zip")).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", str(stage), str(output)], check=True)
    print(f"Gói Delta: {output}\nDung lượng: {output.stat().st_size} byte")
    if args.new.is_file():
        print(f"Gói đầy đủ: {args.new.stat().st_size} byte")
    print("Số tệp: " + ", ".join(f"{op}: {sum(e['op'] == op for e in entries)}" for op in ("copy", "bspatch", "replace")))
PY
