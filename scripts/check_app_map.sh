#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_MAP="$ROOT_DIR/APP-MAP.md"

if [[ ! -f "$APP_MAP" ]]; then
  echo "Lỗi: Không tìm thấy $APP_MAP" >&2
  exit 1
fi

python3 - "$ROOT_DIR" "$APP_MAP" <<'PY'
import os, re, sys

root_dir, app_map_path = sys.argv[1], sys.argv[2]
with open(app_map_path, "r", encoding="utf-8") as f:
    content = f.read()

pattern = re.compile(
    r'`((?:Sources|Tests|sync-worker|scripts)/[A-Za-z0-9_+./-]+|Package\.swift|GradeCalculatorIOS\.xcodeproj)`'
)
paths = sorted(set(pattern.findall(content)))

missing = []
for rel in paths:
    clean = rel.rstrip("/")
    full = os.path.join(root_dir, clean)
    if not os.path.exists(full):
        missing.append(rel)

if missing:
    print("Các đường dẫn trong APP-MAP.md không còn tồn tại:")
    for item in missing:
        print(f"  - {item}")
    sys.exit(1)

print(f"OK: Đã kiểm tra {len(paths)} đường dẫn trong APP-MAP.md, tất cả đều hợp lệ.")
PY
