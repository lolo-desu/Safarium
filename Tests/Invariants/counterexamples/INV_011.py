#!/usr/bin/env python3
"""INV-011 Counterexample Verifier: TabStripModel Index Bounds & SeparateFullscreenSession Restoration.

Verifies three concrete, reproducible invariant violations present in HEAD / working tree:
  1. EnsureSafariumCustomFullscreenMethods (safarium-chrome-bridge-sources.patch):
     Uses a single process-global `static dispatch_once_t once_token` around
     `class_addMethod(cls, ...)`, permanently skipping distinct NSWindowDelegate classes
     (verified against the live macOS Objective-C runtime via libobjc.A.dylib) and
     silently discarding `class_addMethod == NO` when a selector already exists on `cls`.
  2. RestoreSeparateFullscreen (safarium-chrome-bridge-sources.patch):
     Detaches `video_wc` from `popup_browser` into a local `std::unique_ptr`, then checks
     `ph_idx = ms->GetIndexOfWebContents(placeholder_raw)` with no `else` fallback.
     Closing the placeholder tab (or main window) in Space 1 yields `ph_idx == kNoTab`
     (and leaves a dangling `raw_ptr` in `web_contents_by_tab_id_` because `placeholder_raw`
     was rebound with `observe=false`), causing `video_wc` to be destroyed on return from
     `RestoreSeparateFullscreen`.
  3. SafariumUIEntryPoint.onTabMoved / onTabRemoved (SafariumUIEntryPoint.swift):
     `onTabMoved(browserId:tabId:fromIndex:toIndex:)` ignores `tabId` and indexes
     `win.tabs[fromIndex]` directly. Because `AppState.createTab` omits Start Page tabs
     from Chromium and `NativeChromiumEngineAdapter.createTab` hardcodes `insert_index = -1`
     even when Swift inserts at `afterTabId`, `win.tabs` and `TabStripModel` indices diverge,
     causing `onTabMoved` to relocate the wrong tab.
"""

from __future__ import annotations

import ctypes
from dataclasses import dataclass
import os
from pathlib import Path
import re
import sys
from typing import Dict, List, Optional

# Ensure Tests/Fixtures is importable when invoked standalone
_REPO_HINT = Path(__file__).resolve().parents[3]
_FIXTURES_DIR = _REPO_HINT / "Tests" / "Fixtures"
if str(_FIXTURES_DIR) not in sys.path:
    sys.path.insert(0, str(_FIXTURES_DIR))

from property_test_kit import (  # noqa: E402
    SplitMix64,
    invariant_counterexample,
    ptk_assert,
    run_main,
)


def _resolve_repo_root() -> Path:
    env_root = os.environ.get("SAFARIUM_REPO_ROOT", "").strip()
    if env_root:
        p = Path(env_root)
        if (p / "Sources" / "Safarium" / "App" / "SafariumUIEntryPoint.swift").is_file():
            return p
    if (_REPO_HINT / "Sources" / "Safarium" / "App" / "SafariumUIEntryPoint.swift").is_file():
        return _REPO_HINT
    cwd = Path.cwd()
    if (cwd / "Sources" / "Safarium" / "App" / "SafariumUIEntryPoint.swift").is_file():
        return cwd
    raise FileNotFoundError("Could not locate Safarium repository root")


