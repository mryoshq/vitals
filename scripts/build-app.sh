#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Vitals.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
LAUNCH_SERVICES_DIR="$CONTENTS_DIR/Library/LaunchServices"

INSTALL_APP=0
INSTALL_SYSTEM_APPLICATIONS=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL_APP=1 ;;
    --install-applications) INSTALL_SYSTEM_APPLICATIONS=1 ;;
  esac
done

echo "Building Vitals and vitals-smc-helper (release)..."
cd "$ROOT_DIR"
# shellcheck disable=SC2086
swift build -c release ${SWIFT_BUILD_EXTRA_FLAGS:-}

# shellcheck disable=SC2086
BIN_DIR="$(swift build -c release ${SWIFT_BUILD_EXTRA_FLAGS:-} --show-bin-path)"
APP_BIN="$BIN_DIR/Vitals"
HELPER_BIN="$BIN_DIR/vitals-smc-helper"

if [ ! -x "$APP_BIN" ]; then
  echo "Error: compiled Vitals binary not found at $APP_BIN" >&2
  exit 1
fi
if [ ! -x "$HELPER_BIN" ]; then
  echo "Error: compiled vitals-smc-helper binary not found at $HELPER_BIN" >&2
  exit 1
fi

echo "Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$LAUNCH_SERVICES_DIR"

cp "$APP_BIN" "$MACOS_DIR/Vitals"
cp "$HELPER_BIN" "$LAUNCH_SERVICES_DIR/com.mryoshq.vitals.smc-helper"
chmod 755 "$MACOS_DIR/Vitals" "$LAUNCH_SERVICES_DIR/com.mryoshq.vitals.smc-helper"

# Copy SwiftPM module resource bundles (config.plist per telemetry module)
shopt -s nullglob
for bundle in "$BIN_DIR"/Vitals_*.bundle; do
  cp -R "$bundle" "$RESOURCES_DIR/"
done
shopt -u nullglob

# Copy device images, menu bar icon, and localization bundles
if [ -d "$ROOT_DIR/Vitals/Resources/Devices" ]; then
  cp "$ROOT_DIR/Vitals/Resources/Devices/"*.png "$RESOURCES_DIR/" 2>/dev/null || true
fi
if [ -d "$ROOT_DIR/Vitals/Resources/en.lproj" ]; then
  cp -R "$ROOT_DIR/Vitals/Resources/en.lproj" "$RESOURCES_DIR/"
fi
if [ -d "$ROOT_DIR/Vitals/Resources/fr.lproj" ]; then
  cp -R "$ROOT_DIR/Vitals/Resources/fr.lproj" "$RESOURCES_DIR/"
fi
for icon_png in MenuBarIcon.png MenuBarIcon@2x.png; do
  if [ -f "$ROOT_DIR/Vitals/Resources/$icon_png" ]; then
    cp "$ROOT_DIR/Vitals/Resources/$icon_png" "$RESOURCES_DIR/"
  fi
done

if [ -f "$ROOT_DIR/assets/brand/Vitals.icns" ]; then
  cp "$ROOT_DIR/assets/brand/Vitals.icns" "$RESOURCES_DIR/Vitals.icns"
  ICON_PLIST="    <key>CFBundleIconFile</key>
    <string>Vitals</string>"
else
  ICON_PLIST=""
fi

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Vitals</string>
${ICON_PLIST}
    <key>CFBundleIdentifier</key>
    <string>com.mryoshq.vitals</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Vitals</string>
    <key>CFBundleDisplayName</key>
    <string>Vitals</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VITALS_VERSION:-1.2.0}</string>
    <key>CFBundleVersion</key>
    <string>${VITALS_BUILD:-3}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>© 2026 Vitals (MIT License)</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

if command -v codesign >/dev/null 2>&1; then
  if [ -n "${VITALS_SIGN_IDENTITY:-}" ]; then
    SIGN_ID="$VITALS_SIGN_IDENTITY"
  elif security find-identity -v -p codesigning 2>/dev/null | grep -Fq '"Vitals Local Signing"'; then
    SIGN_ID="Vitals Local Signing"
  elif security find-identity -v -p codesigning 2>/dev/null | grep -Fq '"Klean Local Signing"'; then
    SIGN_ID="Klean Local Signing"
  else
    SIGN_ID="-"
  fi
  echo "Applying code signature (${SIGN_ID})..."
  codesign --force --sign "$SIGN_ID" -i "com.mryoshq.vitals.smc-helper" "$LAUNCH_SERVICES_DIR/com.mryoshq.vitals.smc-helper"
  codesign --force --deep --sign "$SIGN_ID" -i "com.mryoshq.vitals" "$APP_BUNDLE"
fi

echo "Built bundle: $APP_BUNDLE"

if [ "$INSTALL_APP" -eq 1 ]; then
  DEST="$HOME/Applications/Vitals.app"
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  cp -R "$APP_BUNDLE" "$DEST"
  echo "Installed to: $DEST"
fi

if [ "$INSTALL_SYSTEM_APPLICATIONS" -eq 1 ]; then
  DEST="/Applications/Vitals.app"
  osascript -e 'tell application "Vitals" to quit' >/dev/null 2>&1 || true
  sleep 0.6
  rm -rf "$DEST"
  cp -R "$APP_BUNDLE" "$DEST"
  xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
  rm -rf "$APP_BUNDLE"
  touch "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true
  echo "Installed to: $DEST (cleaned build duplicate from dist/)"
fi
