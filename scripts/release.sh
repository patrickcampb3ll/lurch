#!/bin/bash
# Signs Lurch with a Developer ID, has Apple check it, and makes dist/Lurch-<version>.dmg.
# Needs TEAM_ID, and Xcode signed in to that paid developer account. No password or key is stored here.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TEAM_ID:?set TEAM_ID to your Apple developer team}"
work=$(mktemp -d); archive="$work/Lurch.xcarchive"; app="$archive/Products/Applications/Lurch.app"
mkdir -p "$archive/Products/Applications"
dev=$(security find-identity -v -p codesigning | awk 'NR==1{print $2}')
REAL=1 SIGN_ID="$dev" UNIVERSAL=1 OUT="$app" scripts/build-app.sh
if grep -rqaF -e "$HOME" -e "$(id -un)" "$app/Contents/Resources" "$app/Contents/Info.plist" || strings -a "$app/Contents/MacOS/Lurch" | grep -F "$HOME"; then
    echo "your user name is in the app: not for sharing"; exit 1
fi
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
[ "$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$app/Contents/Info.plist")" = app.lurch.mac ] || { echo "a test copy: not for sharing"; exit 1; }
build=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$app/Contents/Info.plist")
/usr/bin/python3 - "$work" "$TEAM_ID" "$version" "$build" <<'P'
import datetime, plistlib, sys
work, team, version, build = sys.argv[1:]
def save(name, d): plistlib.dump(d, open(f"{work}/{name}", "wb"))
save("Lurch.xcarchive/Info.plist", {"ArchiveVersion": 2, "Name": "Lurch", "SchemeName": "Lurch", "CreationDate": datetime.datetime.now(),
    "ApplicationProperties": {"ApplicationPath": "Applications/Lurch.app", "Architectures": ["arm64", "x86_64"], "CFBundleIdentifier": "app.lurch.mac",
        "CFBundleShortVersionString": version, "CFBundleVersion": build, "SigningIdentity": "Apple Development", "Team": team}})
save("upload.plist", {"method": "developer-id", "teamID": team, "signingStyle": "automatic", "destination": "upload"})
P
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/upload.plist" -exportPath "$work/sent" \
    -allowProvisioningUpdates > "$work/log.txt" 2>&1 || { grep error: "$work/log.txt"; exit 1; }
echo "sent $version to Apple; waiting"
for _ in $(seq 60); do
    if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$work/approved" > "$work/wait.txt" 2>&1; then break; fi
    sleep 15
done
approved="$work/approved/Lurch.app"
[ -d "$approved" ] || { echo "no approval yet:"; tail -3 "$work/wait.txt"; echo "archive: $archive"; exit 1; }
xcrun stapler validate -q "$approved"
spctl --assess --type execute -vv "$approved"
mkdir -p "$work/disk"; ditto "$approved" "$work/disk/Lurch.app"; ln -s /Applications "$work/disk/Applications"
hdiutil create -quiet -ov -volname Lurch -srcfolder "$work/disk" -format UDZO "dist/Lurch-$version.dmg"
echo "made dist/Lurch-$version.dmg ($(lipo -archs "$approved/Contents/MacOS/Lurch"))"
