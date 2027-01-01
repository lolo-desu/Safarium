#!/usr/bin/env python3
"""Unit tests for Scripts/vdesktop_ctl.py and Scripts/cleanup_vdesktop.sh.

Covers:
1. All 23 CLI subcommands (parser completeness, flags, dispatch routing, error handling)
   with subprocess/helper calls mocked so no real GUI apps or uid 501 session are touched.
2. INV-023 safety guard (uid == 501 / MILO_UID immediate abort).
3. B11 optimizations:
   - ensure_helper_built() mtime cache hit behavior & speedup vs cold sha/stat check.
   - SWIFT_HELPER_SOURCE uses AXUIElementCopyMultipleAttributeValues and passes `swiftc -typecheck`.
"""
from __future__ import annotations

import hashlib
import io
import json
import os
import plistlib
import pwd
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

PROJECT_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = PROJECT_ROOT / "Scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import vdesktop_ctl  # noqa: E402


ALL_23_SUBCOMMANDS = (
    "status",
    "ensure",
    "launch",
    "windows",
    "resize",
    "focus",
    "unfocus",
    "appearance",
    "menu",
    "dump-ax",
    "click-ax",
    "click-pt",
    "move-pt",
    "scroll-pt",
    "type-text",
    "key",
    "capture",
    "capture-pair",
    "quit",
    "close-window",
    "run",
    "safari-sync",
    "http-server",
)


def _fake_passwd(uid: int, name: str = "safaritest") -> pwd.struct_passwd:
    return pwd.struct_passwd((name, "*", uid, 20, "Test User", f"/Users/{name}", "/bin/zsh"))


class ParserTests(unittest.TestCase):
    def setUp(self) -> None:
        self.parser = vdesktop_ctl.build_parser()

    def test_all_23_subcommands_registered(self) -> None:
        subparsers = [
            action for action in self.parser._actions
            if getattr(action, "choices", None) and isinstance(action.choices, dict)
        ]
        self.assertEqual(len(subparsers), 1)
        registered = set(subparsers[0].choices.keys())
        self.assertEqual(len(ALL_23_SUBCOMMANDS), 23)
        self.assertEqual(registered, set(ALL_23_SUBCOMMANDS))

    def test_valid_flags_for_all_23_subcommands(self) -> None:
        cases = [
            (["status"], {"cmd": "status"}),
            (["ensure"], {"cmd": "ensure"}),
            (["unfocus"], {"cmd": "unfocus"}),
            (
                ["launch", "Safarium", "--url", "http://127.0.0.1:18765/", "--width", "1280", "--height", "800",
                 "--x", "50", "--y", "60", "--env", "FOO=1", "--env", "BAR=2", "--fresh", "--wait", "5.5"],
                {"cmd": "launch", "app": "Safarium", "url": "http://127.0.0.1:18765/", "width": 1280, "height": 800,
                 "x": 50, "y": 60, "env": ["FOO=1", "BAR=2"], "fresh": True, "wait": 5.5},
            ),
            (["windows", "--app", "Safari"], {"cmd": "windows", "app": "Safari"}),
            (
                ["resize", "Safarium", "1200", "720", "--x", "10", "--y", "20", "--title", "Start"],
                {"cmd": "resize", "app": "Safarium", "width": 1200, "height": 720, "x": 10, "y": 20, "title": "Start"},
            ),
            (["focus", "Safarium", "--title", "Main"], {"cmd": "focus", "app": "Safarium", "title": "Main"}),
            (["close-window", "Safarium", "--title", "Main"], {"cmd": "close-window", "app": "Safarium", "title": "Main"}),
            (["appearance", "dark"], {"cmd": "appearance", "mode": "dark"}),
            (["menu", "Safarium", "File", "New Tab", "Sub"], {"cmd": "menu", "app": "Safarium", "menu": "File", "item": "New Tab", "subitem": "Sub"}),
            (["dump-ax", "Safarium", "--title", "Win", "--depth", "4"], {"cmd": "dump-ax", "app": "Safarium", "title": "Win", "depth": 4}),
            (["click-ax", "Safarium", "Reload", "--title", "Win", "--role", "AXButton"], {"cmd": "click-ax", "app": "Safarium", "query": "Reload", "title": "Win", "role": "AXButton"}),
            (["click-pt", "Safarium", "120.5", "45.25", "--title", "Win", "--clicks", "2"], {"cmd": "click-pt", "app": "Safarium", "win_x": 120.5, "win_y": 45.25, "title": "Win", "clicks": 2}),
            (["move-pt", "Safarium", "10.0", "20.0", "--title", "Win"], {"cmd": "move-pt", "app": "Safarium", "win_x": 10.0, "win_y": 20.0, "title": "Win"}),
            (["scroll-pt", "Safarium", "300", "400", "-180", "--steps", "12", "--title", "Win"], {"cmd": "scroll-pt", "app": "Safarium", "win_x": 300.0, "win_y": 400.0, "delta_px": -180, "steps": 12, "title": "Win"}),
            (["type-text", "Safarium", "hello", "--keycodes"], {"cmd": "type-text", "app": "Safarium", "text": "hello", "keycodes": True}),
            (["key", "Safarium", "t", "--cmd", "--shift", "--opt", "--ctrl"], {"cmd": "key", "app": "Safarium", "keyname": "t", "mod_cmd": True, "mod_shift": True, "mod_opt": True, "mod_ctrl": True}),
            (
                ["capture", "/tmp/out.png", "--app", "Safarium", "--wid", "42", "--title", "Win", "--state", "active", "--full-screen", "--shadow"],
                {"cmd": "capture", "output": "/tmp/out.png", "app": "Safarium", "wid": 42, "title": "Win", "state": "active", "full_screen": True, "shadow": True},
            ),
            (
                ["capture-pair", "Safarium", "/tmp/a.png", "/tmp/i.png", "--wid", "99", "--title", "Win", "--shadow"],
                {"cmd": "capture-pair", "app": "Safarium", "active_out": "/tmp/a.png", "inactive_out": "/tmp/i.png", "wid": 99, "title": "Win", "shadow": True},
            ),
            (["quit", "Safarium"], {"cmd": "quit", "app": "Safarium"}),
            (["run", "--", "echo", "ok"], {"cmd": "run", "command": ["--", "echo", "ok"]}),
            (["safari-sync", "--plist", "/tmp/Bookmarks.plist"], {"cmd": "safari-sync", "plist": "/tmp/Bookmarks.plist"}),
            (["http-server", "start", "--port", "19000"], {"cmd": "http-server", "action": "start", "port": 19000}),
        ]
        for argv, expected in cases:
            with self.subTest(argv=argv):
                ns = self.parser.parse_args(argv)
                for key, val in expected.items():
                    self.assertEqual(getattr(ns, key), val)

    def test_invalid_arguments_raise_system_exit(self) -> None:
        bad_argvs = [
            [],
            ["nonexistent-cmd"],
            ["appearance", "sepia"],
            ["capture", "/tmp/out.png", "--state", "bogus"],
            ["http-server", "restart"],
            ["launch", "Safarium", "--width", "not-an-int"],
            ["resize", "Safarium", "100"],
            ["key", "Safarium"],
        ]
        for argv in bad_argvs:
            with self.subTest(argv=argv):
                with mock.patch("sys.stderr", new_callable=io.StringIO):
                    with self.assertRaises(SystemExit) as cm:
                        self.parser.parse_args(argv)
                    self.assertEqual(cm.exception.code, 2)


