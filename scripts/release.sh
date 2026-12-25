#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-1.2.0}"
ARCH="$(uname -m)"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Vitals"
SLUG="vitals"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
RELEASE_DIR="$ROOT_DIR/dist/release"

# Public release builds default to ad-hoc signing so third-party Macs do not reject an unknown local cert.
VITALS_VERSION="$VERSION" VITALS_SIGN_IDENTITY="${VITALS_RELEASE_SIGN_IDENTITY:--}" "$ROOT_DIR/scripts/build-app.sh"

rm -rf "$RELEASE_DIR"
mkdir -p "$RELEASE_DIR"

ZIP_NAME="${APP_NAME}-${VERSION}-${ARCH}.zip"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
ZIP_PATH="$RELEASE_DIR/$ZIP_NAME"
DMG_PATH="$RELEASE_DIR/$DMG_NAME"

echo "Creating $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "Creating $DMG_NAME..."
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
cp -R "$APP_BUNDLE" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

echo "Computing SHA-256 checksums..."
(
  cd "$RELEASE_DIR"
  shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt
)
DMG_SHA="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"

cat > "$RELEASE_DIR/${SLUG}.rb" << EOF
cask "${SLUG}" do
  version "${VERSION}"
  sha256 "${DMG_SHA}"

  url "https://github.com/mryoshq/${SLUG}/releases/download/v#{version}/${APP_NAME}-#{version}-${ARCH}.dmg"
  name "${APP_NAME}"
  desc "Menu bar hardware telemetry monitor with active SMC fan control and curves"
  homepage "https://github.com/mryoshq/${SLUG}"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "${APP_NAME}.app"

  zap trash: [
    "~/Library/Application Support/Vitals",
    "~/Library/Preferences/com.mryoshq.vitals.plist",
  ]

  caveats <<~EOS
    Vitals is open-source and ad-hoc signed (not notarized with an Apple Developer ID).
    If macOS Gatekeeper blocks first launch, clear the quarantine attribute once:
      xattr -dr com.apple.quarantine /Applications/Vitals.app

    Passive CPU, GPU, RAM, temperature, and fan RPM monitoring needs zero special permissions.
    Active fan speed and sensor-based fan curve control installs a local SMC helper on demand.
  EOS
end
EOF

echo "Release artifacts ready in $RELEASE_DIR:"
ls -lh "$RELEASE_DIR"
