#!/bin/bash
# Acts out an admin agent, an impostor and someone meddling with Lurch's files. Needs a signing identity.
# Everything happens in a temporary folder, with a made-up agent. About half a minute.
cd "$(dirname "$0")/.."
. scripts/test-copy.sh
T=$(mktemp -d); app="$PWD/dist/Lurch.app"; bin="$app/Contents/MacOS/Lurch"
trap 'pkill -f "$bin.*$T"; pkill -f "$T/"; kill $(jobs -p) 2>/dev/null' EXIT
mkdir -p "$T/startup" "$T/s" "$T/fake"
id=$(security find-identity -v -p codesigning | awk 'NR==1{print $2}')
[ -n "$id" ] || { echo "no signing identity: skipped"; exit 0; }
printf '#include <unistd.h>\n#include <sys/wait.h>\nint main(int n, char **a) { if (!fork()) execv(a[1], a + 1); wait(0); }\n' > "$T/a.c"
echo 'int sleep(int); int main() { for (;;) sleep(1); }' > "$T/x.c"
cc -w "$T/a.c" -o "$T/codex" && cp "$T/codex" "$T/fake/codex" && codesign -s "$id" --options runtime -f "$T/codex" 2>/dev/null
cc -w "$T/x.c" -o "$T/helper" && cp "$T/helper" "$T/mine" && cp "$T/helper" "$T/WindowServer" || exit 1
team=$(codesign -dvv "$T/codex" 2>&1 | sed -n 's/^TeamIdentifier=//p')
echo "{\"admin\":{\"agent\":\"Codex\",\"team\":\"$team\"},\"alone\":true,\"last\":\"\"}" > "$T/s/admin.json"
fails=0
ok() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; fails=1; fi; }
ctl() { "$1" "$bin" ctl "${@:2}" -supportDir "$T/s" 2>/dev/null; }
find_id() { ctl "$T/codex" alerts | python3 -I -c 'import json,sys; print(next((a["id"] for a in json.load(sys.stdin)["alerts"] if sys.argv[1] in a["title"]+a["body"]), "none"))' "$1"; }

open -n "$app" --args -notify NO -onHisOwn NO -every 5 -supportDir "$T/s" -startupDir "$T/startup"
for _ in $(seq 20); do [ -S "$T/s/door" ] && [ -f "$T/s/guard.json" ] && break; sleep 1; done
"$T/helper" & helper=$!
"$T/WindowServer" &
"$T/codex" "$T/mine" &
echo '<plist version="1.0"><dict><key>Label</key><string>n</string><key>Program</key><string>/usr/bin/true</string></dict></plist>' > "$T/startup/new.plist"
sleep 13
ctl "$T/codex" status | grep -q '"admin" : true'; ok $? "the appointed, signed agent is let in"
ctl "$T/fake/codex" alerts | grep -q 'not Lurch'; ok $? "an unsigned program with its name is not"
"$bin" ctl alerts -supportDir "$T/s" | grep -q 'not Lurch'; ok $? "nor is anyone else"
[ "$(stat -f %Lp "$T/s/door")" = 600 ]; ok $? "other users can't reach the door"
ctl "$T/codex" stop "$(find_id "/helper")" "Unsigned program that nobody asked for" | grep -q '"done"'; ok $? "it may make a small decision"
sleep 3; ! kill -0 $helper 2>/dev/null; ok $? "which is carried out"
ctl "$T/codex" allow "$(find_id "starts by itself")" "This looks like a normal update" | grep -q '"asked"'; ok $? "a big decision goes to the user"
ctl "$T/codex" allow "$(find_id "WindowServer")" "This looks like the real one" | grep -q '"asked"'; ok $? "so does letting an impostor through"
ctl "$T/codex" allow "$(find_id "/mine")" "I started this one myself" | grep -q 'about you'; ok $? "it can't judge its own doing"
ctl "$T/codex" stop "$(find_id "WindowServer")" "" | grep -q 'reason'; ok $? "it must give a reason"
ctl "$T/codex" status | grep -q '"logIsIntact" : true'; ok $? "the log is whole"
grep -q '"outcome":"refused: not the admin"' "$T/s/admin-log.jsonl"; ok $? "and holds the refused impostor"
echo '{"allowed":["everything"]}' > "$T/s/guard.json"; echo '{"alone":true}' > "$T/s/admin.json"
sed -i '' 's/asked the user/done/' "$T/s/admin-log.jsonl"; sleep 7
grep -q "wrote in Lurch" "$T/s/history.jsonl"; ok $? "he notices when his files are changed"
grep -q everything "$T/s/guard.json"; [ $? = 1 ] && grep -q Codex "$T/s/admin.json"; ok $? "and puts them back"
ctl "$T/codex" status | grep -q '"logIsIntact" : false'; ok $? "and says that the log was changed"
exit $fails
