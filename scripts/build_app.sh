#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BakerCalc"
APP_VERSION="0.6.0"
APP_BUILD="1"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "1/4 Building release binary..."
cd "$ROOT_DIR"
CLANG_MODULE_CACHE_PATH=/tmp/bakercalc-clang-cache \
swift build -c release \
  --disable-sandbox \
  --cache-path /tmp/bakercalc-swiftpm-cache \
  --config-path /tmp/bakercalc-swiftpm-config \
  --security-path /tmp/bakercalc-swiftpm-security

BIN_PATH="$(CLANG_MODULE_CACHE_PATH=/tmp/bakercalc-clang-cache swift build -c release --show-bin-path --disable-sandbox --cache-path /tmp/bakercalc-swiftpm-cache --config-path /tmp/bakercalc-swiftpm-config --security-path /tmp/bakercalc-swiftpm-security)/$APP_NAME"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "2/4 Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
if [[ -d "$ROOT_DIR/resources/prompts" ]]; then
  cp -R "$ROOT_DIR/resources/prompts" "$RESOURCES_DIR/prompts"
fi

echo "3/4 Generating app icon..."
CLANG_MODULE_CACHE_PATH=/tmp/bakercalc-clang-cache swift "$ROOT_DIR/scripts/generate_icon.swift" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>BakerCalc</string>
    <key>CFBundleExecutable</key>
    <string>BakerCalc</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.bakercalc.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>BakerCalc</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "4/4 Ad-hoc signing app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Done! Built: $APP_BUNDLE"
