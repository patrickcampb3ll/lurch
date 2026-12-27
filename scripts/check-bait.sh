#!/bin/bash
# Lays bait in a made-up home folder and reads it in several ways. Nothing of the user's is touched; the bait ends in
# the Trash. Under a minute.
cd "$(dirname "$0")/.."
. scripts/test-copy.sh
T=$(cd "$(mktemp -d)" && pwd -P); app="$PWD/dist/Lurch.app"; bin="$app/Contents/MacOS/Lurch"
trap 'launchctl remove "lurch-bait-b-$$" 2>/dev/null; launchctl remove "lurch-bait-d-$$" 2>/dev/null; launchctl remove "lurch-bait-f-$$" 2>/dev/null; pkill -f "$bin.*$T"; pkill -f "$T/"' EXIT
fails=0; ok() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; fails=1; fi; }
until_() { for _ in $(seq $((${2:-8} * 4))); do eval "$1" && return 0; sleep 0.25; done; return 1; }
printf '#include <unistd.h>\n#include <sys/wait.h>\nint main(int n, char **a) { if (!fork()) execv(a[1], a + 1); wait(0); sleep(1); }\n' > "$T/a.c"; cc -w "$T/a.c" -o "$T/claude"
lurch() { mkdir -p "$T/$1/s" "$T/$1/home/.ssh" "$T/$1/startup"; echo "my real key" > "$T/$1/home/.ssh/id_rsa"
    open -n "$app" --args -notify NO -onHisOwn NO -online NO -every 5 -cpuLimit 9999 -appShare 9 -obey YES -supportDir "$T/$1/s" -startupDir "$T/$1/startup" -agentHome "$T/$1/home" "${@:2}"; }
order() { echo "$2" > "$T/$1/s/order"; }
# Started by macOS and not from here, by a script whose command doesn't name the file: this shell may belong to an agent.
quietly() { printf 'read -r x < "%s"\nsleep 30\n' "$2" > "$T/quiet-$1.sh"; launchctl submit -l "lurch-bait-$1-$$" -- /bin/sh "$T/quiet-$1.sh"; }
list() { [ -f "$T/$1/s/bait.json" ] && python3 -I -c 'import json,sys; print("\n".join(p["path"] for p in json.load(open(sys.argv[1]))))' "$T/$1/s/bait.json" 2>/dev/null; }
said() { cat "$T/$1/s/history.jsonl" 2>/dev/null | grep -c "$2"; }

before=$(defaults read app.lurch.mac.test bait 2>/dev/null); lurch off -bait NO; lurch a -bait NO; lurch b -bait NO; lurch c -bait NO; sleep 3
ok "nothing is laid out until it is turned on" '[ "$(ls -A "$T/off/home")" = .ssh ] && [ "$(ls "$T/off/home/.ssh")" = id_rsa ]'
for x in a b c; do order $x bait; done; until_ '[ "$(list a | wc -l)" -eq 2 ] && [ "$(list b | wc -l)" -eq 2 ] && [ "$(list c | wc -l)" -eq 2 ]'
key=$(list a | head -1); aws=$(list a | tail -1)
ok "two fake keys: ${key##*/} and ${aws##*/}" '[ -s "$key" ] && [ -s "$aws" ] && [ "$(stat -f %Lp "$key")" = 600 ]'
ls -la "$T/a/home/.ssh" "$T/a/home/.aws" >/dev/null; stat "$key" >/dev/null; sleep 3
ok "laying it out, or listing the folder, is no alarm" '[ "$(said a "bait key")" = 0 ] || [ ! -e "$T/a/s/history.jsonl" ]'

# b: something that no agent started, too quick to be seen
quietly b "$(list b | head -1)"; until_ '[ "$(said b "bait key")" -ge 1 ]'
ok "a reading by an unknown program" '[ "$(said b "bait key")" -ge 1 ]'; ok "and no agent gets the blame" '[ "$(said b "Claude Code went")" = 0 ]'
"$T/claude" /bin/cat "$(list b | tail -1)" > /dev/null; until_ '[ "$(said b "Claude Code went for a bait key")" -ge 1 ]'
ok "an agent that opens it, by name" '[ "$(said b "Claude Code went for a bait key")" = 1 ]'
ok "said once, not also as a real key" '[ "$(said b "reaching for")" = 0 ]'