class SafetyGuardTests(unittest.TestCase):
    """INV-023: uid == 501 (milo) safety guard aborts immediately."""

    def test_get_vuser_uid_aborts_on_milo_uid_501(self) -> None:
        with mock.patch.object(vdesktop_ctl.pwd, "getpwnam", return_value=_fake_passwd(501, "milo")):
            with self.assertRaises(SystemExit) as cm:
                vdesktop_ctl.get_vuser_uid()
            self.assertIn("FATAL SAFETY GUARD", str(cm.exception))
            self.assertIn("501", str(cm.exception))

    def test_get_vuser_uid_aborts_when_user_missing(self) -> None:
        with mock.patch.object(vdesktop_ctl.pwd, "getpwnam", side_effect=KeyError("safaritest")):
            with self.assertRaises(SystemExit) as cm:
                vdesktop_ctl.get_vuser_uid()
            self.assertIn("does not exist", str(cm.exception))

    def test_get_vuser_uid_accepts_non_501_uid(self) -> None:
        with mock.patch.object(vdesktop_ctl.pwd, "getpwnam", return_value=_fake_passwd(502)):
            self.assertEqual(vdesktop_ctl.get_vuser_uid(), 502)

    def test_main_aborts_immediately_if_vuser_resolves_to_501(self) -> None:
        for argv in (["vdesktop_ctl.py", "status"], ["vdesktop_ctl.py", "quit", "Safarium"]):
            with self.subTest(argv=argv):
                with mock.patch.object(vdesktop_ctl.pwd, "getpwnam", return_value=_fake_passwd(501, "milo")), \
                     mock.patch.object(vdesktop_ctl.subprocess, "run") as mock_run, \
                     mock.patch.object(sys, "argv", argv):
                    with self.assertRaises(SystemExit) as cm:
                        vdesktop_ctl.main()
                    self.assertIn("501", str(cm.exception))
                    mock_run.assert_not_called()

    def test_cleanup_script_syntax_and_milo_guard(self) -> None:
        cleanup_path = SCRIPTS_DIR / "cleanup_vdesktop.sh"
        self.assertTrue(cleanup_path.is_file())
        res = subprocess.run(["bash", "-n", str(cleanup_path)], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, msg=res.stderr)
        text = cleanup_path.read_text(encoding="utf-8")
        self.assertIn('MILO_UID="501"', text)
        self.assertIn("-lt 502", text)
        self.assertIn("FATAL SAFETY GUARD", text)


