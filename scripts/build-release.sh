#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-1.4.2}"
BUILD_NUMBER="${2:-9}"
ARCH="$(uname -m)"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/build"
APP_BUNDLE="$DIST_DIR/CenterNoti.app"
ZIP_PATH="$DIST_DIR/CenterNoti-v${VERSION}-macOS-${ARCH}.zip"
DMG_STAGING="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/CenterNoti-v${VERSION}-macOS-${ARCH}.dmg"

cd "$ROOT_DIR"
swift test
swift build -c release

rm -rf "$APP_BUNDLE" "$ZIP_PATH" "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$ROOT_DIR/.build/release/CenterNoti" "$APP_BUNDLE/Contents/MacOS/CenterNoti"
chmod +x "$APP_BUNDLE/Contents/MacOS/CenterNoti"

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleExecutable</key>
    <string>CenterNoti</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.centernoti.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>CenterNoti</string>
    <key>CFBundleDisplayName</key>
    <string>CenterNoti</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

# 1) Package ZIP (for CLI/one-liner installs)
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# 2) Package DMG (drag-to-Applications macOS standard installer)
mkdir -p "$DMG_STAGING"
ditto "$APP_BUNDLE" "$DMG_STAGING/CenterNoti.app"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "CenterNoti v${VERSION}" \
  -srcfolder "$DMG_STAGING" \
  -ov -format UDZO \
  "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGING"

echo "Built:    $APP_BUNDLE"
echo "ZIP:      $ZIP_PATH"
echo "DMG:      $DMG_PATH"
