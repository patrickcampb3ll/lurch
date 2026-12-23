import json, unittest, will
from unittest import mock

def text(b): return "".join(l + "\n" for l in b.lines)
def offer(b, i, size): return b.write(kind="offer", issue=i, size=size, plots=b.worth(size))
def pay(b, i, who="ann"): return b.write(kind="pay", who=who, pr=1000 + i, issue=i, plots=b.open[i]["plots"])

class T(unittest.TestCase):
    def test_what_was_promised_is_paid(self):
        b = will.Book(); offer(b, 1, "critical")
        for i in range(2, 30): offer(b, i, "critical"); pay(b, i)
        self.assertLess(b.worth("critical"), 100)       # new ones are worth less by now
        self.assertEqual(pay(b, 1)["plots"], 100)       # the old promise holds
        will.Book(text(b))
    def test_never_more_than_all(self):
        b, i = will.Book(), 0
        while b.worth("critical") > 0: i += 1; offer(b, i, "critical")
        self.assertEqual(b.promised(), will.ALL)
        with self.assertRaises(ValueError): offer(b, i + 1, "small")
    def test_changes_show(self):
        b = will.Book(); offer(b, 1, "medium"); pay(b, 1); offer(b, 2, "small"); t = text(b)
        for bad in (t.replace("ann", "eve"), t.split("\n", 1)[1], t.replace('"plots": 5', '"plots": 50')):
            with self.assertRaises(ValueError): will.Book(bad)
    def test_refusals(self):
        b = will.Book(); offer(b, 1, "small")
        with self.assertRaises(ValueError): offer(b, 1, "small")
        with self.assertRaises(ValueError): pay(b, 1, "PatrickCampb3ll")
        b = will.Book(); offer(b, 1, "small"); pay(b, 1)
        with self.assertRaises(ValueError): b.write(kind="pay", who="bob", pr=5, issue=1, plots=1)
    def test_returns(self):
        b = will.Book(); offer(b, 1, "medium"); pay(b, 1); b.write(kind="return", of=2, why="faulty")
        self.assertEqual(b.dug(), 0); offer(b, 1, "medium")
        with self.assertRaises(ValueError): b.write(kind="return", of=2, why="twice")
        b = will.Book()
        real = will.datetime.date
        with mock.patch.object(will, "datetime", mock.Mock(date=mock.Mock(today=lambda: real(2020, 1, 1), fromisoformat=real.fromisoformat))):
            offer(b, 1, "small"); pay(b, 1)
        with self.assertRaises(ValueError): b.write(kind="return", of=2, why="too late")
    def test_ended_bounties_can_be_earned_for_30_days(self):
        import datetime
        real = datetime.date
        def on(d): return mock.patch.object(will, "datetime", mock.Mock(date=mock.Mock(today=lambda: d, fromisoformat=real.fromisoformat), timedelta=datetime.timedelta))
        for days, ok in ((30, True), (31, False)):
            b = will.Book()
            with on(real(2027, 1, 1)): offer(b, 1, "small"); b.write(kind="withdraw", issue=1)
            with on(real(2027, 1, 1) + datetime.timedelta(days=days)):
                if ok: pay(b, 1)
                else:
                    with self.assertRaises(ValueError): b.write(kind="pay", who="ann", pr=2, issue=1, plots=1)
            will.Book(text(b))
    def test_github_pays_by_itself(self):
        import pathlib, tempfile, os, io, contextlib
        T = pathlib.Path(tempfile.mkdtemp()); b = will.Book(); offer(b, 7, "medium"); offer(b, 8, "critical")
        ok = {"number": 9, "merged_at": "x", "user": {"type": "User", "login": "ann"}, "body": "also #8\n**Issue with the bounty:** #7\n- [x] I claim the plots."}
        def run(book, **c):
            (T / "e").write_text(json.dumps({"pull_request": {**ok, **c}})); (T / "book").write_text(book)
            with mock.patch.object(will, "BOOK", T / "book"), mock.patch.dict(os.environ, GITHUB_EVENT_PATH=str(T / "e")), contextlib.redirect_stdout(io.StringIO()): will.main(["auto", str(T / "r")])
            return (T / "book").read_text()
        for c in ({"merged_at": None}, {"user": {"type": "Bot", "login": "x"}}, {"user": {"type": "User", "login": will.OWNER}}, {"body": None}, {"body": "#7 [x] I claim the plots"}):
            self.assertEqual(run(text(b), **c), text(b), c)
        paid = run(text(b)); d = will.Book(paid).held()
        self.assertEqual([(x["who"], x["issue"], x["plots"]) for x in d], [("ann", 7, 5)])
        self.assertEqual(run(paid), paid)       # never twice
        line, f = (T / "r").read_text().split("receipt ")[1].split()
        with mock.patch.object(will, "BOOK", T / "book"), contextlib.redirect_stdout(io.StringIO()):
            will.main(["receipt", line, f])
            (T / "book").write_text(text(will.Book()))      # the owner starts over
            with self.assertRaises(ValueError): will.main(["receipt", line, f])
    def test_github(self):
        ok = {"merged_at": "x", "user": {"type": "User", "login": "ann"}, "body": "Issue with the bounty: #7\n- [x] I claim the plots."}
        def ask(**c):
            with mock.patch.object(will.subprocess, "run", return_value=mock.Mock(returncode=0, stdout=json.dumps({**ok, **c}))): return will.earned(9, 7)
        self.assertEqual(ask(), "ann")
        for bad in ({"merged_at": None}, {"user": {"type": "Bot", "login": "x"}}, {"body": None}, {"body": "#7 - [ ] I claim the plots"}, {"body": "#77 [x] I claim the plots"}):
            with self.assertRaises(ValueError, msg=bad): ask(**bad)
if __name__ == "__main__": unittest.main()