class DispatchRoutingTests(unittest.TestCase):
    """Test main() dispatch routing & error handling across all 23 subcommands."""

    def _run_main(self, argv: list[str], *, live: bool = True, milo_ok: bool = True,
                  helper_return: dict | None = None, helper_side_effect=None):
        stdout = io.StringIO()
        with mock.patch.object(sys, "argv", ["vdesktop_ctl.py", *argv]), \
             mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "vdesktop_session_live", return_value=live), \
             mock.patch.object(vdesktop_ctl, "rfb_wake_session") as mock_wake, \
             mock.patch.object(vdesktop_ctl, "check_milo_untouched", return_value=milo_ok), \
             mock.patch.object(vdesktop_ctl, "run_helper_in_vdesktop",
                               return_value=helper_return if helper_return is not None else {"ok": True},
                               side_effect=helper_side_effect) as mock_helper, \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=0)) as mock_subproc, \
             mock.patch.object(vdesktop_ctl, "capture_window", return_value={"ok": True, "wid": 77}) as mock_cap, \
             mock.patch.object(vdesktop_ctl, "sync_safari_to_safarium", return_value={"ok": True, "favorites_count": 3}) as mock_sync, \
             mock.patch.object(vdesktop_ctl, "manage_http_server", return_value={"ok": True, "port": 18765}) as mock_http, \
             mock.patch.object(vdesktop_ctl.time, "sleep"), \
             redirect_stdout(stdout):
            vdesktop_ctl.main()
        return {
            "stdout": stdout.getvalue(),
            "wake": mock_wake,
            "helper": mock_helper,
            "subproc": mock_subproc,
            "capture": mock_cap,
            "sync": mock_sync,
            "http": mock_http,
        }

    def test_status_live_and_offline(self) -> None:
        r_live = self._run_main(["status"], live=True, helper_return={"uid": 502, "login_done": True})
        data_live = json.loads(r_live["stdout"])
        self.assertTrue(data_live["milo_on_console"])
        self.assertTrue(data_live["vdesktop_live"])
        self.assertEqual(data_live["vdesktop"]["uid"], 502)
        r_live["helper"].assert_called_once_with("session")
        r_live["wake"].assert_not_called()

        r_off = self._run_main(["status"], live=False)
        data_off = json.loads(r_off["stdout"])
        self.assertFalse(data_off["vdesktop_live"])
        self.assertIsNone(data_off["vdesktop"])
        r_off["helper"].assert_not_called()

    def test_ensure_exit_codes_and_wake(self) -> None:
        with self.assertRaises(SystemExit) as cm:
            self._run_main(["ensure"], live=True, milo_ok=True)
        self.assertEqual(cm.exception.code, 0)

        with mock.patch.object(sys, "argv", ["vdesktop_ctl.py", "ensure"]), \
             mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "vdesktop_session_live", side_effect=[False, True]), \
             mock.patch.object(vdesktop_ctl, "rfb_wake_session") as mock_wake, \
             mock.patch.object(vdesktop_ctl, "check_milo_untouched", return_value=True), \
             redirect_stdout(io.StringIO()):
            with self.assertRaises(SystemExit) as cm2:
                vdesktop_ctl.main()
            self.assertEqual(cm2.exception.code, 0)
            mock_wake.assert_called_once()

        with self.assertRaises(SystemExit) as cm3:
            self._run_main(["ensure"], live=False, milo_ok=True)
        self.assertEqual(cm3.exception.code, 1)

    def test_simple_helper_subcommands(self) -> None:
        cases = [
            (["windows"], ("windows", "")),
            (["windows", "--app", "Safari"], ("windows", "Safari")),
            (["focus", "/Applications/Safarium.app", "--title", "Tab"], ("activate", "Safarium", "Tab")),
            (["unfocus"], ("activate", "Finder", "")),
            (["close-window", "Safarium", "--title", "Tab"], ("close-window", "Safarium", "Tab")),
            (["resize", "Safarium", "1280", "720", "--x", "10", "--y", "20", "--title", "T"],
             ("resize", "Safarium", "10", "20", "1280", "720", "T")),
            (["menu", "Safarium", "File", "New Tab", "Sub"], ("menu", "Safarium", "File", "New Tab", "Sub")),
            (["dump-ax", "Safarium", "--title", "W", "--depth", "4"], ("dump-ax", "Safarium", "W", "4")),
            (["click-ax", "Safarium", "Reload", "--title", "W", "--role", "AXButton"],
             ("click-ax", "Safarium", "Reload", "W", "AXButton")),
            (["click-pt", "Safarium", "50", "80", "--title", "W", "--clicks", "2"],
             ("click-pt", "Safarium", "50.0", "80.0", "W", "2")),
            (["move-pt", "Safarium", "12.5", "34.5", "--title", "W"],
             ("move-pt", "Safarium", "12.5", "34.5", "W")),
            (["scroll-pt", "Safarium", "100", "200", "-240", "--steps", "10", "--title", "W"],
             ("scroll-pt", "Safarium", "100.0", "200.0", "-240", "10", "W")),
        ]
        for argv, expected_args in cases:
            with self.subTest(argv=argv):
                r = self._run_main(argv)
                r["helper"].assert_called_once_with(*expected_args)
                self.assertEqual(json.loads(r["stdout"]), {"ok": True})

    def test_non_status_subcommand_wakes_offline_vdesktop(self) -> None:
        r = self._run_main(["unfocus"], live=False)
        r["wake"].assert_called_once()
        r["helper"].assert_called_once_with("activate", "Finder", "")

    def test_appearance_dark_and_light(self) -> None:
        r_dark = self._run_main(["appearance", "dark"])
        self.assertEqual(json.loads(r_dark["stdout"])["appearance"], "dark")
        self.assertEqual(r_dark["subproc"].call_count, 2)
        self.assertIn("AppleInterfaceStyle", r_dark["subproc"].call_args_list[0].args[0])
        r_dark["helper"].assert_called_once_with("notify-theme", as_root=False)

        r_light = self._run_main(["appearance", "light"])
        self.assertEqual(json.loads(r_light["stdout"])["appearance"], "light")
        self.assertIn("delete", r_light["subproc"].call_args_list[0].args[0])
        r_light["helper"].assert_called_once_with("notify-theme", as_root=False)

    def test_type_text_keycodes_vs_pasteboard(self) -> None:
        r_kc = self._run_main(["type-text", "Safarium", "abc 123", "--keycodes"])
        r_kc["helper"].assert_called_once_with("type-ascii", "Safarium", "abc 123")
        r_kc["subproc"].assert_not_called()

        # Non-ASCII falls back to isolated pasteboard + Cmd+V even with --keycodes
        r_uni = self._run_main(["type-text", "Safarium", "你好", "--keycodes"])
        r_uni["subproc"].assert_called_once()
        self.assertEqual(r_uni["subproc"].call_args.kwargs["input"], "你好".encode("utf-8"))
        r_uni["helper"].assert_called_once_with("key", "Safarium", str(vdesktop_ctl.KEYCODES["v"]), str(0x100000))
        self.assertEqual(json.loads(r_uni["stdout"])["mode"], "isolated-pboard-paste")

        r_pb = self._run_main(["type-text", "Safarium", "https://example.com"])
        self.assertEqual(json.loads(r_pb["stdout"])["length"], len("https://example.com"))

    def test_key_subcommand_valid_and_unknown(self) -> None:
        r = self._run_main(["key", "Safarium", "t", "--cmd", "--shift", "--opt", "--ctrl"])
        expected_flags = 0x20000 | 0x40000 | 0x80000 | 0x100000
        r["helper"].assert_called_once_with("key", "Safarium", str(vdesktop_ctl.KEYCODES["t"]), str(expected_flags))

        with self.assertRaises(SystemExit) as cm:
            self._run_main(["key", "Safarium", "nonexistent_key"])
        self.assertIn("Unknown keyname", str(cm.exception))

    def test_quit_subcommand(self) -> None:
        r = self._run_main(["quit", "/Applications/Safarium.app"])
        r["subproc"].assert_called_once_with(["sudo", "-n", "pkill", "-u", "safaritest", "-x", "Safarium"], stderr=subprocess.DEVNULL)
        out = json.loads(r["stdout"])
        self.assertEqual(out, {"ok": True, "quit": "Safarium", "user": "safaritest"})

    def test_launch_subcommand_fresh_resize_and_timeout(self) -> None:
        helper_seq = [
            {"windows": [{"wid": 11, "title": "Start Page"}]},
            {"ok": True},
            {"windows": [{"wid": 11, "title": "Start Page"}]},
            {"ok": True},
        ]
        r = self._run_main(
            ["launch", "Safarium", "--url", "http://127.0.0.1:18765/", "--width", "1200", "--height", "800",
             "--x", "40", "--y", "50", "--env", "A=1", "--fresh", "--wait", "1.0"],
            helper_side_effect=helper_seq,
        )
        out = json.loads(r["stdout"])
        self.assertTrue(out["ok"])
        self.assertEqual(out["app"], "Safarium")
        self.assertEqual(r["subproc"].call_count, 2)
        open_cmd = r["subproc"].call_args_list[1].args[0]
        self.assertIn("env", open_cmd)
        self.assertIn("A=1", open_cmd)
        self.assertIn("/Applications/Safarium.app", open_cmd)
        self.assertIn("http://127.0.0.1:18765/", open_cmd)
        self.assertEqual(r["helper"].call_args_list[1].args, ("resize", "Safarium", "40", "50", "1200", "800", ""))

        # Timeout returning empty windows yields ok: False
        with mock.patch.object(vdesktop_ctl.time, "time", side_effect=[0.0, 0.5, 2.0]):
            r_empty = self._run_main(["launch", "Safarium", "--wait", "1.0"], helper_return={"windows": []})
            self.assertFalse(json.loads(r_empty["stdout"])["ok"])

    def test_capture_and_capture_pair(self) -> None:
        r1 = self._run_main(["capture", "/tmp/x.png", "--app", "Safarium", "--state", "active", "--shadow"])
        r1["capture"].assert_called_once_with("/tmp/x.png", "Safarium", None, None, "active", False, True)

        with mock.patch.object(sys, "argv", ["vdesktop_ctl.py", "capture-pair", "Safarium", "/tmp/a.png", "/tmp/i.png", "--title", "W"]), \
             mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "vdesktop_session_live", return_value=True), \
             mock.patch.object(vdesktop_ctl, "check_milo_untouched", return_value=True), \
             mock.patch.object(vdesktop_ctl, "capture_window", side_effect=[{"ok": True, "wid": 55}, {"ok": True, "wid": 55}]) as mock_cap, \
             redirect_stdout(io.StringIO()) as out:
            vdesktop_ctl.main()
        self.assertEqual(mock_cap.call_args_list[0].args, ("/tmp/a.png", "Safarium", None, "W", "active", False, False))
        self.assertEqual(mock_cap.call_args_list[1].args, ("/tmp/i.png", "Safarium", 55, "W", "inactive", False, False))
        self.assertTrue(json.loads(out.getvalue())["milo_on_console"])

    def test_run_subcommand_and_empty_error(self) -> None:
        with mock.patch.object(sys, "argv", ["vdesktop_ctl.py", "run", "--", "echo", "hi"]), \
             mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "vdesktop_session_live", return_value=True), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=7)) as mock_run:
            with self.assertRaises(SystemExit) as cm:
                vdesktop_ctl.main()
            self.assertEqual(cm.exception.code, 7)
            self.assertEqual(mock_run.call_args.args[0][-2:], ["echo", "hi"])

        with self.assertRaises(SystemExit) as cm_empty:
            self._run_main(["run", "--"])
        self.assertIn("Usage:", str(cm_empty.exception))

    def test_safari_sync_and_http_server_routing(self) -> None:
        r_sync = self._run_main(["safari-sync", "--plist", "/tmp/B.plist"])
        r_sync["sync"].assert_called_once_with(502, "/tmp/B.plist")
        self.assertEqual(json.loads(r_sync["stdout"])["favorites_count"], 3)

        r_http = self._run_main(["http-server", "status", "--port", "19001"])
        r_http["http"].assert_called_once_with("status", 19001)


