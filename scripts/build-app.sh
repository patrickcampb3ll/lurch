#!/bin/bash
# Builds dist/Lurch.app, or OUT if set; UNIVERSAL=1 adds Intel Macs. Set SIGN_ID to a signing identity to keep the permissions
# you grant across rebuilds; without it the app is signed for this Mac only.
# It is a test copy, "Lurch Test", with an id of its own: with the real one it would share the settings of an installed Lurch and
# spoil the permissions macOS keeps for it. Only release.sh and package.sh set REAL=1.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release -Xswiftc -file-prefix-map -Xswiftc "$PWD=.")
[ -n "${UNIVERSAL:-}" ] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}"
id=app.lurch.mac.test; name="Lurch Test"
[ -n "${REAL:-}" ] && { id=app.lurch.mac; name=Lurch; }
app="${OUT:-dist/Lurch.app}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${flags[@]}" --show-bin-path)/Lurch" "$app/Contents/MacOS/"
strip -S -x "$app/Contents/MacOS/Lurch"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleExecutable</key><string>Lurch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.18</string>
<key>CFBundleVersion</key><string>19</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSUIElement</key><true/>
<key>NSDocumentsFolderUsageDescription</key><string>Lurch copies the projects your agents work in, so you can undo what they did. The Checkup looks for .env files in your projects, without opening them.</string>
<key>NSDesktopFolderUsageDescription</key><string>Lurch copies the projects your agents work in, so you can undo what they did. The Checkup looks for .env files in your projects, without opening them.</string>
</dict></plist>
P
icons=dist/AppIcon.iconset
mkdir -p "$icons"
"$app/Contents/MacOS/Lurch" -renderIcon "$PWD/dist/icon.png"
for s in 16 32 128 256 512; do
    sips -z $s $s dist/icon.png --out "$icons/icon_${s}x$s.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) dist/icon.png --out "$icons/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --options runtime --sign "${SIGN_ID:--}" "$app"
echo "built $app"