def _extract_brace_block(text: str, signature_regex: str) -> str:
    m = re.search(signature_regex, text, re.MULTILINE)
    ptk_assert(m is not None, f"Missing expected definition matching {signature_regex!r}")
    brace_start = text.find("{", m.end() - 1)
    ptk_assert(brace_start != -1, f"Missing opening '{{' for {signature_regex!r}")
    depth = 0
    for idx in range(brace_start, len(text)):
        ch = text[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[m.start() : idx + 1]
    raise AssertionError(f"Unbalanced braces for {signature_regex!r}")


# ---------------------------------------------------------------------------
# Witness 1: Live ObjC runtime proof of EnsureSafariumCustomFullscreenMethods
# ---------------------------------------------------------------------------

def _verify_dispatch_once_objc_counterexample(bridge_patch_text: str) -> str:
    fn_src = _extract_brace_block(
        bridge_patch_text,
        r"void\s+EnsureSafariumCustomFullscreenMethods\s*\(\s*NSWindow\*\s+\w+\s*\)",
    )
    ptk_assert("static dispatch_once_t once_token;" in fn_src, "Expected static dispatch_once_t once_token")
    ptk_assert("dispatch_once(&once_token," in fn_src, "Expected dispatch_once(&once_token, ...)")
    ptk_assert("class_addMethod(" in fn_src, "Expected class_addMethod call")

    objc = ctypes.CDLL("/usr/lib/libobjc.A.dylib")
    objc.objc_getClass.restype = ctypes.c_void_p
    objc.objc_getClass.argtypes = [ctypes.c_char_p]
    objc.objc_allocateClassPair.restype = ctypes.c_void_p
    objc.objc_allocateClassPair.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t]
    objc.objc_registerClassPair.restype = None
    objc.objc_registerClassPair.argtypes = [ctypes.c_void_p]
    objc.sel_registerName.restype = ctypes.c_void_p
    objc.sel_registerName.argtypes = [ctypes.c_char_p]
    objc.class_addMethod.restype = ctypes.c_bool
    objc.class_addMethod.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_char_p]
    objc.class_getInstanceMethod.restype = ctypes.c_void_p
    objc.class_getInstanceMethod.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    objc.method_getImplementation.restype = ctypes.c_void_p
    objc.method_getImplementation.argtypes = [ctypes.c_void_p]

    ns_object = objc.objc_getClass(b"NSObject")
    ptk_assert(bool(ns_object), "NSObject class lookup failed")

    # Allocate two distinct NSWindowDelegate runtime classes (e.g. NativeWidgetMacNSWindowDelegate vs KVO/other subclass)
    cls_a_name = b"SafariumINV011DelegateA"
    cls_b_name = b"SafariumINV011DelegateB"
    cls_c_name = b"SafariumINV011DelegatePreImpl"

    cls_a = objc.objc_getClass(cls_a_name)
    if not cls_a:
        cls_a = objc.objc_allocateClassPair(ns_object, cls_a_name, 0)
        objc.objc_registerClassPair(cls_a)

    cls_b = objc.objc_getClass(cls_b_name)
    if not cls_b:
        cls_b = objc.objc_allocateClassPair(ns_object, cls_b_name, 0)
        objc.objc_registerClassPair(cls_b)

    cls_c = objc.objc_getClass(cls_c_name)
    if not cls_c:
        cls_c = objc.objc_allocateClassPair(ns_object, cls_c_name, 0)
        objc.objc_registerClassPair(cls_c)

    dummy_imp_type = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p)
    safarium_enter_imp = dummy_imp_type(lambda self, _cmd, win: None)
    existing_enter_imp = dummy_imp_type(lambda self, _cmd, win: None)
    safarium_enter_ptr = ctypes.cast(safarium_enter_imp, ctypes.c_void_p).value
    existing_enter_ptr = ctypes.cast(existing_enter_imp, ctypes.c_void_p).value

    selectors = [
        (b"customWindowsToEnterFullScreenForWindow:", b"@@:@"),
        (b"window:startCustomAnimationToEnterFullScreenWithDuration:", b"v@:@d"),
        (b"customWindowsToExitFullScreenForWindow:", b"@@:@"),
        (b"window:startCustomAnimationToExitFullScreenWithDuration:", b"v@:@d"),
    ]
    sel_enter = objc.sel_registerName(selectors[0][0])

    # Pre-install an existing IMP on cls_c to verify class_addMethod silent NO trap
    added_pre = objc.class_addMethod(cls_c, sel_enter, existing_enter_ptr, selectors[0][1])
    ptk_assert(bool(added_pre), "Failed to pre-install selector on cls_c")
    replaced = objc.class_addMethod(cls_c, sel_enter, safarium_enter_ptr, selectors[0][1])
    ptk_assert(not replaced, "class_addMethod unexpectedly overwrote existing selector on cls_c")
    active_imp = objc.method_getImplementation(objc.class_getInstanceMethod(cls_c, sel_enter))
    ptk_assert(active_imp == existing_enter_ptr, "Original IMP was not preserved when class_addMethod returned NO")

    # Simulate exact EnsureSafariumCustomFullscreenMethods(w) dispatch_once behavior:
    once_done = False

    def ensure_safarium_custom_fullscreen_methods(cls: int) -> None:
        nonlocal once_done
        if not cls:
            return
        if once_done:
            return
        once_done = True
        for sel_name, sig in selectors:
            sel = objc.sel_registerName(sel_name)
            objc.class_addMethod(cls, sel, safarium_enter_ptr, sig)

    ensure_safarium_custom_fullscreen_methods(cls_a)
    ensure_safarium_custom_fullscreen_methods(cls_b)

    for sel_name, _ in selectors:
        sel = objc.sel_registerName(sel_name)
        m_a = objc.class_getInstanceMethod(cls_a, sel)
        m_b = objc.class_getInstanceMethod(cls_b, sel)
        ptk_assert(bool(m_a), f"Expected {sel_name.decode()} on cls_a")
        ptk_assert(not bool(m_b), f"Expected {sel_name.decode()} to be missing on cls_b due to dispatch_once")

    return (
        "EnsureSafariumCustomFullscreenMethods(dispatch_once): "
        "cls_a has all 4 selectors, cls_b has 0/4 (skipped), cls_c class_addMethod->NO"
    )


