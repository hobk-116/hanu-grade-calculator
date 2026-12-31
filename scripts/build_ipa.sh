#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/GradeCalculatorIOS.xcodeproj"
SCHEME_NAME="GradeCalculatorIOS"
DERIVED_DIR="$ROOT_DIR/build/DerivedDataIOS"
STAGE_DIR="$ROOT_DIR/build/ipa_stage"

cd "$ROOT_DIR"
rm -rf "$STAGE_DIR"

xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME_NAME" \
    -configuration Release \
    -sdk iphoneos \
    -destination "generic/platform=iOS" \
    -derivedDataPath "$DERIVED_DIR" \
    -skipPackagePluginValidation \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    build

APP_PATH="$DERIVED_DIR/Build/Products/Release-iphoneos/HANU Student Dashboard.app"
if [[ ! -d "$APP_PATH" ]]; then
    echo "Không tìm thấy gói ứng dụng iOS tại $APP_PATH" >&2
    exit 1
fi

RELEASE_VERSION="$(plutil -extract AppReleaseVersion raw "$APP_PATH/Info.plist" 2>/dev/null || plutil -extract CFBundleShortVersionString raw "$APP_PATH/Info.plist" 2>/dev/null || echo "0.3.0")"
OUTPUT_IPA="$ROOT_DIR/build/HANUStudentDashboard-${RELEASE_VERSION}-unsigned.ipa"
rm -f "$OUTPUT_IPA"

mkdir -p "$STAGE_DIR/Payload"
cp -R "$APP_PATH" "$STAGE_DIR/Payload/"
find "$STAGE_DIR" -name '.DS_Store' -delete

(
    cd "$STAGE_DIR"
    /usr/bin/zip -qry -X "$OUTPUT_IPA" Payload
)

rm -rf "$STAGE_DIR"
echo "Đã xuất tệp IPA chưa ký tại: $OUTPUT_IPA"
