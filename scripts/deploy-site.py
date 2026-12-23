#!/usr/bin/env python3
"""Puts site/ on Firebase Hosting. Usage: deploy-site.py <site id>. Uses the gcloud sign-in.
The disk image has to be somewhere else: the free plan refuses programs."""
import gzip, hashlib, json, pathlib, subprocess, sys, urllib.error, urllib.request
site = sys.argv[1]
root = pathlib.Path(__file__).resolve().parent.parent / "site"
token = subprocess.run(["gcloud", "auth", "print-access-token"], capture_output=True, text=True, check=True).stdout.strip()
api = "https://firebasehosting.googleapis.com/v1beta1/"
def call(url, body=None, method="POST", kind="application/json"):
    data = body if isinstance(body, bytes) else json.dumps(body or {}).encode()
    r = urllib.request.Request(url, data, {"Authorization": f"Bearer {token}", "x-goog-user-project": site, "Content-Type": kind}, method=method)
    try:
        with urllib.request.urlopen(r, timeout=60) as f: return json.loads(f.read() or b"{}")
    except urllib.error.HTTPError as e: sys.exit(f"refused: {e.code} {e.read().decode()[:600]}")
files = {"/" + p.name: p.read_bytes() for p in root.iterdir() if p.suffix in (".html", ".png", ".ttf", ".txt")}
packed = {k: gzip.compress(v, mtime=0) for k, v in files.items()}
marks = {k: hashlib.sha256(v).hexdigest() for k, v in packed.items()}
headers = {"Cache-Control": "no-cache", "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY", "Referrer-Policy": "no-referrer",
           "Content-Security-Policy": "default-src 'none'; img-src 'self'; font-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"}
v = call(f"{api}sites/{site}/versions", {"config": {"headers": [{"glob": "**", "headers": headers}]}})["name"]
need = call(f"{api}{v}:populateFiles", {"files": marks})
for k, m in marks.items():
    if m in need.get("uploadRequiredHashes", []): call(f"{need['uploadUrl']}/{m}", packed[k], kind="application/octet-stream")
call(f"{api}{v}?update_mask=status", {"status": "FINALIZED"}, "PATCH")
call(f"{api}sites/{site}/releases?versionName={v}")
print(f"published {', '.join(sorted(files))} at https://{site}.web.app")
