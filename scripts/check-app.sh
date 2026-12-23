#!/bin/bash
# Runs the built app with short timings against a busy process and a throwaway Chrome.
# Your own Chrome is not touched. Takes about a minute. Its files stay in the system's
# temporary folder, which macOS clears by itself.
cd "$(dirname "$0")/.."
T=$(mktemp -d); app="$PWD/dist/Lurch.app"; bin="$app/Contents/MacOS/Lurch"
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
start() { open -n "$app" --args -notify NO -every 2 -window 8 -supportDir "$T/$1" -chromeDataDir "$T/chrome" "${@:2}"; }
ended() { pkill -f "$bin.*$T"; }
trap 'ended; pkill -f -- "--user-data-dir=$T/chrome"; kill $Y 2>/dev/null' EXIT
page='data:text/html,<title>busy</title><script>setTimeout(()=>{while(1);},9000)</script>'
"$chrome" --user-data-dir="$T/chrome" --profile-directory=Default --no-first-run --no-default-browser-check \
    --use-mock-keychain --window-position=2500,1500 "$page" 'data:text/html,two' >/dev/null 2>&1 &
fails=0
# notifications are off here, or the low limits would fire dozens of them
want() { if grep -q "$2" "$T/$1/history.jsonl" 2>/dev/null; then echo "ok    $3"; else echo "FAIL  $3"; fails=1; fi; }

yes >/dev/null & Y=$!
start watch -settle 600 -appShare 0.02 -renderPanel "$T/panel"
start stop -settle 0 -appShare 9 -autoAction "Stop This Tab"
sleep 27
kill $Y; sleep 5
want watch '"cpu".*"yes"' "a busy process raises an alert"
[ "$(grep -c '"yes"' "$T/watch/history.jsonl")" = 1 ] && echo "ok    and only one" || { echo "FAIL  one alert"; fails=1; }
want watch '"kind":"memory"' "a big app raises an alert"
want stop 'Stopped the tab' "Stop This Tab stops a busy Chrome tab"
read -r cpu secs <<< "$(ps -Axo time=,etime=,args= | grep "$T/watch" | grep -v grep | awk '{print $1, $2}')"
echo "      the app itself used $cpu of processor time in $secs, sampling 15 times as often as normal"
[ -n "$1" ] && cp "$T"/panel-*.png "$1"/
ended; sleep 1
old=$(pgrep -f -- "MacOS/Google Chrome --user-data-dir=$T/chrome")
start restart -settle 0 -appShare 0.001 -autoAction "Restart Chrome"
sleep 14
want restart 'Restarted Chrome with your tabs' "Restart Chrome restarts it"
new=$(pgrep -f -- "MacOS/Google Chrome .*--user-data-dir=$T/chrome" | head -1)
[ -n "$new" ] && [ "$new" != "$old" ] && echo "ok    with a new process" || { echo "FAIL  new process ($old, $new)"; fails=1; }
[ -n "$1" ] && cat "$T"/*/history.jsonl > "$1/history.txt"
exit $fails
