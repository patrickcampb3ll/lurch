#!/bin/bash
# Makes dist/Lurch-<version>.dmg to give to other people. It is signed without any
# identity on purpose: a development certificate carries its owner's email address.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
REAL=1 SIGN_ID=- UNIVERSAL=1 OUT="$stage/Lurch.app" scripts/build-app.sh
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$stage/Lurch.app/Contents/Info.plist")
app="$stage/Lurch.app"
if codesign -dvv "$app" 2>&1 | grep -q "^Authority="; then echo "signed with an identity: not for sharing"; exit 1; fi
if grep -rqaF -e "$HOME" -e "$(id -un)" "$app"; then echo "your user name is in the app: not for sharing"; exit 1; fi
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Lurch -srcfolder "$stage" -format UDZO "dist/Lurch-$version.dmg"
echo "made dist/Lurch-$version.dmg ($(lipo -archs "$app/Contents/MacOS/Lurch"))"
