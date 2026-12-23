#!/usr/bin/env python3
"""The ledger of contributor shares. 10,000 plots, each a 0.001% share.
  will.py check                    is every line as it was written?
  will.py offer <issue> <size>     put a bounty on an issue: small, medium, large or critical
  will.py withdraw <issue>         end a bounty, 30 days from now
  will.py receipt <line> <fingerprint>   is my line still there, as it was written?
  will.py pay <pull request> <issue>     look the pull request up on GitHub and write it down
  will.py return <line> <reason>   the work was taken out within 90 days: the plots go back
  will.py agreement <line>         the paper to sign, filled in
  will.py list                     open bounties, and who holds what
"""
import datetime, hashlib, json, os, pathlib, re, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
BOOK, REPO, OWNER = HERE / "will.jsonl", "patrickcampb3ll/lurch", "patrickcampb3ll"
ALL, STEP, REST, NOTICE = 10_000, 2_500, 90, 30
SIZES = {"small": 1, "medium": 5, "large": 25, "critical": 100}

def mark(line): return hashlib.sha256(line.encode()).hexdigest()
def day(d): return datetime.date.fromisoformat(d["date"])

class Book:
    """Everything the lines say, checked one by one as they are added."""
    def __init__(self, text=""):
        self.lines, self.entries, self.open, self.gone, self.ever = [], [], {}, set(), 0
        for line in text.splitlines(): self.add(line)

    def expire(self, today):
        # An ended bounty can still be earned for 30 days, so nobody loses work they had begun.
        self.open = {i: o for i, o in self.open.items() if o.get("until", today) >= today}

    def held(self): return [d for d in self.entries if d["kind"] == "pay" and d["line"] not in self.gone]
    def dug(self): return sum(d["plots"] for d in self.held())
    def promised(self): return sum(d["plots"] for d in self.open.values())
    def worth(self, size):
        # Counts what was ever earned and what is promised, so returned plots don't raise the price again.
        n = max(1, SIZES[size] >> ((self.ever + self.promised()) // STEP))
        return min(n, ALL - self.dug() - self.promised())

    def add(self, line):
        d, n = json.loads(line), len(self.lines) + 1
        def need(ok, why):
            if not ok: raise ValueError(f"line {n}: {why}")
        need(d["before"] == (mark(self.lines[-1]) if self.lines else ""), "doesn't follow the line before it, so something was changed")
        need(d["line"] == n, "has the wrong number")
        need(n == 1 or day(d) >= day(self.entries[-1]), "is dated before the line above it")
        self.expire(day(d))
        k = d["kind"]
        if k == "offer":
            need(d["issue"] not in self.open and all(e["issue"] != d["issue"] for e in self.held()), f"issue {d['issue']} already has a bounty")
            need(d["plots"] > 0, "no plots are left")
            need(d["plots"] == self.worth(d["size"]), "offers a wrong number of plots")
            self.open[d["issue"]] = d
        elif k == "withdraw":
            o = self.open.get(d["issue"])
            need(o and "until" not in o, f"issue {d['issue']} has no open bounty to end")
            o["until"] = day(d) + datetime.timedelta(days=NOTICE)
        elif k == "pay":
            o = self.open.pop(d["issue"], None)
            need(o, f"issue {d['issue']} has no open bounty")
            need(d["plots"] == o["plots"], f"pays {d['plots']} plots, but {o['plots']} were promised")
            need(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}", d["who"]), "isn't a GitHub name")
            need(d["who"].lower() != OWNER, "the founder can't earn from the contributors' part")
            self.ever += d["plots"]
        elif k == "return":
            old = next((e for e in self.held() if e["line"] == d["of"]), None)
            need(old, "returns plots that nobody holds")
            need((day(d) - day(old)).days <= REST, f"after {REST} days plots can't be taken back")
            self.gone.add(d["of"])
        else: need(False, "is of no known kind")
        self.lines.append(line); self.entries.append(d)
        return d

    def write(self, **d):
        return self.add(json.dumps({"line": len(self.lines) + 1, "date": datetime.date.today().isoformat(), **d,
                                    "before": mark(self.lines[-1]) if self.lines else ""}, ensure_ascii=False))

def claim(p):
    """The issue a merged pull request claims, or None if it claims nothing or may not."""
    body = p["body"] or ""
    m = re.search(r"Issue with the bounty:\*{0,2}\s*#(\d+)", body)
    ok = p.get("merged_at") and p["user"]["type"] == "User" and p["user"]["login"].lower() != OWNER
    return int(m[1]) if ok and m and re.search(r"\[x\] I claim the plots", body, re.I) else None

def earned(pr, issue):
    """Who earned it, from GitHub, or why nobody did."""
    r = subprocess.run(["gh", "api", f"repos/{REPO}/pulls/{pr}"], capture_output=True, text=True)
    if r.returncode: raise ValueError(f"GitHub doesn't show pull request {pr}")
    p = json.loads(r.stdout); body = p["body"] or ""
    if not p["merged_at"]: raise ValueError(f"pull request {pr} isn't merged")
    if p["user"]["type"] != "User": raise ValueError("a bot can't hold plots")
    if not re.search(r"\[x\] I claim the plots", body, re.I): raise ValueError("the box \"I claim the plots\" isn't ticked")
    if not re.search(rf"#{issue}\b", body): raise ValueError(f"it doesn't name issue {issue}")
    return p["user"]["login"]

def pct(n): return f"{n / 1000:g}%"
def plots(n): return f"{n} plot{'s' * (n != 1)}"

def main(a):
    text = BOOK.read_text() if BOOK.exists() else ""
    b = Book(text); do, a = (a[0] if a else ""), a[1:]
    num = lambda s: int(s.lstrip("#"))
    if do == "check":
        if a and not text.startswith(pathlib.Path(a[0]).read_text()): raise ValueError("an old line was changed or removed")
        print(f"The ledger is intact: {len(b.lines)} lines, {b.dug()} of {ALL} plots earned, {b.promised()} promised.")
    elif do == "offer":
        d = b.write(kind="offer", issue=num(a[0]), size=a[1], plots=b.worth(a[1])); print(f"Issue #{d['issue']} now pays {plots(d['plots'])}, {pct(d['plots'])} share.")
    elif do == "withdraw":
        b.write(kind="withdraw", issue=num(a[0])); print(f"The bounty on issue #{num(a[0])} ends in {NOTICE} days. Until then it can still be earned.")
    elif do == "pay":
        pr, issue = num(a[0]), num(a[1])
        if issue not in b.open: raise ValueError(f"issue {issue} has no open bounty")
        d = b.write(kind="pay", who=earned(pr, issue), pr=pr, issue=issue, plots=b.open[issue]["plots"])
        print(f"Line {d['line']}: @{d['who']} earned {plots(d['plots'])}, {pct(d['plots'])} share. Final on {day(d) + datetime.timedelta(days=REST)}.")
    elif do == "auto":
        # Run by GitHub when a pull request is merged, from what it said at that moment. Writes the receipt for its author.
        p = json.loads(pathlib.Path(os.environ["GITHUB_EVENT_PATH"]).read_text())["pull_request"]
        issue = claim(p); b.expire(datetime.date.today())
        if issue not in b.open: print("No bounty was claimed."); return
        d = b.write(kind="pay", who=p["user"]["login"], pr=p["number"], issue=issue, plots=b.open[issue]["plots"])
        f = mark(b.lines[-1])
        pathlib.Path(a[0]).write_text(f"@{d['who']}, you earned **{plots(d['plots'])}**, a {pct(d['plots'])} share, for #{issue}. It's line {d['line']} of the ledger, and final on {day(d) + datetime.timedelta(days=REST)}.\n\nKeep this receipt. It shows if anyone ever changes your line, or a line before it:\n\n    python3 estate/will.py receipt {d['line']} {f}\n")
        print(f"Line {d['line']} written.")
    elif do == "receipt":
        n = int(a[0])
        if not 0 < n <= len(b.lines) or mark(b.lines[n - 1]) != a[1].lower(): raise ValueError(f"line {n} is gone or was changed after this receipt was given")
        print(f"Line {n} is exactly as it was, and so is every line before it.")
    elif do == "return":
        if not a[1:]: raise ValueError("say why")
        b.write(kind="return", of=int(a[0]), why=" ".join(a[1:])); print(f"The plots of line {a[0]} went back.")
    elif do == "agreement":
        d = next((e for e in b.held() if e["line"] == int(a[0])), None)
        if not d: raise ValueError(f"line {a[0]} doesn't pay anyone")
        t = (HERE / "AGREEMENT.md").read_text()
        for k, v in {"who": d["who"], "plots": d["plots"], "share": pct(d["plots"]), "pr": d["pr"], "line": d["line"], "date": d["date"], "final": day(d) + datetime.timedelta(days=REST), "mark": mark(b.lines[d["line"] - 1])}.items(): t = t.replace("{" + k + "}", str(v))
        print(t); return
    elif do == "list":
        b.expire(datetime.date.today())
        for i, o in sorted(b.open.items()): print(f"#{i}  open  {plots(o['plots'])}  {pct(o['plots'])}")
        by = {}
        for d in b.held(): by[d["who"]] = by.get(d["who"], 0) + d["plots"]
        for who, n in sorted(by.items(), key=lambda x: (-x[1], x[0])): print(f"@{who}  {plots(n)}  {pct(n)}")
    else: print(__doc__); return
    new = "".join(l + "\n" for l in b.lines)
    if new != text: BOOK.write_text(new)

if __name__ == "__main__":
    try: main(sys.argv[1:])
    except (ValueError, KeyError, IndexError) as e: sys.exit(f"Refused: {e if isinstance(e, ValueError) else 'something is missing or misspelled. Run it alone to see how.'}")
