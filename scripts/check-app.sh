#!/bin/bash
# Runs the built app with short timings against a busy process and two throwaway Chromes.
# Your own Chrome is not touched. Takes about a minute. Give a folder to keep the results.
# The files stay in the system's temporary folder, which macOS clears by itself.
cd "$(dirname "$0")/.."
. scripts/test-copy.sh
T=$(mktemp -d); app="$PWD/dist/Lurch.app"; bin="$app/Contents/MacOS/Lurch"
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
trap 'pkill -f "$bin.*$T"; pkill -f -- "--user-data-dir=$T/"; kill $Y 2>/dev/null' EXIT
page='data:text/html,<title>busy</title><script>setTimeout(()=>{while(1);},7000)</script>'

browser() {
    "$chrome" --user-data-dir="$T/$1" --profile-directory=Default --no-first-run --no-default-browser-check \
        --use-mock-keychain --window-position=2500,1500 "$page" 'data:text/html,two' >/dev/null 2>&1 &
}
# notifications are off here, or the low limits would fire dozens of them
start() {   # name, which Chrome, arguments
    open -n "$app" --args -notify NO -every 2 -window 8 -supportDir "$T/$1" -chromeDataDir "$T/$2" "${@:3}"
}
stopped() { pkill -f "$bin.*$T/$1 "; sleep 1; }
main_pid() { pgrep -f -- "MacOS/Google Chrome .*--user-data-dir=$T/$1" | head -1; }
result() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; fi; }
want() { grep -q "$2" "$T/$1/history.jsonl" 2>/dev/null; result $? "$3"; }
count() { [ "$(grep -c "$2" "$T/$1/history.jsonl" 2>/dev/null)" = "$3" ]; result $? "$4"; }

asked() {   # alerts, and what the buttons do
    browser c1
    start watch c1 -onHisOwn NO -settle 600 -appShare 0.02
    start stop c1 -onHisOwn NO -settle 0 -appShare 9 -autoAction "Stop This Tab"
    sleep 25
    want watch '"cpu".*"yes"' "a busy process raises an alert"
    count watch '"yes"' 1 "and only one"
    want watch '"memory".*Google Chrome' "a big app raises an alert"
    want stop 'Stopped the tab' "Stop This Tab stops a busy Chrome tab"
    echo "      Lurch used $(ps -Axo time=,args= | grep "$T/watch " | grep -v grep | awk 'NR==1{print $1}') of processor time in 25 s, looking 15 times as often as normal"
    stopped watch; stopped stop
    start watch c1 -onHisOwn NO -settle 600 -appShare 0.02
    old=$(main_pid c1)
    start restart c1 -onHisOwn NO -settle 600 -appShare 0.001 -autoAction "Restart Chrome"
    sleep 14
    want restart 'Restarted Chrome with your tabs' "Restart Chrome restarts it"
    [ -n "$(main_pid c1)" ] && [ "$(main_pid c1)" != "$old" ]; result $? "with a new process"
    count watch '"memory".*Google Chrome' 1 "nothing is repeated after Lurch is reopened"
}
alone() {   # what he does on his own
    browser c2
    start own c2 -onHisOwn YES -testFast YES -settle 0 -appShare 9 -pretendAway 0
    sleep 26
    want own '"cpu".*Google Chrome' "someone here: he tells about a busy tab"
    count own 'while you were away' 0 "but does not stop it"
    count own 'Restarted Chrome' 0 "or restart Chrome"
    old=$(main_pid c2)
    stopped own
    start own c2 -onHisOwn YES -testFast YES -settle 0 -appShare 9 -pretendAway 9999
    for _ in $(seq 55); do
        pmset -g assertions | grep -q "pid $(main_pid c2)(Google Chrome" && playing=$((playing + 1))
        grep -q 'while you were away' "$T/own/history.jsonl" && grep -q 'Restarted Chrome with' "$T/own/history.jsonl" && break
        sleep 1
    done
    sleep 3
    [ -n "$playing" ] && echo "      note: the throwaway Chrome kept the Mac awake (playing or in a call) for $playing of those looks, and he waits for that"
    want own 'while you were away' "nobody here: he stops it"
    count own 'Restarted Chrome with your tabs' 1 "and restarts an old Chrome, once"
    [ -n "$(main_pid c2)" ] && [ "$(main_pid c2)" != "$old" ]; result $? "with a new process"
}
yes >/dev/null & Y=$!
asked > "$T/asked.txt" & A=$!
alone > "$T/alone.txt" & B=$!
sleep 27; kill $Y
wait $A $B
cat "$T/asked.txt" "$T/alone.txt"
[ -n "$1" ] && cat "$T"/*/history.jsonl > "$1/history.txt"
! grep -q FAIL "$T/asked.txt" "$T/alone.txt"
