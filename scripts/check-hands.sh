#!/bin/bash
# The parts of Lurch that change things: freezing agents, putting a project back, and updating himself.
# Uses made-up agents and a folder of its own. Half a minute for each part; "agents" or "update" does one.
# Needs dist/Lurch.app, and dist/Lurch-0.12.dmg as published.
cd "$(dirname "$0")/.."
. scripts/test-copy.sh
repo=$PWD; T=$(cd "$(mktemp -d)" && pwd -P); fails=0
trap 'pkill -CONT -f "$T/"; pkill -f "$T/"; echo "files: $T"' EXIT
ok() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; fails=1; fi; }
until_() { for _ in $(seq "${2:-40}"); do eval "$1" && return 0; sleep 0.25; done; return 1; }
if [ -z "$1" ]; then "$0" agents & "$0" update; a=$?; wait $! && exit $a; exit 1; fi
P="$T/home/Documents/shop"; mkdir -p "$P/.git" "$P/src" "$T/startup" "$T/apps" "$T/a"
echo original > "$P/a.txt"; echo code > "$P/src/main.c"; echo ref > "$P/.git/HEAD"

# An agent that needs the terminal's keyboard, and a program it started. Each counts.
cat > "$T/a.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <termios.h>
#include <unistd.h>
static void count(const char *f) { for (int i = 0;; i++) { struct termios t; if (!tcgetattr(0, &t)) tcsetattr(0, TCSANOW, &t); FILE *o = fopen(f, "w"); fprintf(o, "%d", i); fclose(o); usleep(50000); } }
int main(int n, char **a) { if (n > 2) count(a[1]); if (!fork()) execl(getenv("WORKER"), "worker", getenv("CW"), "x", NULL); count(getenv("CA")); }
C
cc -w "$T/a.c" -o "$T/codex" && cp "$T/codex" "$T/worker" || exit 1
cat > "$T/tty.py" <<'Y'
import os, pty, sys, time
T, P = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.chdir(P); os.environ.update(CA=T+"/ca", CW=T+"/cw", WORKER=T+"/worker"); os.execv("/bin/zsh", ["zsh", "-if"])
time.sleep(1); os.write(fd, (T + "/codex start\n").encode())
out = open(T + "/screen", "wb", 0)
while True:
    try: out.write(os.read(fd, 4096))
    except OSError: break
Y
lurch() { app=$1; shift; mkdir -p "$1"; open -n "$app" --args -notify NO -onHisOwn NO -online NO -scams NO -every 5 -supportDir "$1" -startupDir "$T/startup" -agentHome "$T/home" -obey YES "${@:2}"; sleep 3; }
order() { echo "$2" > "$1/order"; }
moving() { local a b; a=$(cat "$T/$1"); sleep 0.6; b=$(cat "$T/$1"); [ "$a" != "$b" ]; }

if [ "$1" = agents ]; then
lurch "$repo/dist/Lurch.app" "$T/s" -copies YES -renderUndo "$T/undo.png" -renderPanel "$T/panel"
python3 -I "$T/tty.py" "$T" "$P" & 
until_ '[ -s "$T/ca" ] && [ -s "$T/cw" ]'
ok "a project is copied when an agent starts in it" 'until_ "ls -d $T/s/copies.noindex/*/shop/a.txt >/dev/null 2>&1"'
copy=$(dirname "$(ls -d "$T"/s/copies.noindex/*/shop/a.txt | head -1)")

order "$T/s" freeze; until_ '[ -s "$T/s/frozen.json" ] && grep -q pid "$T/s/frozen.json"'; sleep 1
ok "the agent and what it started stand still" '! moving ca && ! moving cw'
sleep 3; cp "$(ls -t "$T"/panel-*.png | head -1)" "$T/frozen.png"
order "$T/s" thaw; sleep 1.2
ok "both go on, and the agent still has the keyboard" 'moving ca && moving cw && ! grep -qa suspended "$T/screen"'

order "$T/s" freeze; sleep 1.5; pkill -KILL -f "Lurch.*-supportDir $T/s"; sleep 0.5
ok "still frozen when Lurch crashes" '! moving ca'
lurch "$repo/dist/Lurch.app" "$T/s" -copies YES -renderUndo "$T/undo.png"
order "$T/s" thaw; sleep 1.2; ok "a new Lurch can let them go" 'moving ca && moving cw'
order "$T/s" freeze; sleep 1.5; order "$T/s" quit; sleep 1.5; ok "quitting lets them go" 'moving ca && moving cw'

