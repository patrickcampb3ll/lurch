# Read by the check- scripts: they only open a test copy, which has an id of its own (see build-app.sh).
[ "$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" dist/Lurch.app/Contents/Info.plist 2>/dev/null)" = app.lurch.mac.test ] || { echo "dist/Lurch.app isn't a test copy: run scripts/build-app.sh first"; exit 1; }
