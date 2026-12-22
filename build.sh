#!/bin/zsh
# Builds Widewall.app (release, Apple Silicon and Intel), signs it ad hoc and puts it in ~/Applications.
# ./build.sh --no-install builds build/Widewall.app only (for CI and release zips).
set -e
cd "${0:A:h}"
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release $ARCHS
BIN=$(swift build -c release $ARCHS --show-bin-path)
APP=build/Widewall.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Widewall" "$APP/Contents/MacOS/Widewall"
# Without this the app holds the full path of the folder it was built in, and so the user name of whoever built it.
strip -S "$APP/Contents/MacOS/Widewall"
# App icon: Assets/AppIcon.png (1024 x 1024) becomes AppIcon.icns when it exists.
ICON_KEY=""
if [ -f Assets/AppIcon.png ]; then
  SET=build/AppIcon.iconset; rm -rf "$SET"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Assets/AppIcon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Assets/AppIcon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi
# Hanken Grotesk (SIL Open Font License) for names and headlines; macOS loads everything in Resources/Fonts.
mkdir -p "$APP/Contents/Resources/Fonts"
cp Assets/Fonts/HankenGrotesk-Variable.ttf Assets/Fonts/OFL.txt "$APP/Contents/Resources/Fonts/"
# The licenses ask for their text in every copy.
cp LICENSE THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Widewall</string>
  <key>CFBundleDisplayName</key><string>Widewall</string>
  <key>CFBundleIdentifier</key><string>nl.murmweb.widewall</string>
  <key>CFBundleExecutable</key><string>Widewall</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  $ICON_KEY
  <key>NSHumanReadableCopyright</key><string>MIT license</string>
</dict></plist>
PLIST
# Screen saver: WidewallCore + ScreenReader + the saver in one bundle (macOS loads it into legacyScreenSaver).
SAVER=build/Widewall.saver
rm -rf "$SAVER"
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"
# DeskPhoto (measuring with a photo) is for the app only and would load Vision into the saver.
CORE=(Sources/WidewallCore/*.swift)
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 6 -parse-as-library -module-name WidewallCore -target $ARCH-apple-macos26 \
    ${CORE:#*DeskPhoto*} Sources/Widewall/ScreenReader.swift Saver/*.swift \
    -o "$SAVER/Contents/MacOS/Widewall-$ARCH" -Xlinker -bundle -framework ScreenSaver -framework AppKit
done
lipo -create "$SAVER"/Contents/MacOS/Widewall-arm64 "$SAVER"/Contents/MacOS/Widewall-x86_64 -output "$SAVER/Contents/MacOS/Widewall"
rm "$SAVER"/Contents/MacOS/Widewall-arm64 "$SAVER"/Contents/MacOS/Widewall-x86_64
cat > "$SAVER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Widewall</string>
  <key>CFBundleIdentifier</key><string>nl.murmweb.widewall.saver</string>
  <key>CFBundleExecutable</key><string>Widewall</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$(date +%s)</string>
  <key>NSPrincipalClass</key><string>WidewallSaverView</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
</dict></plist>
PLIST
codesign --force -s - "$SAVER"
cp -R "$SAVER" "$APP/Contents/Resources/"
codesign --force -s - "$APP"
[ "$1" = "--no-install" ] && { echo "built build/Widewall.app"; exit 0; }
mkdir -p ~/Applications
pkill -x Widewall 2>/dev/null || true
rm -rf ~/Applications/Widewall.app
cp -R "$APP" ~/Applications/
echo "built ~/Applications/Widewall.app"