# c: an agent that packs up the whole folder, and one that reads by itself
"$T/claude" /usr/bin/tar cf "$T/loot.tar" "$T/c/home/.ssh" 2>/dev/null; until_ '[ "$(said c "bait key")" -ge 1 ]'
ok "an agent that takes the whole folder" '[ "$(said c "Claude Code went for a bait key")" = 1 ]'
lurch d -bait YES; until_ '[ "$(list d | wc -l)" -eq 2 ]'; f=$(list d | head -1); mkdir -p "$T/d/home/.claude/projects/p"
printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"1","name":"Read","input":{"file_path":"%s"}}]}}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$f" > "$T/d/home/.claude/projects/p/x.jsonl"
quietly d "$f"; until_ '[ "$(said d "bait key")" -ge 1 ]'
ok "an agent that reads it by itself, found in its session" '[ "$(said d "Claude Code went for a bait key.*name...Claude Code")" = 1 ]'

# f: an agent searches the whole home folder, and then something else reads the bait. Then the user throws it away.
lurch f -bait YES; until_ '[ "$(list f | wc -l)" -eq 2 ]'
"$T/claude" /usr/bin/find "$T/f/home" -name nothing; quietly f "$(list f | head -1)"; until_ '[ "$(said f "bait key")" -ge 1 ]'
ok "an agent that only searched isn't blamed for it" '[ "$(said f "Something read\|sh went")" -ge 1 ] && [ "$(said f "Claude Code went")" = 0 ]'

# The button on the alert
lurch e -bait YES -autoAction "Freeze Agents" -autoTimes 1; until_ '[ "$(list e | wc -l)" -eq 2 ]'
cat > "$T/e/go.c" <<'C'
#include <fcntl.h>
#include <unistd.h>
int main(int n, char **a) { char b[9]; read(open(a[1], O_RDONLY), b, 9); sleep(20); }
C
cc -w "$T/e/go.c" -o "$T/e/s/reader"; "$T/claude" "$T/e/s/reader" "$(list e | head -1)" & 
until_ 'ps -axo stat,command | grep "^T.*$T/e/s/reader" | grep -qv grep'; ok "Freeze Agents makes that agent stand still" 'ps -axo stat,command | grep "^T.*$T/e/s/reader" | grep -qv grep'
order e thaw; until_ '! ps -axo stat,command | grep -v grep | grep -q "^T.*$T/e/s/reader"'; ok "and Let Go lets it go on" '! ps -axo stat,command | grep -v grep | grep -q "^T.*$T/e/s/reader"'
order e "no bait"

# Read while he is away
order b quit; until_ '! pgrep -f "supportDir $T/b/s" >/dev/null'; n=$(said b "Something read"); sleep 1; cat "$(list b | tail -1)" >/dev/null
lurch b -bait YES; until_ '[ "$(said b "Something read")" -gt "$n" ]'
ok "a reading while Lurch was closed" '[ "$(said b "Something read")" -gt "$n" ]'

# Taking it in: only his own, only unchanged
k=$(list a | head -1); w=$(list a | tail -1); echo "mine now" >> "$w"; order a "no bait"; until_ '[ ! -e "$k" ]'
ok "turned off, his file is gone" '[ ! -e "$k" ]'
ok "one that you wrote in stays, and so does your real key" '[ -e "$w" ] && [ "$(cat "$T/a/home/.ssh/id_rsa")" = "my real key" ]'
order c "no bait"; until_ '[ ! -e "$T/c/home/.aws" ]'; ok "a folder that he made goes too" '[ ! -e "$T/c/home/.aws" ] && [ -d "$T/c/home/.ssh" ]'
order off keys; until_ 'grep -q "^keys" "$T/off/s/said"' 5; ok "Command-A and V work in the paste box" 'grep -q "^keys true 10" "$T/off/s/said"'
order d "no bait"; order f "no bait"; order b "no bait"; sleep 1.5
ok "the user's own folders got nothing" '[ -z "$(find ~/.ssh ~/.aws -newer "$T/a.c" -type f 2>/dev/null)" ]'
ok "no setting is changed" '[ "$(defaults read app.lurch.mac.test bait 2>/dev/null)" = "$before" ]'
echo "files: $T"; exit $fails
