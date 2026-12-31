#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="HANU Student Dashboard"
DISPLAY_NAME="HANU Student Dashboard"
EXECUTABLE_NAME="HANUStudentDashboard"
DEFAULT_VERSION="0.3.0"
VERSION="${VERSION:-$DEFAULT_VERSION}"
if [[ -z "${RELEASE_VERSION:-}" ]]; then
    RELEASE_VERSION="$VERSION"
fi
BUILD_NUMBER="${BUILD_NUMBER:-18}"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"
OUTPUT_ZIP="$ROOT_DIR/build/HANUStudentDashboard-${RELEASE_VERSION}-macOS.zip"
ICON_SOURCE="$ROOT_DIR/Resources/AppIcon.icon"

cd "$ROOT_DIR"
MACOS_SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
swift build --build-system swiftbuild -c release \
    -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$MACOS_SDK_VERSION" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks

BIN_DIR="$(swift build --build-system swiftbuild -c release --show-bin-path)"
BIN_PATH="${BIN_DIR}/${EXECUTABLE_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Không tìm thấy binary tại $BIN_PATH" >&2
    exit 1
fi

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS" "$BUNDLE_DIR/Contents/Frameworks" "$BUNDLE_DIR/Contents/Resources/vi.lproj" "$BUNDLE_DIR/Contents/Resources/en.lproj"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$BUNDLE_DIR/Contents/MacOS/$EXECUTABLE_NAME"

while IFS= read -r fw; do
    rm -rf "$BUNDLE_DIR/Contents/Frameworks/$(basename "$fw")"
    cp -R "$fw" "$BUNDLE_DIR/Contents/Frameworks/"
done < <(find "$BIN_DIR" -maxdepth 3 -name "*.framework" -print)

while IFS= read -r bnd; do
    rm -rf "$BUNDLE_DIR/Contents/Resources/$(basename "$bnd")"
    cp -R "$bnd" "$BUNDLE_DIR/Contents/Resources/"
done < <(find "$BIN_DIR" -maxdepth 3 -name "*.bundle" -print)

ICON_KEYS=""
if [[ -d "$ICON_SOURCE" ]]; then
    PARTIAL_PLIST="$(mktemp -t gradecalc-icon).plist"
    xcrun actool "$ICON_SOURCE" \
        --compile "$BUNDLE_DIR/Contents/Resources" \
        --platform macosx \
        --minimum-deployment-target 14.0 \
        --app-icon AppIcon \
        --output-partial-info-plist "$PARTIAL_PLIST" > /dev/null
    rm -f "$PARTIAL_PLIST"
    ICON_KEYS=$'    <key>CFBundleIconFile</key>\n    <string>AppIcon</string>\n    <key>CFBundleIconName</key>\n    <string>AppIcon</string>'
fi

cat > "$BUNDLE_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>vi</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>vi</string>
        <string>en</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.hanustudentdashboard</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>AppReleaseVersion</key>
    <string>${RELEASE_VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
${ICON_KEYS}
</dict>
</plist>
EOF

SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(security find-identity -p codesigning 2>/dev/null | awk -F'"' '/"(HANUStudentDashboard|GradeCalculator) Local[[:space:]]*"/ { print $2; exit }')"
fi

if [[ -n "$SIGN_IDENTITY" ]]; then
    while IFS= read -r fw; do
        codesign --force --sign "$SIGN_IDENTITY" "$fw"
    done < <(find "$BUNDLE_DIR/Contents/Frameworks" -maxdepth 1 -name "*.framework" -print)
    codesign --force --deep --sign "$SIGN_IDENTITY" "$BUNDLE_DIR"
    echo "Đã ký ứng dụng bằng chứng chỉ: $SIGN_IDENTITY"
fi

rm -f "$OUTPUT_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE_DIR" "$OUTPUT_ZIP"

echo "Đã đóng gói ứng dụng tại: $BUNDLE_DIR"
echo "Đã nén gói macOS tại: $OUTPUT_ZIP"
