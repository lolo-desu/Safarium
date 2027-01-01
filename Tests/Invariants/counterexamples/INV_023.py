#!/usr/bin/env python3
"""INV-023: vdesktop_ctl.py Session Isolation & Window/Coordinate Synchronization.

Audits the compacted `Scripts/vdesktop_ctl.py` and `Scripts/cleanup_vdesktop.sh`:
1. HOLDS: `uid != 501` (`MILO_UID`) safety guard in `vdesktop_ctl.get_vuser_uid()`
   and `Scripts/cleanup_vdesktop.sh` (`VUID == 501 || VUID < 502`).
2. HOLDS (FIXED vs pre-compaction): `move-pt` & `scroll-pt` share
   `raiseAndMove(_:_:_:_:)`, invoking `app.activate()` and
   `AXUIElementPerformAction(win, kAXRaiseAction as CFString)` before posting
   `CGEvent` coordinates, and `SWIFT_HELPER_SOURCE` passes `swiftc -typecheck`.
3. HOLDS (FIXED vs pre-compaction): `findAXWindow(app:titleSubstr:targetWid:)`
   disambiguates equal-sized same-title windows via CGWindow-to-AXUIElement
   front-to-back ordinal matching (`axMatches[min(ord, axMatches.count - 1)]`).
4. VIOLATED (Counterexample verified): `safari-sync` (`sync_safari_to_safarium`)
   still overwrites `bookmarks.json`, `reading_list.json`, `tab_groups.json`,
   and `privacy_stats.json` via `tee` without checking whether `Safarium` is
   running in `safaritest`, causing a live-process overwrite race when
   `AppState` (`didSet -> PersistenceManager.save`) flushes stale in-memory
   state back to disk.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import plistlib
import pwd
import re
import shutil
import subprocess
import sys
import tempfile
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[3]
FIXTURES_DIR = REPO_ROOT / "Tests" / "Fixtures"
SCRIPTS_DIR = REPO_ROOT / "Scripts"
for _p in (FIXTURES_DIR, SCRIPTS_DIR):
    if str(_p) not in sys.path:
        sys.path.insert(0, str(_p))

import property_test_kit as ptk  # noqa: E402
from property_test_kit import (  # noqa: E402
    SplitMix64,
    invariant_counterexample,
    invariant_proof,
    ptk_assert,
    run_main,
)
import vdesktop_ctl  # noqa: E402

_SWIFTC_CHECKED = False


def _fake_passwd(uid: int, name: str = "safaritest") -> pwd.struct_passwd:
    return pwd.struct_passwd(
        (name, "*", uid, 20, "Test User", f"/Users/{name}", "/bin/zsh")
    )


def _model_find_ax_window_by_wid(
    cg_pid: list[dict[str, object]],
    ax_wins: list[dict[str, object]],
    target_wid: int,
) -> dict[str, object] | None:
    """Exact Python mirror of `findAXWindow` `targetWid` matching in SWIFT_HELPER_SOURCE."""
    if not ax_wins:
        return None
    cg_idx = next(
        (i for i, w in enumerate(cg_pid) if int(w["wid"]) == target_wid), None
    )
    if cg_idx is None:
        return None
    cg_m = cg_pid[cg_idx]
    cg_title = str(cg_m.get("title", ""))
    cg_w = float(cg_m["w"])
    cg_h = float(cg_m["h"])

    def eq(w: float, h: float, title: str) -> bool:
        return abs(w - cg_w) <= 2 and abs(h - cg_h) <= 2 and (not cg_title or title == cg_title)

    ord_idx = sum(
        1
        for prev in cg_pid[:cg_idx]
        if eq(float(prev["w"]), float(prev["h"]), str(prev.get("title", "")))
    )
    ax_matches = [
        ax
        for ax in ax_wins
        if eq(float(ax["w"]), float(ax["h"]), str(ax.get("title", "")))
    ]
    if ax_matches:
        return ax_matches[min(ord_idx, len(ax_matches) - 1)]
    if cg_idx < len(ax_wins):
        return ax_wins[cg_idx]
    return None


def _extract_swift_func(src: str, signature_prefix: str) -> str:
    start = src.find(signature_prefix)
    ptk_assert(start != -1, f"Missing Swift function {signature_prefix!r}")
    brace_start = src.find("{", start)
    ptk_assert(brace_start != -1, f"Missing opening brace for {signature_prefix!r}")
    depth = 0
    for idx in range(brace_start, len(src)):
        ch = src[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return src[start : idx + 1]
    raise AssertionError(f"Unbalanced braces in {signature_prefix!r}")


@invariant_proof(
    "INV-023",
    title="uid != 501 (MILO_UID) safety guard & cleanup_vdesktop.sh guard hold",
    trials=64,
)
def verify_uid_safety_guard(prng: SplitMix64, trial: int) -> None:
    ptk_assert(vdesktop_ctl.MILO_UID == 501, f"Expected MILO_UID=501, got {vdesktop_ctl.MILO_UID}")
    ptk_assert(vdesktop_ctl.VUSER == "safaritest", f"Unexpected VUSER={vdesktop_ctl.VUSER!r}")

    # 1. uid == 501 (milo) must abort immediately before any subprocess invocation.
    with mock.patch.object(
        vdesktop_ctl.pwd, "getpwnam", return_value=_fake_passwd(501, "milo")
    ):
        raised = False
        try:
            vdesktop_ctl.get_vuser_uid()
        except SystemExit as exc:
            raised = True
            ptk_assert(
                "FATAL SAFETY GUARD" in str(exc) and "501" in str(exc),
                f"Unexpected SystemExit message for uid 501: {exc}",
            )
        ptk_assert(raised, "get_vuser_uid() failed to abort on uid == 501")

    if trial == 0:
        for argv in (
            ["vdesktop_ctl.py", "status"],
            ["vdesktop_ctl.py", "quit", "Safarium"],
            ["vdesktop_ctl.py", "safari-sync"],
            ["vdesktop_ctl.py", "move-pt", "Safarium", "10", "20"],
            ["vdesktop_ctl.py", "scroll-pt", "Safarium", "10", "20", "-100"],
        ):
            with (
                mock.patch.object(
                    vdesktop_ctl.pwd,
                    "getpwnam",
                    return_value=_fake_passwd(501, "milo"),
                ),
                mock.patch.object(vdesktop_ctl.subprocess, "run") as mock_run,
                mock.patch.object(sys, "argv", argv),
            ):
                aborted = False
                try:
                    vdesktop_ctl.main()
                except SystemExit as exc:
                    aborted = True
                    ptk_assert("501" in str(exc), f"Missing 501 in guard exit for {argv}: {exc}")
                ptk_assert(aborted, f"main({argv}) did not abort on uid 501")
                ptk_assert(
                    mock_run.call_count == 0,
                    f"main({argv}) invoked subprocess despite uid 501!",
                )

        # Missing user must also abort cleanly.
        with mock.patch.object(
            vdesktop_ctl.pwd, "getpwnam", side_effect=KeyError("safaritest")
        ):
            missing_raised = False
            try:
                vdesktop_ctl.get_vuser_uid()
            except SystemExit as exc:
                missing_raised = True
                ptk_assert("does not exist" in str(exc), f"Unexpected missing-user msg: {exc}")
            ptk_assert(missing_raised, "Expected SystemExit when safaritest user is absent")

        # cleanup_vdesktop.sh must pass `bash -n` and guard both uid == 501 and uid < 502.
        cleanup_sh = SCRIPTS_DIR / "cleanup_vdesktop.sh"
        ptk_assert(cleanup_sh.is_file(), f"Missing {cleanup_sh}")
        res = subprocess.run(["bash", "-n", str(cleanup_sh)], capture_output=True, text=True)
        ptk_assert(res.returncode == 0, f"bash -n cleanup_vdesktop.sh failed: {res.stderr}")
        cleanup_text = cleanup_sh.read_text(encoding="utf-8")
        ptk_assert('MILO_UID="501"' in cleanup_text, "cleanup_vdesktop.sh missing MILO_UID=501")
        ptk_assert("-lt 502" in cleanup_text, "cleanup_vdesktop.sh missing -lt 502 guard")
        ptk_assert("FATAL SAFETY GUARD" in cleanup_text, "cleanup_vdesktop.sh missing guard message")

    # 2. Any non-501 uid in [502, 65535] succeeds.
    candidate_uid = prng.next_int(502, 65535)
    with mock.patch.object(
        vdesktop_ctl.pwd, "getpwnam", return_value=_fake_passwd(candidate_uid)
    ):
        ptk_assert(
            vdesktop_ctl.get_vuser_uid() == candidate_uid,
            f"Expected {candidate_uid} from get_vuser_uid()",
        )


@invariant_proof(
    "INV-023",
    title="move-pt/scroll-pt kAXRaiseAction & findAXWindow equal-sized ordinal matching hold",
    trials=100,
)
def verify_window_raise_and_ordinal_matching(prng: SplitMix64, trial: int) -> None:
    global _SWIFTC_CHECKED
    src = vdesktop_ctl.SWIFT_HELPER_SOURCE

    if trial == 0:
        # 1. Verify SWIFT_HELPER_SOURCE typechecks with swiftc.
        if not _SWIFTC_CHECKED:
            swiftc = shutil.which("swiftc")
            ptk_assert(swiftc is not None, "swiftc must be available on macOS")
            with tempfile.NamedTemporaryFile(suffix=".swift", mode="w", encoding="utf-8") as fh:
                fh.write(src)
                fh.flush()
                tc = subprocess.run(
                    [swiftc, "-typecheck", fh.name], capture_output=True, text=True
                )
                ptk_assert(tc.returncode == 0, f"swiftc -typecheck failed:\n{tc.stderr}")
            _SWIFTC_CHECKED = True

        # 2. Verify raiseAndMove raises window via kAXRaiseAction and move-pt / scroll-pt / click-pt call it.
        raise_fn = _extract_swift_func(src, "func raiseAndMove(")
        ptk_assert("app.activate()" in raise_fn, "raiseAndMove missing app.activate()")
        ptk_assert(
            "AXUIElementPerformAction(win, kAXRaiseAction as CFString)" in raise_fn,
            "raiseAndMove missing kAXRaiseAction on target win",
        )
        ptk_assert("mouseType: .mouseMoved" in raise_fn, "raiseAndMove missing mouseMoved event")

        for case_name in ('case "move-pt":', 'case "scroll-pt":', 'case "click-pt":'):
            pos = src.find(case_name)
            ptk_assert(pos != -1, f"Missing {case_name} in SWIFT_HELPER_SOURCE")
            next_case = src.find('\ncase "', pos + len(case_name))
            body = src[pos : (next_case if next_case != -1 else len(src))]
            ptk_assert(
                "raiseAndMove(app, win, wx, wy)" in body,
                f"{case_name} does not call raiseAndMove(app, win, wx, wy)",
            )
            if case_name == 'case "scroll-pt":':
                ptk_assert("ev.location = pt" in body, "scroll-pt missing ev.location = pt")

        # 3. Verify findAXWindow uses CGWindowListCopyWindowInfo ordinal matching when targetWid is passed.
        find_fn = _extract_swift_func(src, "func findAXWindow(")
        for token in (
            "if let tw = targetWid, tw > 0",
            "let ord = cgPid[0..<cgIdx].filter",
            "let axMatches = wins.filter",
            "return axMatches[min(ord, axMatches.count - 1)]",
        ):
            ptk_assert(token in find_fn, f"findAXWindow missing ordinal matching logic: {token!r}")

    # 4. Property-test the exact findAXWindow ordinal algorithm over randomized equal-sized
    #    & mixed-sized window lists (always including at least 2 identical 1250x760 "Safarium" windows).
    n_eq = prng.next_int(2, 6)
    n_other = prng.next_int(0, 4)
    all_windows: list[dict[str, object]] = []
    next_wid = 100
    for k in range(n_eq):
        all_windows.append(
            {
                "wid": next_wid,
                "ax_token": f"ax_eq_{k}",
                "w": 1250.0 + prng.next_float(-0.5, 0.5),
                "h": 760.0 + prng.next_float(-0.5, 0.5),
                "title": "Safarium",
            }
        )
        next_wid += 1
    for j in range(n_other):
        all_windows.append(
            {
                "wid": next_wid,
                "ax_token": f"ax_other_{j}",
                "w": float(prng.next_int(400, 900)),
                "h": float(prng.next_int(300, 650)),
                "title": "Settings" if j % 2 == 0 else "Safarium",
            }
        )
        next_wid += 1

    # Shuffle CG front-to-back order, keeping AX window order isomorphic to CG front-to-back order.
    prng.shuffle(all_windows)
    cg_pid = [{"wid": w["wid"], "w": w["w"], "h": w["h"], "title": w["title"]} for w in all_windows]
    ax_wins = [{"ax_token": w["ax_token"], "w": w["w"], "h": w["h"], "title": w["title"]} for w in all_windows]

    seen_tokens: set[str] = set()
    for w in all_windows:
        picked = _model_find_ax_window_by_wid(cg_pid, ax_wins, int(w["wid"]))
        ptk_assert(picked is not None, f"findAXWindow returned nil for wid={w['wid']}")
        ptk_assert(
            picked["ax_token"] == w["ax_token"],
            f"Ordinal mismatch for wid={w['wid']}: expected {w['ax_token']}, got {picked['ax_token']}",
        )
        seen_tokens.add(str(picked["ax_token"]))
    ptk_assert(
        len(seen_tokens) == len(all_windows),
        "Equal-sized window disambiguation collapsed distinct windows!",
    )


@invariant_counterexample(
    "INV-023",
    title="safari-sync (sync_safari_to_safarium) overwrites JSONs during live Safarium AppState without process check",
)
def verify_safari_sync_live_overwrite_race(prng: SplitMix64) -> str:
    # Confirm AppState.swift triggers PersistenceManager.save on didSet without reloading from disk.
    app_state_src = (REPO_ROOT / "Sources" / "Safarium" / "Models" / "AppState.swift").read_text(
        encoding="utf-8"
    )
    persistence_src = (
        REPO_ROOT / "Sources" / "Safarium" / "Models" / "PersistenceManager.swift"
    ).read_text(encoding="utf-8")
    for prop_decl in (
        "public var bookmarks: [BookmarkItem]",
        "public var readingList: [ReadingListItem]",
        "public var tabGroups: [TabGroup]",
        "public var privacyStats: PrivacyStats",
    ):
        ptk_assert(prop_decl in app_state_src, f"Expected {prop_decl!r} in AppState.swift")
    ptk_assert(
        "debounceMs = 180" in persistence_src and "options: .atomic" in persistence_src,
        "Expected debounced atomic persistence in PersistenceManager.swift",
    )

    # Confirm vdesktop_ctl.sync_safari_to_safarium has no live-process check and uses non-atomic `tee`.
    vctl_src = (SCRIPTS_DIR / "vdesktop_ctl.py").read_text(encoding="utf-8")
    sync_fn_src = _extract_swift_func_or_py(vctl_src, "def sync_safari_to_safarium(")
    for forbidden_guard in ("pgrep", "pkill", "windows", "NSRunningApplication", "Safarium is running"):
        ptk_assert(
            forbidden_guard not in sync_fn_src,
            f"Unexpected live-process check {forbidden_guard!r} in sync_safari_to_safarium",
        )
    ptk_assert('"tee"' in sync_fn_src, "Expected non-atomic tee write in sync_safari_to_safarium")

    # Execute the real vdesktop_ctl.sync_safari_to_safarium against an isolated temp directory
    # while simulating an active Safarium process in `safaritest`.
    sample_plist = {
        "Children": [
            {
                "WebBookmarkType": "WebBookmarkTypeList",
                "Title": "BookmarksBar",
                "Children": [
                    {
                        "WebBookmarkType": "WebBookmarkTypeLeaf",
                        "URLString": "https://www.apple.com/",
                        "URIDictionary": {"title": "Apple (Safari Synced)"},
                    },
                    {
                        "WebBookmarkType": "WebBookmarkTypeLeaf",
                        "URLString": "https://www.baidu.com/",
                        "URIDictionary": {"title": "Baidu (Safari Synced)"},
                    },
                ],
            }
        ]
    }
    raw_plist = plistlib.dumps(sample_plist)

    with tempfile.TemporaryDirectory(prefix="inv023_sync_race_") as td:
        app_support = Path(td) / "Library" / "Application Support" / "Safarium"
        app_support.mkdir(parents=True, exist_ok=True)
        plist_path = Path(td) / "Bookmarks.plist"
        plist_path.write_bytes(raw_plist)

        # Step 1: Running Safarium process initializes AppState from initial disk state.
        initial_bookmarks = [
            {
                "id": "11111111-1111-1111-1111-111111111111",
                "title": "个人收藏",
                "urlString": "",
                "isFolder": True,
                "children": [
                    {
                        "id": "22222222-2222-2222-2222-222222222222",
                        "title": "Stale Live Bookmark",
                        "urlString": "https://stale.example.invalid/",
                        "isFolder": False,
                        "children": [],
                        "isFavorite": True,
                    }
                ],
                "isFavorite": False,
            }
        ]
        initial_tab_groups = [{"id": "33333333-3333-3333-3333-333333333333", "name": "Live Group"}]
        initial_privacy = {"totalTrackersBlocked": 7, "blockedByDomain": {"tracker.test": 7}, "recentRecords": []}

        (app_support / "bookmarks.json").write_text(json.dumps(initial_bookmarks), encoding="utf-8")
        (app_support / "reading_list.json").write_text("[]", encoding="utf-8")
        (app_support / "tab_groups.json").write_text(json.dumps(initial_tab_groups), encoding="utf-8")
        (app_support / "privacy_stats.json").write_text(json.dumps(initial_privacy), encoding="utf-8")

        # In-memory AppState state of live Safarium process (pid=4242, running in safaritest).
        live_process_alive = True
        live_in_memory = {
            "bookmarks.json": list(initial_bookmarks),
            "tab_groups.json": list(initial_tab_groups),
            "privacy_stats.json": dict(initial_privacy),
        }

        writes_observed: list[str] = []

        def fake_check_output(cmd: list[str], **kwargs) -> bytes:
            if cmd[:3] == ["sudo", "-n", "cat"]:
                return Path(cmd[3]).read_bytes()
            raise AssertionError(f"Unexpected check_output: {cmd}")

        def fake_run(cmd: list[str], **kwargs) -> mock.Mock:
            if "mkdir" in cmd:
                target = Path(cmd[-1].replace(f"/Users/{vdesktop_ctl.VUSER}", td, 1))
                target.mkdir(parents=True, exist_ok=True)
                return mock.Mock(returncode=0)
            if "tee" in cmd:
                target = Path(cmd[-1].replace(f"/Users/{vdesktop_ctl.VUSER}", td, 1))
                target.write_bytes(kwargs["input"])
                writes_observed.append(target.name)
                return mock.Mock(returncode=0)
            if cmd[:3] == ["sudo", "-n", "test"]:
                return mock.Mock(returncode=1)
            raise AssertionError(f"Unexpected subprocess.run: {cmd}")

        # Step 2: Operator runs `vdesktop_ctl.py safari-sync` while Safarium is alive.
        with (
            mock.patch.object(vdesktop_ctl.subprocess, "check_output", side_effect=fake_check_output),
            mock.patch.object(vdesktop_ctl.subprocess, "run", side_effect=fake_run),
        ):
            sync_res = vdesktop_ctl.sync_safari_to_safarium(502, str(plist_path))

        ptk_assert(sync_res["ok"] is True, f"Expected sync_res ok=True, got {sync_res}")
        ptk_assert(
            sync_res["favorites_count"] == 2 and "bookmarks.json" in writes_observed,
            f"Expected 2 synced favorites written to bookmarks.json, got {sync_res}",
        )
        synced_disk_bm = json.loads((app_support / "bookmarks.json").read_text(encoding="utf-8"))
        synced_titles = [c["title"] for c in synced_disk_bm[0]["children"]]
        ptk_assert(
            synced_titles == ["Apple (Safari Synced)", "Baidu (Safari Synced)"],
            f"Unexpected synced titles on disk: {synced_titles}",
        )

        # Step 3: Live Safarium AppState receives a benign mutation (e.g. tracker block or
        # adding a tab group / bookmark) and flushes via PersistenceManager.save(..., to: ...).
        ptk_assert(live_process_alive, "Live Safarium process must still be active")
        live_in_memory["privacy_stats.json"]["totalTrackersBlocked"] += 1
        live_in_memory["bookmarks.json"][0]["children"].append(
            {
                "id": "44444444-4444-4444-4444-444444444444",
                "title": "New Tab Bookmark",
                "urlString": "https://new.example.invalid/",
                "isFolder": False,
                "children": [],
                "isFavorite": True,
            }
        )
        for fname, payload in live_in_memory.items():
            # Atomic write modeled after PersistenceManager.flushPendingOnIOQueue()
            tmp_file = app_support / f".{fname}.tmp"
            tmp_file.write_text(json.dumps(payload), encoding="utf-8")
            os.replace(tmp_file, app_support / fname)

        # Step 4: Inspect disk after live-process flush: synced Safari bookmarks are GONE.
        final_disk_bm = json.loads((app_support / "bookmarks.json").read_text(encoding="utf-8"))
        final_titles = [c["title"] for c in final_disk_bm[0]["children"]]
        final_privacy = json.loads((app_support / "privacy_stats.json").read_text(encoding="utf-8"))
        final_groups = json.loads((app_support / "tab_groups.json").read_text(encoding="utf-8"))

        ptk_assert(
            "Apple (Safari Synced)" not in final_titles
            and "Baidu (Safari Synced)" not in final_titles
            and "Stale Live Bookmark" in final_titles,
            f"Expected synced bookmarks to be clobbered by live AppState, got {final_titles}",
        )
        ptk_assert(
            final_privacy["totalTrackersBlocked"] == 8 and len(final_groups) == 1,
            "Expected live AppState privacy_stats & tab_groups to overwrite synced reset",
        )

        return (
            f"sync_safari_to_safarium(live_safarium=True) returned ok=True without process guard; "
            f"synced_disk_titles={synced_titles} -> overwritten_after_live_AppState_didSet={final_titles}; "
            f"tab_groups_reset_clobbered={len(final_groups)}, privacy_reset_clobbered={final_privacy['totalTrackersBlocked']}"
        )


def _extract_swift_func_or_py(src: str, def_prefix: str) -> str:
    start = src.find(def_prefix)
    ptk_assert(start != -1, f"Missing Python function {def_prefix!r}")
    next_top = re.search(r"\n(?:def |if __name__)", src[start + len(def_prefix) :])
    end = start + len(def_prefix) + next_top.start() if next_top else len(src)
    return src[start:end]


if __name__ == "__main__":
    argv = list(sys.argv[1:])
    if not any(arg == "--mode" or arg.startswith("--mode=") for arg in argv):
        argv = ["--mode", "invariants", *argv]
    raise SystemExit(run_main(argv))