class HelperFunctionsTests(unittest.TestCase):
    def test_app_resolution_helpers(self) -> None:
        self.assertEqual(vdesktop_ctl.resolve_app_open_target("Safarium"), "/Applications/Safarium.app")
        self.assertEqual(vdesktop_ctl.resolve_app_open_target("TextEdit"), "TextEdit")
        with mock.patch.object(vdesktop_ctl.os.path, "exists", return_value=False):
            self.assertEqual(vdesktop_ctl.resolve_app_open_target("safari"), "Safari")
        with mock.patch.object(vdesktop_ctl.os.path, "exists", return_value=True):
            self.assertTrue(vdesktop_ctl.resolve_app_open_target("safari").endswith("Safari.app"))
        self.assertEqual(vdesktop_ctl.resolve_app_query("/Applications/Safarium.app"), "Safarium")
        self.assertEqual(vdesktop_ctl.resolve_app_query("Safari"), "Safari")

    def test_run_helper_in_vdesktop_error_and_roles(self) -> None:
        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "ensure_helper_built", return_value="/tmp/fake_helper"), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=0, stdout='{"ok": true}\n', stderr="")) as mock_run:
            out = vdesktop_ctl.run_helper_in_vdesktop("notify-theme", as_root=False)
            self.assertEqual(out, {"ok": True})
            cmd = mock_run.call_args.args[0]
            self.assertEqual(cmd[:7], ["sudo", "-n", "launchctl", "asuser", "502", "sudo", "-n"])

        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "ensure_helper_built", return_value="/tmp/fake_helper"), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=1, stdout="bad", stderr="err")):
            with self.assertRaises(RuntimeError) as cm:
                vdesktop_ctl.run_helper_in_vdesktop("session")
            self.assertIn("helper failed (1)", str(cm.exception))

    def test_vdesktop_session_live_and_milo_check(self) -> None:
        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=1)):
            self.assertFalse(vdesktop_ctl.vdesktop_session_live())

        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=0)), \
             mock.patch.object(vdesktop_ctl, "run_helper_in_vdesktop", return_value={"login_done": True, "on_console": False}):
            self.assertTrue(vdesktop_ctl.vdesktop_session_live())

        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=0)), \
             mock.patch.object(vdesktop_ctl, "run_helper_in_vdesktop", return_value={"login_done": True, "on_console": True}):
            self.assertFalse(vdesktop_ctl.vdesktop_session_live())

        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", return_value=mock.Mock(returncode=0)), \
             mock.patch.object(vdesktop_ctl, "run_helper_in_vdesktop", side_effect=RuntimeError("boom")):
            self.assertFalse(vdesktop_ctl.vdesktop_session_live())

        with mock.patch.object(vdesktop_ctl, "run_helper_local", return_value={"on_console": True, "uid": 501}):
            self.assertTrue(vdesktop_ctl.check_milo_untouched())
        with mock.patch.object(vdesktop_ctl, "run_helper_local", return_value={"on_console": False, "uid": 501}):
            self.assertFalse(vdesktop_ctl.check_milo_untouched())

    def test_capture_window_paths_and_errors(self) -> None:
        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502):
            with self.assertRaises(RuntimeError):
                vdesktop_ctl.capture_window("/tmp/a.png", None, None, None, "as-is", False, False)

        with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
             mock.patch.object(vdesktop_ctl, "run_helper_in_vdesktop", return_value={"windows": []}):
            with self.assertRaises(RuntimeError):
                vdesktop_ctl.capture_window("/tmp/a.png", "Safarium", None, None, "as-is", False, False)

        with tempfile.TemporaryDirectory() as td:
            out_png = os.path.join(td, "sub", "cap.png")
            helper_calls = [
                {"windows": [{"wid": 10, "title": "Other"}, {"wid": 20, "title": "Target Tab"}]},
                {"ok": True},
            ]
            with mock.patch.object(vdesktop_ctl, "get_vuser_uid", return_value=502), \
                 mock.patch.object(vdesktop_ctl, "run_helper_in_vdesktop", side_effect=helper_calls) as mock_hv, \
                 mock.patch.object(vdesktop_ctl, "run_helper_local", return_value={"ok": True, "detected_state": "active"}), \
                 mock.patch.object(vdesktop_ctl.subprocess, "run") as mock_sub, \
                 mock.patch.object(vdesktop_ctl.time, "sleep"):
                res = vdesktop_ctl.capture_window(out_png, "Safarium", None, "target", "active", False, False)
            self.assertEqual(res["wid"], 20)
            self.assertEqual(res["requested_state"], "active")
            self.assertEqual(mock_hv.call_args_list[1].args, ("activate", "Safarium", "target", "20"))
            sc_cmd = mock_sub.call_args_list[0].args[0]
            self.assertIn("-o", sc_cmd)
            self.assertIn("-l", sc_cmd)
            self.assertIn("20", sc_cmd)

    def test_rfb_wake_session_missing_creds(self) -> None:
        with mock.patch.object(vdesktop_ctl.os.path, "exists", return_value=False):
            with self.assertRaises(SystemExit) as cm:
                vdesktop_ctl.rfb_wake_session()
            self.assertIn("missing", str(cm.exception))

    def test_manage_http_server_mocked(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            pid_p = Path(td) / "srv.pid"
            script_p = Path(td) / "srv.py"
            log_p = Path(td) / "srv.log"

            def fake_path(p: str) -> Path:
                if p.endswith(".pid"):
                    return pid_p
                if p.endswith(".py"):
                    return script_p
                if p.endswith(".log"):
                    return log_p
                return Path(p)

            with mock.patch.object(vdesktop_ctl, "Path", side_effect=fake_path), \
                 mock.patch.object(vdesktop_ctl.os.path, "exists", side_effect=lambda p: pid_p.exists() if p.endswith(".pid") else False), \
                 mock.patch.object(vdesktop_ctl, "_pid_alive", return_value=True), \
                 mock.patch.object(vdesktop_ctl.subprocess, "Popen", return_value=mock.Mock(pid=43210)) as mock_popen, \
                 mock.patch.object(vdesktop_ctl.socket, "create_connection") as mock_conn, \
                 mock.patch.object(vdesktop_ctl.os, "kill") as mock_kill, \
                 mock.patch.object(vdesktop_ctl.os, "remove") as mock_rm, \
                 mock.patch("builtins.open", mock.mock_open()), \
                 mock.patch.object(vdesktop_ctl.time, "sleep"):
                st0 = vdesktop_ctl.manage_http_server("status", 18991)
                self.assertFalse(st0["running"])

                mock_conn.return_value.__enter__ = lambda s: s
                mock_conn.return_value.__exit__ = lambda s, *a: None
                started = vdesktop_ctl.manage_http_server("start", 18991)
                self.assertTrue(started["ok"])
                self.assertEqual(started["pid"], 43210)
                mock_popen.assert_called_once()
                self.assertIn("Handler", script_p.read_text(encoding="utf-8"))

                already = vdesktop_ctl.manage_http_server("start", 18991)
                self.assertTrue(already["already_running"])

                st1 = vdesktop_ctl.manage_http_server("status", 18991)
                self.assertTrue(st1["running"])
                self.assertEqual(st1["pid"], 43210)

                stopped = vdesktop_ctl.manage_http_server("stop", 18991)
                self.assertTrue(stopped["ok"])
                self.assertEqual(stopped["stopped_pid"], 43210)
                mock_kill.assert_called_once()
                self.assertEqual(mock_rm.call_count, 3)

    def test_sync_safari_to_safarium(self) -> None:
        sample_plist = {
            "Children": [
                {
                    "WebBookmarkType": "WebBookmarkTypeList",
                    "Title": "BookmarksBar",
                    "Children": [
                        {
                            "WebBookmarkType": "WebBookmarkTypeLeaf",
                            "URLString": "https://www.apple.com/",
                            "URIDictionary": {"title": "Apple"},
                        },
                        {
                            "WebBookmarkType": "WebBookmarkTypeList",
                            "Title": "Dev",
                            "Children": [
                                {
                                    "WebBookmarkType": "WebBookmarkTypeLeaf",
                                    "URLString": "https://www.baidu.com/",
                                    "Title": "Baidu",
                                }
                            ],
                        },
                    ],
                },
                {
                    "WebBookmarkType": "WebBookmarkTypeList",
                    "Title": "com.apple.ReadingList",
                    "Children": [
                        {
                            "URLString": "https://www.bing.com/news",
                            "URIDictionary": {"title": "Bing"},
                            "ReadingList": {"PreviewText": "Preview"},
                        }
                    ],
                },
                {
                    "WebBookmarkType": "WebBookmarkTypeList",
                    "Title": "BookmarksMenu",
                    "Children": [
                        {
                            "WebBookmarkType": "WebBookmarkTypeLeaf",
                            "URLString": "https://example.org/docs",
                            "Title": "Docs",
                        }
                    ],
                },
                {
                    "WebBookmarkType": "WebBookmarkTypeList",
                    "Title": "History",
                    "Children": [
                        {"WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": "https://ignored.test/", "Title": "Old"}
                    ],
                },
            ]
        }
        raw_plist = plistlib.dumps(sample_plist)
        written_files: dict[str, dict | list] = {}

        def fake_sub_run(cmd, **kwargs):
            if "tee" in cmd:
                written_files[os.path.basename(cmd[-1])] = json.loads(kwargs["input"].decode("utf-8"))
            return mock.Mock(returncode=0)

        with mock.patch.object(vdesktop_ctl.subprocess, "check_output", return_value=raw_plist), \
             mock.patch.object(vdesktop_ctl.subprocess, "run", side_effect=fake_sub_run):
            res = vdesktop_ctl.sync_safari_to_safarium(502, "/tmp/FakeBookmarks.plist")

        self.assertTrue(res["ok"])
        self.assertEqual(res["favorites_count"], 2)
        self.assertEqual(res["bookmark_folders"], 2)
        self.assertEqual(res["reading_list_count"], 1)
        self.assertEqual(set(written_files.keys()), {"bookmarks.json", "reading_list.json", "tab_groups.json", "privacy_stats.json"})
        self.assertEqual(written_files["bookmarks.json"][0]["title"], "个人收藏")
        self.assertEqual(written_files["bookmarks.json"][0]["children"][0]["iconColorHex"], "#636366")
        self.assertEqual(written_files["bookmarks.json"][0]["children"][1]["children"][0]["iconColorHex"], "#2319DC")
        self.assertEqual(written_files["bookmarks.json"][1]["title"], "书签菜单")
        self.assertEqual(written_files["reading_list.json"][0]["domain"], "bing.com")


class B11OptimizationTests(unittest.TestCase):
    """Verify B11 optimizations: mtime cache hit speed & batched AXUIElement helper."""

    def test_ensure_helper_built_cache_hit_skips_rebuild_and_beats_cold_check(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            src_path = os.path.join(td, "helper.swift")
            bin_path = os.path.join(td, "helper")
            sha_path = f"{bin_path}.sha"
            digest = hashlib.sha256(vdesktop_ctl.SWIFT_HELPER_SOURCE.encode("utf-8")).hexdigest()[:16]

            def fake_swiftc(cmd, **kwargs):
                Path(bin_path).write_bytes(b"\xfe\xed\xfa\xce" * 16)
                return mock.Mock(returncode=0)

            with mock.patch.object(vdesktop_ctl, "HELPER_SRC", src_path), \
                 mock.patch.object(vdesktop_ctl, "HELPER_BIN", bin_path), \
                 mock.patch.object(vdesktop_ctl, "_HELPER_MTIME_CACHE", {}), \
                 mock.patch.object(vdesktop_ctl.subprocess, "run", side_effect=fake_swiftc) as mock_run:
                # 1. Cold build: writes source, compiles via swiftc, writes .sha, populates cache.
                self.assertEqual(vdesktop_ctl.ensure_helper_built(), bin_path)
                self.assertEqual(mock_run.call_count, 1)
                self.assertEqual(Path(sha_path).read_text().strip(), digest)
                self.assertIn(bin_path, vdesktop_ctl._HELPER_MTIME_CACHE)

                # Ensure bin_st.st_mtime_ns >= self_mtime & src_mtime.
                future_ns = max(os.stat(vdesktop_ctl.__file__).st_mtime_ns, os.stat(src_path).st_mtime_ns) + 1_000_000_000
                os.utime(bin_path, ns=(future_ns, future_ns))
                vdesktop_ctl._HELPER_MTIME_CACHE.clear()

                # 2. Cold sha-check (empty in-memory cache): reads .sha & hashes source, no swiftc.
                t0 = time.perf_counter()
                for _ in range(100):
                    vdesktop_ctl._HELPER_MTIME_CACHE.clear()
                    self.assertEqual(vdesktop_ctl.ensure_helper_built(), bin_path)
                cold_dt = time.perf_counter() - t0
                self.assertEqual(mock_run.call_count, 1)

                # 3. Warm cache hit: skips sha file read, sha256 hashing, and swiftc.
                with mock.patch.object(vdesktop_ctl.hashlib, "sha256", side_effect=AssertionError("sha256 called on warm cache hit")):
                    t1 = time.perf_counter()
                    for _ in range(100):
                        self.assertEqual(vdesktop_ctl.ensure_helper_built(), bin_path)
                    warm_dt = time.perf_counter() - t1
                self.assertEqual(mock_run.call_count, 1)
                self.assertLess(warm_dt, cold_dt, f"Expected warm cache ({warm_dt:.6f}s) < cold check ({cold_dt:.6f}s)")

                # 4. Invalidation when .sha mismatches triggers rebuild.
                vdesktop_ctl._HELPER_MTIME_CACHE.clear()
                Path(sha_path).write_text("0000000000000000")
                self.assertEqual(vdesktop_ctl.ensure_helper_built(), bin_path)
                self.assertEqual(mock_run.call_count, 2)

    def test_swift_helper_uses_batched_ax_and_typechecks(self) -> None:
        src = vdesktop_ctl.SWIFT_HELPER_SOURCE
        self.assertIn("AXUIElementCopyMultipleAttributeValues", src)
        self.assertIn("func axBatch(", src)
        self.assertGreaterEqual(src.count("axBatch("), 5)

        swiftc = shutil.which("swiftc")
        self.assertIsNotNone(swiftc, "swiftc must be available on macOS")
        with tempfile.TemporaryDirectory() as td:
            swift_file = Path(td) / "vdesktop_ax_helper.swift"
            swift_file.write_text(src, encoding="utf-8")
            res = subprocess.run([swiftc, "-typecheck", str(swift_file)], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, msg=f"swiftc -typecheck failed:\n{res.stderr}")


if __name__ == "__main__":
    unittest.main()