# ---------------------------------------------------------------------------
# Witness 2: RestoreSeparateFullscreen drops video_wc when ph_idx == kNoTab
# ---------------------------------------------------------------------------

@dataclass
class _MockWebContents:
    wc_id: str
    url: str
    alive: bool = True


@dataclass
class _MockSeparateFSSession:
    main_bid: int
    tab_id: int
    video_wc: _MockWebContents
    placeholder_wc: _MockWebContents
    popup_bid: int
    restoring: bool = False


def _verify_restore_separate_fullscreen_counterexample(bridge_patch_text: str) -> str:
    launch_src = _extract_brace_block(
        bridge_patch_text,
        r"void\s+SafariumChromeBridgeImpl::LaunchSeparateFullscreenPopup\s*\([^)]*\)",
    )
    restore_src = _extract_brace_block(
        bridge_patch_text,
        r"void\s+SafariumChromeBridgeImpl::RestoreSeparateFullscreen\s*\([^)]*\)",
    )
    ptk_assert(
        re.search(r"RebindWebContents\([^;]*placeholder_raw,\s*/\*observe=\*/false\)", launch_src) is not None,
        "Expected RebindWebContents(..., placeholder_raw, /*observe=*/false) in LaunchSeparateFullscreenPopup",
    )
    ptk_assert(
        "int ph_idx = ms->GetIndexOfWebContents(placeholder_raw); ph_idx != TabStripModel::kNoTab" in restore_src
        or "int ph_idx = ms->GetIndexOfWebContents(placeholder_raw);\n    if (ph_idx != TabStripModel::kNoTab)" in restore_src,
        "Expected ph_idx != TabStripModel::kNoTab check in RestoreSeparateFullscreen",
    )
    ptk_assert("else" not in restore_src.split("ph_idx != TabStripModel::kNoTab", 1)[1].split("if (main_entry)", 1)[0],
               "Expected no else fallback branch when ph_idx == TabStripModel::kNoTab")

    # Faithful state-machine trace matching safarium-chrome-bridge-sources.patch:2022-2149
    tab_strips: Dict[int, List[_MockWebContents]] = {}
    web_contents_by_tab_id: Dict[int, _MockWebContents] = {}
    tab_id_by_wc: Dict[int, int] = {}
    tab_observers: Dict[int, int] = {}  # id(wc) -> tab_id
    separate_fs: Dict[int, _MockSeparateFSSession] = {}

    wc_home = _MockWebContents("wc_home", "https://example.com")
    wc_video = _MockWebContents("wc_video", "https://video.example.com/watch")
    main_bid = 1
    tid = 2
    tab_strips[main_bid] = [wc_home, wc_video]
    web_contents_by_tab_id[tid] = wc_video
    tab_id_by_wc[id(wc_video)] = tid
    tab_observers[id(wc_video)] = tid

    # Step 1: LaunchSeparateFullscreenPopup
    ph = _MockWebContents("wc_placeholder", "about:blank")
    idx = tab_strips[main_bid].index(wc_video)
    tab_strips[main_bid].insert(idx + 1, ph)
    detached_video = tab_strips[main_bid].pop(idx)  # now ph sits at idx
    # RebindWebContents(..., observe=false)
    tab_observers.pop(id(wc_video), None)
    tab_id_by_wc.pop(id(wc_video), None)
    web_contents_by_tab_id[tid] = ph
    tab_id_by_wc[id(ph)] = tid
    # Popup browser (B2)
    popup_bid = 2
    tab_strips[popup_bid] = [detached_video]
    separate_fs[tid] = _MockSeparateFSSession(main_bid, tid, wc_video, ph, popup_bid)

    # Step 2: User closes placeholder tab in Space 1 while video is fullscreen in Space 2
    # Main browser stays open because wc_home is still present.
    closed_ph = tab_strips[main_bid].pop(tab_strips[main_bid].index(ph))
    closed_ph.alive = False
    # Because RebindWebContents used observe=false, TabObserver::WebContentsDestroyed never fires
    # -> UnregisterWebContents(ph) is never called -> web_contents_by_tab_id_[tid] is dangling!
    ptk_assert(id(ph) not in tab_observers, "Placeholder unexpectedly observed")
    ptk_assert(not web_contents_by_tab_id[tid].alive, "Expected dangling pointer to freed placeholder")

    # Step 3: User exits fullscreen in Space 2 -> RestoreSeparateFullscreen(tid)
    sess = separate_fs.pop(tid)
    ps = tab_strips[sess.popup_bid]
    local_video_wc: Optional[_MockWebContents] = None
    if sess.video_wc in ps:
        local_video_wc = ps.pop(ps.index(sess.video_wc))

    ms = tab_strips.get(sess.main_bid)
    if local_video_wc is not None and ms is not None:
        ph_idx = ms.index(sess.placeholder_wc) if sess.placeholder_wc in ms else -1
        if ph_idx != -1:
            ms.insert(ph_idx, local_video_wc)
            local_video_wc = None
        # No else branch! local_video_wc remains non-null at scope exit -> ~unique_ptr destroys it.
    if local_video_wc is not None:
        local_video_wc.alive = False  # ~std::unique_ptr<content::WebContents>()

    ptk_assert(not wc_video.alive, "video_wc should have been destroyed when ph_idx == kNoTab")
    ptk_assert(wc_video not in tab_strips[main_bid], "video_wc must not be in main_ts")
    return (
        "RestoreSeparateFullscreen(ph_idx==kNoTab): "
        "video_wc detached from popup_browser and destroyed (alive=False, main_ts=['wc_home']), "
        "web_contents_by_tab_id[2] left dangling on freed wc_placeholder"
    )


