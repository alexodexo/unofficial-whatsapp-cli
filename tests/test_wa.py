"""Tests against a fake wacli. Run: python3 tests/test_wa.py"""
import contextlib, importlib.util, io, json, os, shutil, subprocess, sys, tempfile, unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
ACME, MOM, STUDIO, LENA = "1@g.us", "2@s.whatsapp.net", "3@g.us", "4@s.whatsapp.net"


class Base(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.home)
        (self.home / "bin").mkdir()
        shutil.copy(ROOT / "tests/fake_wacli", self.home / "bin/wacli")
        self.env = {**os.environ, "HOME": str(self.home), "PATH": f"{self.home}/bin:{os.environ['PATH']}"}
        self.config = self.home / ".config/wa/config.json"

    def write(self, text=None, **c):
        self.config.parent.mkdir(parents=True, exist_ok=True)
        self.config.write_text(text if text is not None else json.dumps(
            {"mode": "selected", "share_words": [], "block_words": [], "shared": {}, "blocked": {}, "write": {}, **c}))

    def wa(self, *args):
        p = subprocess.run([sys.executable, str(ROOT / "wa"), *args], capture_output=True, text=True, env=self.env, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout + p.stderr

    def log(self):
        f = self.home / "bin/log"
        return [json.loads(x) for x in f.read_text().splitlines()] if f.exists() else []


class Reading(Base):
    def test_nothing_shared_by_default(self):
        self.assertNotEqual(self.wa("read", "Mom")[0], 0)
        for command in (("latest",), ("search", "x"), ("chats",)):
            self.assertNotIn("PRIVATE", self.wa(*command)[1])
        self.assertFalse([x for x in self.log() if x[2] == "messages"])

    def test_broken_config_stops_everything(self):
        for text in ("{", "[]", '{"mode": "all"}', '{"mode":"x","share_words":[],"block_words":[],"shared":{},"blocked":{}}'):
            self.write(text)
            self.assertNotEqual(self.wa("read", ACME)[0], 0, text)
        self.write(share_words=[""])
        self.assertNotEqual(self.wa("chats")[0], 0)
        self.assertEqual(self.log(), [])

    def test_legacy_config(self):
        self.write(shared={})
        self.config.rename(self.config.with_name("freigaben.json")).write_text(json.dumps({LENA: "Lena"}))
        self.assertIn("Lena Hoffmann", self.wa("chats")[1])

    def test_unshared_chat_is_refused(self):
        self.write(shared={ACME: "Acme"})
        for x in ("Mom", MOM, "Fam"):
            code, out = self.wa("read", x)
            self.assertNotEqual(code, 0); self.assertNotIn(MOM, out)

    def test_read_filters(self):
        self.write(shared={LENA: "Lena"})
        code, out = self.wa("read", "lena")
        self.assertEqual(code, 0, out); self.assertIn("Lena Hoffmann: hello", out); self.assertNotIn("WARNING", out)
        for x in ("PRIVATE", "DELETED", "\x1b"):
            self.assertNotIn(x, out)
        self.assertNotIn("id=", out)
        for command in (("read", "lena"), ("latest",), ("search", "hello")):
            self.assertIn("[id=x] hello", self.wa(*command, "--ids")[1])
        self.env["NO_SYNC"] = "1"
        self.assertIn("WARNING", self.wa("read", "lena")[1])

    def test_status_survives_a_busy_check(self):
        (self.home / "bin/busy").touch()
        self.assertEqual(self.wa("status")[0], 0)
        self.env["NO_SYNC"] = "1"
        self.assertNotEqual(self.wa("status")[0], 0)

    def test_latest_and_search_only_shared(self):
        self.write(share_words=["Acme"])
        for command in (("latest",), ("latest", "--limit", "1"), ("search", "--", "--chat=2")):
            code, out = self.wa(*command)
            self.assertEqual(code, 0, out); self.assertNotIn("PRIVATE", out)
        asked = {x[x.index("--chat") + 1] for x in self.log() if x[2] == "messages"}
        self.assertEqual(asked, {ACME, STUDIO, "10@s.whatsapp.net"})

    def test_error_reveals_nothing(self):
        self.write(shared={ACME: "Acme"})
        code, out = self.wa("search", "BROKEN")
        self.assertNotEqual(code, 0); self.assertNotIn("Mom", out)

    def test_dates_are_local(self):
        self.write(shared={ACME: "Acme"}); self.env["TZ"] = "Asia/Bangkok"
        self.wa("read", ACME, "--since", "2026-12-20", "--until", "2026-12-20")
        x = next(x for x in self.log() if x[2] == "messages")
        self.assertEqual(x[x.index("--after") + 1], "2026-12-19T23:59:59+07:00")
        self.assertEqual(x[x.index("--before") + 1], "2026-12-21T00:00:00+07:00")

    def test_media(self):
        self.write(shared={LENA: "Lena"})
        code, out = self.wa("media", "Lena", "AB1")
        self.assertEqual(code, 0, out); self.assertNotIn("Sent audio", out)
        f = Path(out.splitlines()[-1])
        self.assertEqual((f.name, f.read_text(), f.stat().st_mode & 0o777), ("audio.ogg", "sound", 0o600))
        os.utime(f.parent, (1, 1))
        for bad in (("Mom", "AB1"), ("Lena", "FOREIGN"), ("Lena", "GONE"), ("Lena", "../x")):
            self.assertNotEqual(self.wa("media", *bad)[0], 0, bad)
        self.assertFalse(f.exists(), "old media must be removed")
        self.assertEqual(sum(x[2:4] == ["media", "download"] for x in self.log()), 1)
        self.env["EXPIRED"] = "1"
        self.assertNotEqual(self.wa("media", "Lena", "AB2")[0], 0)

    def test_send_needs_write_access(self):
        self.write(mode="all", share_words=["Acme"], shared={LENA: "Lena"}, write={LENA: "Lena", MOM: "Mom"}, blocked={MOM: "Mom"})
        for chat in ("Acme Website", "Tom Berger", "Mom", MOM):
            self.assertNotEqual(self.wa("send", chat, "hi")[0], 0, chat)
        self.assertNotEqual(self.wa("send", "Lena", " ")[0], 0)
        self.env["NO_SYNC"] = "1"
        self.assertNotEqual(self.wa("send", "Lena", "hi")[0], 0)
        del self.env["NO_SYNC"]
        sent = lambda: [x for x in self.log() if "send" in x]
        self.assertEqual(sent(), [])
        code, out = self.wa("send", "Lena", "--", "--to=2@s.whatsapp.net")
        self.assertEqual(code, 0, out)
        self.assertEqual(sent(), [["--json", "send", "text", f"--to={LENA}", "--message=--to=2@s.whatsapp.net", "--no-preview"]])
        (self.home / "bin/log").unlink()
        ogg, png, webp, secret = (self.home / n for n in ("a.ogg", "b.png", "c.webp", ".ssh/id"))
        secret.parent.mkdir()
        for f in (png, webp, secret): f.write_bytes(b"x")
        ogg.write_bytes(b"OggS" + b"\0" * 24 + b"OpusHead" + b"OggS\0\0" + (48000 * 7).to_bytes(8, "little"))
        for bad in (("--file", str(secret)), ("--file", "/nope"), ("hi", "--file", str(ogg)), ("Q?", "--poll", "one"), ("hi", "--reply-to", "FOREIGN"), ("--poll", "a", "b")):
            self.assertNotEqual(self.wa("send", "Lena", *bad)[0], 0, bad)
        self.assertEqual(sent(), [])
        for good in (("Look", "--file", str(png)), ("--file", str(png), "--document"), ("--file", str(ogg)), ("--file", str(webp)), ("Yes", "--reply-to", "AB1"),
                     ("Here", "--location", "51.5", "-0.1"), ("--location", "1", "2"), ("--contact", "Jane", "+15550100"), ("Lunch?", "--poll", "Pizza", "Sushi")):
            code, out = self.wa("send", "Lena", *good)
            self.assertEqual(code, 0, (good, out))
        self.assertEqual(self.wa("react", "Lena", "AB1", "👍")[0], 0)
        self.assertEqual([x[2] for x in sent()], ["file", "file", "voice", "sticker", "text", "location", "location", "contact", "poll", "react"])
        self.assertTrue(all(x[3] == f"--to={LENA}" for x in sent()))
        self.assertIn("--seconds=7", sent()[2]); self.assertIn("--longitude=-0.1", sent()[5]); self.assertIn(f"--sender={LENA}", sent()[9])
        self.env["SEND_FAILS"] = "1"
        code, out = self.wa("send", "Lena", "hi")
        self.assertNotEqual(code, 0); self.assertIn("may still have gone out", out)

    def test_app_commands_need_the_app(self):
        for action in ("avatar", "state", "change", "status", "start-sync", "install-skill"):
            code, out = self.wa("app", action)
            self.assertNotEqual(code, 0); self.assertNotIn("Mom", out)
        self.assertEqual(self.log(), []); self.assertFalse(self.config.exists())


class Sharing(Base):
    def setUp(self):
        super().setUp()
        loader = SourceFileLoader("wa_module", str(ROOT / "wa"))
        with mock.patch.dict(os.environ, self.env, clear=True):
            self.m = importlib.util.module_from_spec(importlib.util.spec_from_loader("wa_module", loader))
            loader.exec_module(self.m)

    def shared(self):
        return {c["name"] for c in self.m.state()["chats"] if c["shared"]}

    def change(self, **c):
        self.m.apply_change(c)
        return self.shared()

    def test_words_modes_and_choices(self):
        acme = {"Acme Website", "Acme x Studio Nord", "Sara Acme"}
        self.assertEqual(self.shared(), set())
        self.assertEqual(self.change(op="words", share_words=["acme", " acme "], block_words=[]), acme)
        self.assertEqual(self.config.stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.change(op="words", share_words=["acme"], block_words=["Nord"]), acme - {"Acme x Studio Nord"})
        self.assertEqual(self.change(op="move", id=STUDIO, shared=True), acme)
        self.assertEqual(self.change(op="move", id=ACME, shared=False), acme - {"Acme Website"})
        everything = self.change(op="mode", mode="all")
        self.assertIn("Mom", everything); self.assertNotIn("Nord Office", everything); self.assertNotIn("Acme Website", everything)
        self.assertNotIn("News", everything)

    def test_moving_back_leaves_no_trace(self):
        self.change(op="move", id=MOM, shared=True)
        self.change(op="move", id=MOM, shared=False)
        c = json.loads(self.config.read_text())
        self.assertEqual((c["shared"], c["blocked"]), ({}, {}))

    def test_write_access(self):
        writers = lambda: {c["name"] for c in self.m.state()["chats"] if c["write"]}
        self.change(op="mode", mode="all")
        self.assertEqual(writers(), set())
        self.change(op="write", id=LENA, write=True)
        self.assertEqual(writers(), {"Lena Hoffmann"})
        self.change(op="words", share_words=[], block_words=["Lena"])
        self.assertEqual(writers(), set(), "blocking must end write access")
        with self.assertRaises(SystemExit):
            self.change(op="write", id=LENA, write=True)
        self.change(op="words", share_words=[], block_words=[])
        self.change(op="move", id=LENA, shared=False)
        self.change(op="move", id=LENA, shared=True)
        self.assertEqual(writers(), set(), "sharing again must start read-only")

    def test_config_from_0_2(self):
        self.write(shared={LENA: "Lena"})
        c = json.loads(self.config.read_text()); del c["write"]; self.config.write_text(json.dumps(c))
        self.assertEqual(self.shared(), {"Lena Hoffmann"})

    def test_avatar(self):
        self.assertEqual(self.m.avatar(MOM), "")
        self.assertEqual(self.m.avatar(MOM), "")
        self.assertEqual(len(self.log()), 1, "a missing picture must be remembered")
        with mock.patch.object(self.m, "fetch_avatar", lambda jid, target: bool(target.write_bytes(b"jpg"))):
            self.assertEqual(Path(self.m.avatar(LENA)).read_bytes(), b"jpg")
        with mock.patch.object(self.m, "fetch_avatar", lambda jid, target: None):
            self.assertEqual(self.m.avatar(ACME), "")
        self.assertEqual(len(list(self.m.AVATAR_DIR.iterdir())), 2)
        with self.assertRaises(SystemExit):
            self.m.avatar("--preview@g.us x")

    def test_transcribe(self):
        self.write(shared={LENA: "Lena"})
        real, calls, status = subprocess.run, [], ["200"]
        def run(cmd, **k):
            if cmd[0] != "/usr/bin/curl":
                return real(cmd, **{**k, "env": self.env})
            calls.append((cmd, k))
            return subprocess.CompletedProcess(cmd, 0, json.dumps({"results": {"utterances": [{"start": 61.2, "speaker": 0, "transcript": "Hallo"}]}}) + "\n" + status[0], "")
        out = io.StringIO()
        with mock.patch.object(self.m.subprocess, "run", run), mock.patch.dict(os.environ, {"DEEPGRAM_API_KEY": "KEY"}), contextlib.redirect_stdout(out):
            ask = lambda **k: self.m.cmd_transcribe(mock.Mock(**{**dict(chat=None, id=[], file=None, language=None, json=False), **k}))
            ask(chat="Lena", id=["AB1"])
            self.assertIn("[01:01] Hallo", out.getvalue())
            memo, secret = self.home / "Memo.M4A", self.home / ".ssh/id"
            secret.parent.mkdir()
            for f in (memo, secret): f.write_bytes(b"x")
            ask(file=[str(memo)], language="de")
            self.assertIn("Memo.M4A\n    [01:01] Hallo", out.getvalue()); self.assertIn("language=de", calls[1][0][-1])
            self.assertIn("audio/mp4", calls[1][1]["input"])
            for source in (dict(file=[str(memo)]), dict(chat="Lena", id=["AB1"])):
                raw = io.StringIO()
                with contextlib.redirect_stdout(raw): ask(**source, json=True)
                self.assertIn("utterances", json.loads(raw.getvalue())["results"])
            for bad in (dict(), dict(chat="Lena", file=[str(memo)]), dict(file=[str(memo), str(secret)]), dict(file=["/nope"]), dict(chat="Mom")):
                with self.assertRaises(SystemExit): ask(**bad)
            self.assertEqual(len(calls), 4, "nothing may be uploaded after a refusal")
            status[0] = "401"
            with self.assertRaisesRegex(SystemExit, "key"): ask(file=[str(memo)])
        self.assertNotIn("KEY", " ".join(calls[0][0])); self.assertIn("Token KEY", calls[0][1]["input"])
        self.assertIn("https://api.eu.deepgram.com", calls[0][0][-1]); self.assertIn("mip_opt_out=true", calls[0][0][-1])

    def test_word_matching(self):
        for name, hit in (("Dev ACME-Solution", True), ("acme_team", True), ("Team_ACME", True), ("ACME2", True), ("xacme", False), ("Mom", False)):
            self.assertEqual(bool(self.m.matching_word(["ACME"], name)), hit, name)
        self.assertEqual(self.m.matching_word(["a.c"], "abc"), None)

    def test_invalid_change_is_refused(self):
        for c in (dict(op="mode", mode="x"), dict(op="words", share_words=["a"], block_words=[]), dict(op="move", id="99@g.us", shared=True), dict(op="x")):
            with self.assertRaises(SystemExit):
                self.m.apply_change(c)
        self.assertFalse(self.config.exists())


if __name__ == "__main__":
    unittest.main()
