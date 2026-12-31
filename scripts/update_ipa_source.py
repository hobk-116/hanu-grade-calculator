#!/usr/bin/env python3
"""Cập nhật tệp nguồn IPA dùng chung chuẩn AltStore v2 / Feather / LCSign / ESign / Scarlet."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import re
import tempfile
from urllib.parse import quote
import zipfile

RAW_BASE = "https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main"
RELEASES_BASE = "https://github.com/hobk-116/hanu-grade-calculator/releases"
WEBSITE_URL = "https://github.com/hobk-116/hanu-grade-calculator"
ICON_URL = f"{RAW_BASE}/Resources/source-icon.png"
DEVELOPER_NAME = "hobk-116"
TINT_COLOR = "#007AFF"
DEFAULT_MAX_VERSIONS = 10

SEMVER_PATTERN = re.compile(
    r"^([0-9]+)\.([0-9]+)\.([0-9]+)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$"
)

APP_METADATA: dict[str, dict[str, object]] = {
    "com.local.hanustudentdashboard": {
        "name": "HANU Student Dashboard",
        "subtitle": "Lịch học, điểm danh, deadline và tính GPA cho sinh viên HANU",
        "localizedDescription": (
            "Ứng dụng quản lý học tập toàn diện cho sinh viên HANU: bảng điều khiển "
            "lịch học, điểm danh độc lập với điểm số, hạn nộp bài tập có checklist, "
            "lịch thi, sổ tay môn học, tính điểm quy đổi GPA hệ 4/hệ 10, chế độ "
            "Gamify EXP và đồng bộ đám mây mã hóa đầu cuối (E2EE)."
        ),
        "category": "education",
        "priority": 0,
    },
    "com.local.gradecalculator.ios": {
        "name": "Tính điểm (HANU Grade Calculator)",
        "subtitle": "Tính điểm, quy đổi GPA và quản lý học kỳ HANU (phiên bản 0.2.x)",
        "localizedDescription": (
            "Phiên bản 0.2.x cũ của ứng dụng tính điểm và quy đổi GPA hệ 4/hệ 10 cho "
            "sinh viên HANU. Các bản từ 0.3.0 trở đi đổi sang HANU Student Dashboard "
            "với định danh gói mới."
        ),
        "category": "education",
        "priority": 1,
    },
}

SOURCE_METADATA: dict[str, dict[str, object]] = {
    "stable": {
        "name": "HANU Student Dashboard",
        "identifier": "com.local.hanustudentdashboard.source",
        "subtitle": "Nguồn cài đặt và cập nhật chính thức của HANU Student Dashboard",
        "description": (
            "Nguồn IPA chính thức (chỉ chứa bản ổn định), tương thích AltStore, "
            "SideStore, Feather, LCSign (sign.lc), ESign, KSign, GBox, Scarlet và LiveContainer."
        ),
        "iconURL": ICON_URL,
        "website": WEBSITE_URL,
        "tintColor": TINT_COLOR,
        "META": {
            "repoName": "HANU Student Dashboard",
            "repoIcon": ICON_URL,
        },
    },
    "beta": {
        "name": "HANU Student Dashboard (Beta)",
        "identifier": "com.local.hanustudentdashboard.source.beta",
        "subtitle": "Nguồn kênh thử nghiệm (Beta) và bản ổn định của HANU Student Dashboard",
        "description": (
            "Nguồn IPA kênh thử nghiệm (bao gồm cả bản Beta và bản ổn định mới), "
            "tương thích AltStore, SideStore, Feather, LCSign (sign.lc), ESign, KSign, "
            "GBox, Scarlet và LiveContainer."
        ),
        "iconURL": ICON_URL,
        "website": WEBSITE_URL,
        "tintColor": TINT_COLOR,
        "META": {
            "repoName": "HANU Student Dashboard (Beta)",
            "repoIcon": ICON_URL,
        },
    },
}


def parse_semver(raw: str) -> tuple[int, int, int, list[str]]:
    match = SEMVER_PATTERN.fullmatch(raw.strip())
    if not match:
        raise ValueError(f"Phiên bản không hợp lệ: {raw}")
    major, minor, patch = int(match.group(1)), int(match.group(2)), int(match.group(3))
    prerelease = match.group(4).split(".") if match.group(4) else []
    return major, minor, patch, prerelease


def entry_release_version(entry: dict[str, object]) -> str:
    return str(entry.get("marketingVersion") or entry.get("version") or "").strip()


class _SemverEntry:
    __slots__ = ("entry", "major", "minor", "patch", "prerelease", "build_num")

    def __init__(self, entry: dict[str, object]) -> None:
        self.entry = entry
        major, minor, patch, prerelease = parse_semver(entry_release_version(entry) or "0.0.0")
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
        build_raw = entry.get("buildVersion")
        try:
            self.build_num = int(str(build_raw)) if build_raw is not None else -1
        except ValueError:
            self.build_num = -1

    def __lt__(self, other: _SemverEntry) -> bool:
        if (self.major, self.minor, self.patch) != (other.major, other.minor, other.patch):
            return (self.major, self.minor, self.patch) < (other.major, other.minor, other.patch)
        self_pre = bool(self.prerelease)
        other_pre = bool(other.prerelease)
        if self_pre != other_pre:
            return self_pre
        for left, right in zip(self.prerelease, other.prerelease):
            if left == right:
                continue
            left_num = left.isdigit()
            right_num = right.isdigit()
            if left_num and right_num:
                if int(left) != int(right):
                    return int(left) < int(right)
                return left < right
            if left_num != right_num:
                return left_num
            return left < right
        if len(self.prerelease) != len(other.prerelease):
            return len(self.prerelease) < len(other.prerelease)
        return self.build_num < other.build_num


def read_ipa_metadata(ipa_path: Path) -> dict[str, object]:
    if not ipa_path.is_file():
        raise FileNotFoundError(f"Không tìm thấy tệp IPA: {ipa_path}")
    try:
        with zipfile.ZipFile(ipa_path) as archive:
            plist_candidates = [
                name
                for name in archive.namelist()
                if name.startswith("Payload/")
                and name.endswith(".app/Info.plist")
                and name.count("/") == 2
            ]
            if not plist_candidates:
                raise ValueError(f"Không tìm thấy Info.plist hợp lệ trong {ipa_path}")
            info = plistlib.loads(archive.read(plist_candidates[0]))
    except zipfile.BadZipFile as exc:
        raise ValueError(f"Tệp IPA không phải định dạng ZIP hợp lệ: {ipa_path}") from exc

    bundle_id = str(info.get("CFBundleIdentifier") or "").strip()
    if not bundle_id:
        raise ValueError(f"Thiếu CFBundleIdentifier trong {ipa_path}")

    short_version = str(info.get("CFBundleShortVersionString") or "").strip()
    release_version = str(info.get("AppReleaseVersion") or short_version).strip()
    build_version = str(info.get("CFBundleVersion") or "").strip()
    if not short_version or not release_version or not build_version:
        raise ValueError(f"Thiếu phiên bản hoặc số build trong {ipa_path}")

    display_name = str(info.get("CFBundleDisplayName") or info.get("CFBundleName") or bundle_id).strip()
    min_os = str(info.get("MinimumOSVersion") or "17.0").strip()
    privacy = {
        str(k): str(v)
        for k, v in sorted(info.items())
        if isinstance(k, str) and k.endswith("UsageDescription") and isinstance(v, str) and v.strip()
    }
    return {
        "bundle_id": bundle_id,
        "short_version": short_version,
        "release_version": release_version,
        "build_version": build_version,
        "min_os_version": min_os,
        "display_name": display_name,
        "privacy": privacy,
    }


def extract_changelog_notes(changelog_path: Path, version: str) -> str:
    if not changelog_path.is_file():
        raise FileNotFoundError(f"Không tìm thấy tệp changelog: {changelog_path}")
    changelog = changelog_path.read_text(encoding="utf-8")
    match = re.search(
        rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## |\Z)",
        changelog,
        re.MULTILINE | re.DOTALL,
    )
    if not match:
        raise ValueError(f"Không tìm thấy phiên bản {version} trong {changelog_path}")

    lines: list[str] = []
    for raw_line in match.group(1).strip().splitlines():
        stripped = raw_line.strip()
        if not stripped:
            if lines and lines[-1] != "":
                lines.append("")
            continue
        if stripped.startswith("### "):
            heading = stripped[4:].strip()
            if heading:
                lines.append(f"{heading}:")
        else:
            lines.append(stripped)
    while lines and lines[-1] == "":
        lines.pop()
    return "\n".join(lines)


def build_app_shell(bundle_id: str, fallback_name: str, privacy: dict[str, str]) -> dict[str, object]:
    meta = APP_METADATA.get(bundle_id)
    if meta:
        name = str(meta["name"])
        subtitle = str(meta["subtitle"])
        localized_desc = str(meta["localizedDescription"])
        category = str(meta["category"])
    else:
        name = fallback_name
        subtitle = fallback_name
        localized_desc = fallback_name
        category = "education"

    return {
        "name": name,
        "bundleIdentifier": bundle_id,
        "developerName": DEVELOPER_NAME,
        "subtitle": subtitle,
        "localizedDescription": localized_desc,
        "iconURL": ICON_URL,
        "tintColor": TINT_COLOR,
        "category": category,
        "screenshots": [],
        "appPermissions": {
            "entitlements": [],
            "privacy": privacy,
        },
        "versions": [],
    }


def atomic_write_json(path: Path, payload: dict[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent))
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink()
        raise


def update_source_file(
    source_path: Path,
    source_kind: str,
    bundle_id: str,
    fallback_name: str,
    privacy: dict[str, str],
    version_entry: dict[str, object],
    max_versions: int,
) -> None:
    if source_path.is_file():
        try:
            source_data = json.loads(source_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            raise ValueError(f"Tệp nguồn JSON bị hỏng: {source_path}") from exc
        if not isinstance(source_data, dict):
            raise ValueError(f"Cấu trúc tệp nguồn không hợp lệ: {source_path}")
    else:
        source_data = {}

    meta = SOURCE_METADATA[source_kind]
    for key, value in meta.items():
        source_data[key] = value
    if not isinstance(source_data.get("news"), list):
        source_data["news"] = []

    existing_apps = source_data.get("apps")
    apps: list[dict[str, object]] = list(existing_apps) if isinstance(existing_apps, list) else []

    target_app = None
    for app in apps:
        if isinstance(app, dict) and app.get("bundleIdentifier") == bundle_id:
            target_app = app
            break

    shell = build_app_shell(bundle_id, fallback_name, privacy)
    if target_app is None:
        target_app = shell
        apps.append(target_app)
    else:
        for key in (
            "name",
            "developerName",
            "subtitle",
            "localizedDescription",
            "iconURL",
            "tintColor",
            "category",
            "appPermissions",
        ):
            target_app[key] = shell[key]
        if not isinstance(target_app.get("screenshots"), list):
            target_app["screenshots"] = []

    target_release = entry_release_version(version_entry)
    target_short_and_build = (str(version_entry.get("version") or ""), str(version_entry.get("buildVersion") or ""))
    existing_versions = target_app.get("versions")
    versions: list[dict[str, object]] = []
    if isinstance(existing_versions, list):
        for v in existing_versions:
            if not isinstance(v, dict):
                continue
            same_release = entry_release_version(v) == target_release
            same_build = (
                str(v.get("version") or ""),
                str(v.get("buildVersion") or ""),
            ) == target_short_and_build
            if same_release or same_build:
                continue
            versions.append(v)

    versions.append(version_entry)
    versions.sort(key=_SemverEntry, reverse=True)
    versions = versions[:max_versions]
    target_app["versions"] = versions

    latest = versions[0]
    target_app["version"] = latest["version"]
    target_app["versionDate"] = latest["date"]
    target_app["versionDescription"] = latest["localizedDescription"]
    target_app["downloadURL"] = latest["downloadURL"]
    target_app["size"] = latest["size"]
    target_app["beta"] = "-" in entry_release_version(latest)

    def app_sort_key(item: dict[str, object]) -> tuple[int, str]:
        bid = str(item.get("bundleIdentifier") or "")
        info = APP_METADATA.get(bid)
        priority = int(info["priority"]) if info else 99
        return (priority, bid)

    apps.sort(key=app_sort_key)
    source_data["apps"] = apps
    if apps:
        source_data["featuredApps"] = [str(apps[0]["bundleIdentifier"])]

    atomic_write_json(source_path, source_data)


def main() -> None:
    parser = argparse.ArgumentParser(description="Cập nhật tệp nguồn IPA dùng chung")
    parser.add_argument("--ipa", type=Path, required=True, help="Đường dẫn tệp .ipa")
    parser.add_argument("--changelog", type=Path, default=Path("CHANGELOG.md"), help="Đường dẫn CHANGELOG.md")
    parser.add_argument("--stable-output", type=Path, default=Path("source.json"), help="Tệp nguồn Stable")
    parser.add_argument("--beta-output", type=Path, default=Path("source-beta.json"), help="Tệp nguồn Beta")
    parser.add_argument(
        "--channel",
        choices=("auto", "stable", "beta"),
        default="auto",
        help="Kênh cập nhật (auto: bản ổn định vào cả 2 nguồn, prerelease chỉ vào nguồn beta)",
    )
    parser.add_argument("--version", type=str, default=None, help="Ghi đè chuỗi phiên bản phát hành")
    parser.add_argument("--published-at", type=str, default=None, help="Ghi đè thời điểm phát hành ISO 8601 UTC")
    parser.add_argument("--download-url", type=str, default=None, help="Ghi đè URL tải tệp .ipa")
    parser.add_argument("--size", type=int, default=None, help="Ghi đè dung lượng tệp .ipa (bytes)")
    parser.add_argument("--max-versions", type=int, default=DEFAULT_MAX_VERSIONS, help="Số phiên bản tối đa giữ lại")
    args = parser.parse_args()

    if args.max_versions < 1:
        raise ValueError("--max-versions phải lớn hơn hoặc bằng 1")

    ipa_meta = read_ipa_metadata(args.ipa)
    short_version = str(ipa_meta["short_version"])
    release_version = (args.version or str(ipa_meta["release_version"])).strip()
    build_version = str(ipa_meta["build_version"])
    parse_semver(release_version)

    notes = extract_changelog_notes(args.changelog, release_version)
    if release_version != short_version:
        formatted_notes = f"Phiên bản {release_version} (Build {build_version})\n\n{notes}"
    else:
        formatted_notes = notes

    published_at = args.published_at or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    download_url = args.download_url or f"{RELEASES_BASE}/download/v{quote(release_version, safe='')}/{quote(args.ipa.name)}"
    size = args.size if args.size is not None else args.ipa.stat().st_size

    version_entry: dict[str, object] = {
        "version": short_version,
        "buildVersion": build_version,
        "marketingVersion": release_version,
        "date": published_at,
        "localizedDescription": formatted_notes,
        "downloadURL": download_url,
        "size": size,
        "minOSVersion": str(ipa_meta["min_os_version"]),
    }

    is_prerelease = "-" in release_version
    if args.channel == "auto":
        targets = [("beta", args.beta_output)] if is_prerelease else [
            ("stable", args.stable_output),
            ("beta", args.beta_output),
        ]
    elif args.channel == "stable":
        targets = [("stable", args.stable_output)]
    else:
        targets = [("beta", args.beta_output)]

    for kind, output_path in targets:
        update_source_file(
            source_path=output_path,
            source_kind=kind,
            bundle_id=str(ipa_meta["bundle_id"]),
            fallback_name=str(ipa_meta["display_name"]),
            privacy=dict(ipa_meta["privacy"]),  # type: ignore[arg-type]
            version_entry=dict(version_entry),
            max_versions=args.max_versions,
        )
        print(f"Đã cập nhật nguồn IPA ({kind}): {output_path} [{release_version}]")


if __name__ == "__main__":
    main()
