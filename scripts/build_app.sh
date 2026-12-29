#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BakerCalc"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

bump_mode="none"
explicit_version=""
create_dmg=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bump)
      if [[ $# -lt 2 ]]; then
        echo "Error: --bump requires an argument (build|patch|minor|major)." >&2
        exit 1
      fi
      bump_mode="$2"
      shift 2
      ;;
    --version)
      if [[ $# -lt 2 ]]; then
        echo "Error: --version requires an argument (X.Y[.Z][-pre])." >&2
        exit 1
      fi
      bump_mode="set"
      explicit_version="$2"
      shift 2
      ;;
    --no-bump)
      bump_mode="none"
      shift
      ;;
    --dmg)
      create_dmg=1
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Usage: scripts/build_app.sh [options]

Options:
  --bump <build|patch|minor|major>  Bump AppVersion.swift before building
  --version <X.Y[.Z][-pre]>         Set explicit marketing version and increment build
  --no-bump                         Build without changing version (default)
  --dmg                             Also package build/BakerCalc-v<version>-macOS-<arch>.dmg
EOF
      exit 0
      ;;
    *)
      echo "Error: unknown option '$1'." >&2
      exit 1
      ;;
  esac
done

cd "$ROOT_DIR"

case "$bump_mode" in
  none)
    ;;
  set)
    "$ROOT_DIR/scripts/bump-version.sh" set "$explicit_version"
    ;;
  build|patch|minor|major)
    "$ROOT_DIR/scripts/bump-version.sh" "$bump_mode"
    ;;
  *)
    echo "Error: invalid --bump mode '$bump_mode' (expected build|patch|minor|major)." >&2
    exit 1
    ;;
esac

APP_VERSION="$("$ROOT_DIR/scripts/bump-version.sh" version)"
APP_BUILD="$("$ROOT_DIR/scripts/bump-version.sh" build-number)"
ARCH="$(uname -m)"

echo "1/4 Building release binary (BakerCalc ${APP_VERSION} build ${APP_BUILD}, ${ARCH})..."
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

echo "4/4 Signing app bundle..."
# Set CODESIGN_IDENTITY (e.g. "Apple Development: ..." or "Developer ID Application: ...")
# to keep a stable Keychain ACL and enforce signing team continuity during self-updates.
codesign --force --deep --sign "${CODESIGN_IDENTITY:--}" "$APP_BUNDLE"

echo "Done! Built: $APP_BUNDLE (${APP_VERSION} build ${APP_BUILD})"

if [[ "$create_dmg" -eq 1 ]]; then
  dmg_path="$BUILD_DIR/${APP_NAME}-v${APP_VERSION}-macOS-${ARCH}.dmg"
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "$tmp_dir"' EXIT
  dmg_staging="$tmp_dir/dmg-root"
  mkdir -p "$dmg_staging"
  cp -R "$APP_BUNDLE" "$dmg_staging/${APP_NAME}.app"
  ln -s /Applications "$dmg_staging/Applications"
  rm -f "$dmg_path"
  hdiutil create \
    -volname "${APP_NAME} ${APP_VERSION}" \
    -srcfolder "$dmg_staging" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$dmg_path" >/dev/null
  if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    codesign --force --sign "$CODESIGN_IDENTITY" "$dmg_path"
  fi
  echo "Packaged DMG: $dmg_path"
  shasum -a 256 "$dmg_path"
fi