# ---------------------------------------------------------------------------
# Witness 3: SafariumUIEntryPoint.onTabMoved ignores tabId & mis-indexes
# ---------------------------------------------------------------------------

def _verify_on_tab_moved_counterexample(entry_point_text: str, app_state_text: str, adapter_text: str) -> str:
    moved_src = _extract_brace_block(
        entry_point_text,
        r"func\s+onTabMoved\s*\([^)]*\)",
    )
    ptk_assert("win.tabs.remove(at: fromIndex)" in moved_src, "Expected win.tabs.remove(at: fromIndex)")
    ptk_assert("handle(forTabId: tabId)" not in moved_src, "onTabMoved unexpectedly looks up tabId")

    create_src = _extract_brace_block(
        app_state_text,
        r"public\s+func\s+createTab\s*\([^)]*\)\s*->\s*TabItem\?",
    )
    ptk_assert("if !tab.isStartPage {" in create_src, "Expected Start Page tabs to skip engine.createTab")
    ptk_assert("w.tabs.insert(tab, at: max(idx + 1, pinnedEnd))" in create_src, "Expected afterTabId insertion")

    adapter_create_src = _extract_brace_block(
        adapter_text,
        r"public\s+func\s+createTab\s*\([^)]*\)\s*->\s*\(handle:\s*BrowserTabHandle,\s*view:\s*NSView\)",
    )
    ptk_assert("createFn(targetBrowser, $0, true, -1)" in adapter_create_src, "Expected hardcoded insert_index=-1")

    # Counterexample A: Start Page tab precedes webpage tabs in Swift win.tabs
    # Swift win.tabs = [T0(StartPage, handle=None), T1(handle=11), T2(handle=12)]
    # Chromium TabStripModel = [11, 12]
    swift_tabs: List[tuple[str, Optional[int]]] = [("T0_StartPage", None), ("T1_Example", 11), ("T2_Video", 12)]
    chromium_tsm: List[int] = [11, 12]

    # Chromium moves tabId=12 from index 1 to index 0
    moved_tid = chromium_tsm.pop(1)
    chromium_tsm.insert(0, moved_tid)  # [12, 11]

    # Swift onTabMoved(browserId: 1, tabId: 12, fromIndex: 1, toIndex: 0)
    from_index, to_index = 1, 0
    item = swift_tabs.pop(from_index)
    swift_tabs.insert(max(0, min(to_index, len(swift_tabs))), item)

    swift_handles = [h for _, h in swift_tabs if h is not None]
    ptk_assert(chromium_tsm == [12, 11], "Unexpected Chromium TabStripModel order")
    ptk_assert(swift_handles == [11, 12], "Expected Swift to move wrong tab (T1 instead of T2)")

    # Counterexample B: afterTabId insertion vs insert_index = -1
    # Initial aligned tabs: [T0(10), T1(11)]
    swift_b: List[tuple[str, Optional[int]]] = [("T0", 10), ("T1", 11)]
    chrome_b: List[int] = [10, 11]
    # duplicateTab(T0) -> Swift inserts T2(12) at idx+1 = 1; Chromium appends 12 at -1 (index 2)
    swift_b.insert(1, ("T2", 12))      # [T0(10), T2(12), T1(11)]
    chrome_b.append(12)                 # [10, 11, 12]
    # Chromium moves tabId=12 fromIndex=2 toIndex=0 -> [12, 10, 11]
    chrome_b.insert(0, chrome_b.pop(2))
    # Swift onTabMoved(tabId=12, fromIndex=2, toIndex=0) moves T1(11) instead of T2(12)!
    swift_b.insert(0, swift_b.pop(2))   # [T1(11), T0(10), T2(12)]
    ptk_assert([h for _, h in swift_b] != chrome_b, "Expected order divergence on afterTabId move")

    return (
        f"onTabMoved(StartPage+afterTabId desync): "
        f"StartPage case chromium={chromium_tsm} vs swift_handles={swift_handles}; "
        f"afterTabId case chromium={chrome_b} vs swift={[h for _, h in swift_b]}"
    )


@invariant_counterexample(
    "INV-011",
    title="TabStripModel Index Bounds & SeparateFullscreenSession Restoration",
)
def verify_inv_011(prng: SplitMix64) -> str:
    _ = prng.next_uint64()
    root = _resolve_repo_root()
    bridge_patch = (root / "chromium" / "patches" / "safarium" / "safarium-chrome-bridge-sources.patch").read_text(encoding="utf-8")
    entry_point = (root / "Sources" / "Safarium" / "App" / "SafariumUIEntryPoint.swift").read_text(encoding="utf-8")
    app_state = (root / "Sources" / "Safarium" / "Models" / "AppState.swift").read_text(encoding="utf-8")
    adapter = (root / "Sources" / "Safarium" / "Engine" / "NativeChromiumEngineAdapter.swift").read_text(encoding="utf-8")

    w1 = _verify_dispatch_once_objc_counterexample(bridge_patch)
    w2 = _verify_restore_separate_fullscreen_counterexample(bridge_patch)
    w3 = _verify_on_tab_moved_counterexample(entry_point, app_state, adapter)
    return " | ".join([w1, w2, w3])


if __name__ == "__main__":
    sys.exit(run_main(["--mode", "invariants", "--filter", "INV-011"] + sys.argv[1:]))
