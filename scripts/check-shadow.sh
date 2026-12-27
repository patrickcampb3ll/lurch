#!/bin/bash
# How many very short programs started by an agent does Lurch see? Runs 200 of them. About 20 seconds.
cd "$(dirname "$0")/.."
. scripts/test-copy.sh
T=$(mktemp -d); app="$PWD/dist/Lurch.app"; bin="$app/Contents/MacOS/Lurch"
trap 'pkill -f "$bin.*$T"; pkill -f "$T/"' EXIT
mkdir -p "$T/home/.ssh" "$T/startup"; echo fake > "$T/home/.ssh/id_test"
printf '#include <unistd.h>\n#include <sys/wait.h>\nint main(int n, char **a) { sleep(4); if (!fork()) execv(a[1], a + 1); wait(0); sleep(4); }\n' > "$T/a.c"
cc -w "$T/a.c" -o "$T/codex" || exit 1
open -n "$app" --args -notify NO -onHisOwn NO -every 5 -supportDir "$T/s" -startupDir "$T/startup" -agentHome "$T/home" -countAgents "$T/count.json"
for _ in $(seq 20); do [ -f "$T/count.json" ] && break; sleep 1; done; sleep 2
cat > "$T/work.sh" <<W
/bin/cat "$T/home/.ssh/id_test" > /dev/null
/usr/bin/curl -s -m 1 -H "X-Key: HUSH1" "http://me:HUSH2@localhost:9/HUSH3?k=HUSH4"
/usr/bin/git commit -m HUSH5 > /dev/null 2>&1
echo 'sleep 0.2' | /bin/bash
/usr/bin/nc -w 1 192.0.2.7 4444 < /dev/null
for i in \$(seq 200); do /usr/bin/true \$i; done
W
"$T/codex" /bin/bash "$T/work.sh"; sleep 1
fails=0
grep -q 'Codex is reaching for your SSH keys' "$T/s/history.jsonl" 2>/dev/null && echo "ok    a program that read a key and was over at once" || { echo "FAIL  a program that read a key and was over at once"; fails=1; }
grep -q 'may have sent out your SSH keys' "$T/s/history.jsonl" && echo "ok    a new place right after a secret" || { echo "FAIL  a new place right after a secret"; fails=1; }
sleep 6; t="$T/s/timeline.json"
grep -q 'your SSH keys' "$t" && grep -q '"localhost"' "$t" && grep -q '"commit"' "$t" && grep -q 'without being saved' "$t" && grep -q '192.0.2.7:4444' "$t" && echo "ok    the timeline has the key, the site, the commit, the alert and the connection" || { echo "FAIL  the timeline"; fails=1; }
grep -rq HUSH "$T/s"/*.json* && { echo "FAIL  a secret was kept"; fails=1; } || echo "ok    no part of a command that could be secret is kept"
[ "$(stat -f %Lp "$t")" = 600 ] && echo "ok    other users can't read it" || { echo "FAIL  permissions"; fails=1; }
n=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("Codex",{}).get("true",0))' "$T/count.json")
echo "      saw $n of 200 programs that lasted a few milliseconds"
[ "$n" -ge 150 ] || { echo "FAIL  too few"; fails=1; }
echo "      processor time: $(ps -Axo time=,args= | grep "$T/s" | grep -v grep | awk 'NR==1{print $1}')"
exit $fails
