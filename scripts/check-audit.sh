#!/bin/bash
# Checks the network, extension and update alerts with made-up facts, then reads the real ones once.
# Changes nothing on this Mac: no certificate, network or Chrome setting is touched. Under a minute.
cd "$(dirname "$0")/.."
. scripts/test-copy.sh
T=$(mktemp -d); app="$PWD/dist/Lurch.app"; bin="$app/Contents/MacOS/Lurch"
trap 'pkill -f "$bin.*$T"; kill $(jobs -p) 2>/dev/null' EXIT
mkdir -p "$T/chrome/Default"
start() { open -n "$app" --args -notify NO -onHisOwn NO -supportDir "$T/$1" "${@:2}"; }
fails=0
want() { if grep -q "$2" "$T/$1/history.jsonl" 2>/dev/null; then echo "ok    $3"; else echo "FAIL  $3"; fails=1; fi; }
told() { python3 -I -c 'import json,sys; print("; ".join(json.load(open(sys.argv[1]))["told"]))' "$T/$1/audit.json"; }
none() { if t=$(told "$1") && ! grep -qE 'proxy|dns|hosts|router|extensions' <<< "$t"; then echo "ok    $2"; else echo "FAIL  $2: $t"; fails=1; fi; }
net() { echo "{\"router\":{\"address\":\"10.9.0.1\",\"hardware\":\"$1\",\"own\":\"10.9.0.5\"},\"proxies\":[$2],\"manualDNS\":[$3],\"hosts\":[$4],\"certificates\":[]}" > "$T/net.json"; }
ext() { echo "{\"extensions\":{\"settings\":{$1}}}" > "$T/chrome/Default/Secure Preferences"; }
good='"aaaa":{"location":1,"from_webstore":true,"manifest":{"name":"Good"},"active_permissions":{"api":["cookies"],"explicit_host":["<all_urls>"]}}'

# A connection signed by an authority that did not come with macOS
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=Nosy Proxy" -addext "subjectAltName=DNS:localhost" \
    -addext "extendedKeyUsage=serverAuth" -keyout "$T/key.pem" -out "$T/cert.pem" 2>/dev/null
openssl x509 -in "$T/cert.pem" -outform der -out "$T/cert.der"
port=$((20000 + RANDOM % 20000))
python3 - "$T" $port 2>/dev/null <<'P' &
import http.server, ssl, sys
s = http.server.HTTPServer(("127.0.0.1", int(sys.argv[2])), http.server.SimpleHTTPRequestHandler)
c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(sys.argv[1] + "/cert.pem", sys.argv[1] + "/key.pem")
s.socket = c.wrap_socket(s.socket, server_side=True); s.serve_forever()
P

net aa; ext "$good"
start facts -auditFacts "$T/net.json" -chromeDataDir "$T/chrome" -online NO
start tls -auditFacts live -chromeDataDir "$T/none" -auditProbe "https://localhost:$port/" -auditAnchor "$T/cert.der"
start real -auditFacts live
sleep 9
none facts "nothing is reported at the first look"
net bb '"web: 6.6.6.6:8080"' '"6.6.6.6"' '"6.6.6.6 bank.example"'
ext "${good/cookies\"/cookies\",\"debugger\"},\"bbbb\":{\"location\":4,\"from_webstore\":false,\"manifest\":{\"name\":\"Side\"},\"active_permissions\":{}}"
sleep 9
want facts 'posing as your router' "another device answers as the router"
want facts 'takes a detour' "a proxy"
want facts 'address book' "changed DNS"
want facts 'being redirected' "a redirected website"
want facts 'Good wants more' "an extension that gained powers"
want facts 'skipped the store' "an extension from outside the store"
grep -q '6\.6\.6\.6' "$T/facts/history.jsonl" && { echo "FAIL  the history holds an address"; fails=1; } || echo "ok    the history holds no addresses"
want tls 'connections are being read' "an intercepted secure connection"
grep -q 'being read' "$T/real/history.jsonl" 2>/dev/null && { echo "FAIL  false alarm on the real connection"; fails=1; } || echo "ok    no such alarm on the real connection"
python3 -I - "$T/real/audit.json" <<'P' || { echo "FAIL  lists"; fails=1; }
import json, sys
s = json.load(open(sys.argv[1])); b = s["bulletin"]
assert b["chrome"] and b["macOS"], b
print("ok    the public lists arrive: Chrome", b["chrome"], "macOS", max(b["macOS"].values(), key=lambda v: int(v.split(".")[0])))
P
echo "      on this Mac: $(told real)"
exit $fails