echo broken > "$P/a.txt"; mv "$P/src" "$T/a/src"; echo mine > "$P/new.txt"
lurch "$repo/dist/Lurch.app" "$T/s" -copies YES -renderUndo "$T/undo.png"
order "$T/s" undo; until_ 'grep -q "shop is" "$T/s/said"' 80
ok "the project is as it was" '[ "$(cat "$P/a.txt")" = original ] && [ -f "$P/src/main.c" ] && [ ! -e "$P/new.txt" ] && diff -r "$copy" "$P" >/dev/null'
ok "what was there before is kept" 'grep -lr mine "$T"/s/copies.noindex/*/shop/new.txt >/dev/null'
ok "the agent goes on afterwards" 'sleep 1; moving ca'
sleep 2.5; ok "other users can't look in the copies" '[ "$(stat -f %Lp "$T/s/copies.noindex")" = 700 ]'
order "$T/s" quit; sleep 1
sed -i '' -E 's/"at":[0-9.]+/"at":1000/g' "$T/s/copies.json"; lurch "$repo/dist/Lurch.app" "$T/s" -copies NO
ok "old copies go, also when it is turned off" 'until_ "! ls -d $T/s/copies.noindex/*/shop >/dev/null 2>&1"'
order "$T/s" quit
exit $fails
fi

old="$T/apps/Lurch.app"; ditto dist/Lurch.app "$old"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString 0.11" "$old/Contents/Info.plist"
id=$(security find-identity -v -p codesigning | awk 'NR==1{print $2}'); codesign --force --options runtime --sign "$id" "$old" 2>/dev/null
version() { /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$old/Contents/Info.plist"; }
image() { hdiutil create -quiet -ov -srcfolder "$1" -format UDZO "$2"; }
mkdir -p "$T/m" "$T/own" "$T/bent"; hdiutil attach -quiet -readonly -nobrowse -mountpoint "$T/m" dist/Lurch-0.12.dmg
ditto "$T/m/Lurch.app" "$T/bent/Lurch.app"; hdiutil detach -quiet "$T/m"
echo x >> "$T/bent/Lurch.app/Contents/Resources/AppIcon.icns"; image "$T/bent" "$T/bent.dmg"
ditto dist/Lurch.app "$T/own/Lurch.app"; /usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString 0.12" "$T/own/Lurch.app/Contents/Info.plist"; codesign --force --options runtime --sign "$id" "$T/own/Lurch.app" 2>/dev/null; image "$T/own" "$T/own.dmg"
lurch "$old" "$T/u" -updateFrom "$T/new.dmg"
try() { cp "$2" "$T/new.dmg"; order "$T/u" "update $3"; until_ 'grep -q "Still the old" "$T/u/said"' 80; ok "refuses $1" 'grep -q "$4" "$T/u/said" && [ "$(version)" = 0.11 ]'; sed 's/^/        /' "$T/u/said"; echo; order "$T/u" clear; until_ '! grep -q Still "$T/u/said"'; }
try "a changed app" "$T/bent.dmg" 0.12 "signed"
try "one signed by someone else" "$T/own.dmg" 0.12 "signed"
try "an older one that says it is new" dist/Lurch-0.12.dmg 0.14 "another version"
head -c 300000 dist/Lurch-0.12.dmg > "$T/half.dmg"; try "half a download" "$T/half.dmg" 0.12 "damaged"
order "$T/u" quit; sleep 1
# The whole way, as a user does it: Check for Updates, then the button.
lurch "$old" "$T/u2" -auditFacts live -autoAction Update; order "$T/u2" check; until_ '[ "$(version)" != 0.11 ]' 160
ok "Check for Updates finds the newest, and Update fetches it and changes places" 'grep -q "newer Lurch" "$T/u2/history.jsonl" && [ "$(version)" != 0.11 ] && codesign --verify --strict "$old" && spctl --assess --type execute "$old" 2>/dev/null'
echo "        now $(version)"
ok "and the new one opens by itself" 'until_ "pgrep -f \"$old/Contents/MacOS/Lurch.*-supportDir $T/u2\" >/dev/null"'
sleep 1; ok "nothing is left beside it" '[ "$(ls -A "$T/apps")" = Lurch.app ] && ! mount | grep -q "$T"'
exit $fails
