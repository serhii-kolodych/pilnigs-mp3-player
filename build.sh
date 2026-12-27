#!/bin/bash
# Builds the universal installer, portable app and downloadable ZIP in dist.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Pilnigs Mp3 Player"
INSTALLER="Pilnigs Mp3 Player Install.dmg"
PORTABLE="Pilnigs Mp3 Player Portable"
MIN_OS="10.13"
BUILD="build"
DIST="$BUILD/release"
APP="$DIST/$PORTABLE.app"

rm -rf "$BUILD/obj" "$DIST" "$BUILD/dmg" "$BUILD/AppIcon.iconset"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ Compiling app"
ARCHS="-arch x86_64 -arch arm64 -mmacosx-version-min=$MIN_OS"
mkdir -p "$BUILD/obj"
# One file per processor core at a time
printf '%s\n' src/*.m | xargs -P "$(sysctl -n hw.ncpu)" -I{} sh -c \
  'clang -fobjc-arc -O2 '"$ARCHS"' -Wall -Wno-deprecated-declarations -c "$1" -o "$2/$(basename "$1" .m).o"' _ {} "$BUILD/obj"
clang -fobjc-arc $ARCHS -framework Cocoa -framework AVFoundation -framework CoreMedia -framework AudioToolbox -framework CoreAudio -framework Accelerate -framework MediaPlayer -lsqlite3 \
  "$BUILD"/obj/*.o -o "$APP/Contents/MacOS/EasyPlayer"

echo "→ Making icon"
clang -fobjc-arc -framework Cocoa -Wno-deprecated-declarations tools/make_icon.m -o "$BUILD/make_icon"
"$BUILD/make_icon" "$BUILD/icon1024.png"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$BUILD/icon1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$BUILD/icon1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>EasyPlayer</string>
  <key>CFBundleIdentifier</key><string>local.easyplayer</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.2.3</string>
  <key>CFBundleVersion</key><string>11</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Pilnigs Mp3 Player plays and deletes songs on your USB drive.</string>
</dict>
</plist>
PLIST

echo "→ Signing (ad-hoc)"
codesign --force --deep --sign - "$APP"

echo "→ Making DMG"
STAGE="$BUILD/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DIST/$INSTALLER" >/dev/null

echo "→ Making portable zip"
(cd "$DIST" && ditto -c -k --keepParent "$PORTABLE.app" "$PORTABLE.zip")

# Publish only complete builds. Keep other files and Finder settings in dist.
codesign --verify --deep --strict "$APP"
hdiutil verify "$DIST/$INSTALLER" >/dev/null
unzip -tq "$DIST/$PORTABLE.zip"
mkdir -p dist
rm -rf "dist/$PORTABLE.app"
mv "$APP" "$DIST/$INSTALLER" "$DIST/$PORTABLE.zip" dist/
touch "dist/$PORTABLE.app"
# Re-register just this bundle so Finder picks up its icon after replacing the app.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [[ -x "$LSREGISTER" ]]; then "$LSREGISTER" -f "$PWD/dist/$PORTABLE.app" || true; fi
echo "Done:"
ls -la dist
