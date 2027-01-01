#!/usr/bin/env python3
"""INV-012 counterexample verifier: Legacy CEFBridgeEngine Lifecycle, Threading & TabRecord Matching.

Reads baseline 3e8fb53:Sources/CEFBridge/CEFBridgeEngine.mm and
3e8fb53:Sources/Safarium/Engine/CEFEngineAdapter.swift via `git show`, verifies and
reproduces all 3 concrete counterexamples against the baseline logic, and confirms
that the dead CEF files are eliminated in the current workspace (R2).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
import re
import subprocess
import sys
import uuid
from typing import Any, Callable, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[3]
FIXTURES_DIR = REPO_ROOT / "Tests" / "Fixtures"
if str(FIXTURES_DIR) not in sys.path:
    sys.path.insert(0, str(FIXTURES_DIR))

import property_test_kit as ptk  # noqa: E402
from property_test_kit import SplitMix64, invariant_counterexample, ptk_assert  # noqa: E402

BASELINE_COMMIT = "3e8fb53"
BASELINE_CEF_BRIDGE_PATH = "Sources/CEFBridge/CEFBridgeEngine.mm"
BASELINE_CEF_ADAPTER_PATH = "Sources/Safarium/Engine/CEFEngineAdapter.swift"
BASELINE_APP_STATE_PATH = "Sources/Safarium/Models/AppState.swift"

ELIMINATED_CEF_FILES = (
    "Sources/CEFBridge/CEFBridgeEngine.mm",
    "Sources/CEFBridge/CEFBridge.h",
    "Sources/CEFBridge/SafariumHelperMain.mm",
    "Sources/Safarium/Engine/CEFEngineAdapter.swift",
    "Sources/Safarium/App/SafariumApp.swift",
    "Scripts/build.sh",
    "Resources/Helper-Info.plist",
)


def _git_show(rev_path: str) -> str:
    proc = subprocess.run(
        ["git", "show", rev_path],
        cwd=str(REPO_ROOT),
        capture_output=True,
        text=True,
        check=False,
    )
    ptk_assert(proc.returncode == 0 and len(proc.stdout) > 0, f"git show {rev_path} failed: {proc.stderr.strip()}")
    return proc.stdout


def _extract_block(source: str, anchor: str, span_chars: int = 2500) -> str:
    idx = source.find(anchor)
    ptk_assert(idx >= 0, f"Anchor not found in baseline source: {anchor!r}")
    return source[idx : idx + span_chars]


# ---------------------------------------------------------------------------
# CE-1 Model: CEFBridgeEngine createTabWithId / destroyTabWithId / OnAfterCreated
# ---------------------------------------------------------------------------

@dataclass
class _SimCefBrowser:
    browser_id: int
    cef_view_token: object
    origin_tab_id: str
    origin_url: str


@dataclass
class _SimTabRecord:
    tab_id: str
    host_view_token: object
    url: str
    is_private: bool
    is_closing: bool = False
    browser: Optional[_SimCefBrowser] = None
    cef_child_view: Optional[object] = None


class _BaselineCEFBridgeTabModel:
    """Faithful model of 3e8fb53 CEFBridgeEngine.mm lines 900-936 & 1927-1996."""

    def __init__(self) -> None:
        self._tabs_by_id: Dict[str, _SimTabRecord] = {}
        self._tab_id_by_browser_id: Dict[int, str] = {}
        self._pending_create_browser: List[Tuple[int, object, str, str]] = []
        self._orphaned_browsers: List[_SimCefBrowser] = []
        self._next_browser_id = 1

    def create_tab_with_id(self, tab_id: str, url: str, is_private: bool = False) -> object:
        host_view = object()
        rec = _SimTabRecord(tab_id=tab_id, host_view_token=host_view, url=url, is_private=is_private)
        # Line 1933: _tabsById[rec->tabId] = rec; (rec->browser == nullptr)
        self._tabs_by_id[tab_id] = rec
        # Line 1961: CefBrowserHost::CreateBrowser(...) -> async UI-loop creation
        bid = self._next_browser_id
        self._next_browser_id += 1
        self._pending_create_browser.append((bid, host_view, tab_id, url))
        return host_view

    def destroy_tab_with_id(self, tab_id: str) -> None:
        rec = self._tabs_by_id.get(tab_id)
        if rec is None:
            return
        rec.is_closing = True
        if rec.browser is not None:
            # CloseBrowser(true) path
            pass
        else:
            # Lines 1993-1995: _tabsById.erase(it); (in-flight CreateBrowser NOT cancelled)
            del self._tabs_by_id[tab_id]

    def pump_one_on_after_created(self) -> Optional[_SimCefBrowser]:
        if not self._pending_create_browser:
            return None
        bid, parent_host_view, origin_tab_id, origin_url = self._pending_create_browser.pop(0)
        browser = _SimCefBrowser(
            browser_id=bid,
            cef_view_token=object(),
            origin_tab_id=origin_tab_id,
            origin_url=origin_url,
        )
        matched: Optional[_SimTabRecord] = None
        # Lines 908-915: primary hostView match
        for rec in self._tabs_by_id.values():
            if rec.browser is None and rec.host_view_token is parent_host_view:
                matched = rec
                break
        # Lines 917-924: Fallback: pick first unbound TabRecord
        if matched is None:
            for rec in self._tabs_by_id.values():
                if rec.browser is None:
                    matched = rec
                    break
        if matched is None:
            self._orphaned_browsers.append(browser)
            return browser
        # Lines 927-935: bind browser + _tabIdByBrowserId
        matched.browser = browser
        self._tab_id_by_browser_id[browser.browser_id] = matched.tab_id
        matched.cef_child_view = browser.cef_view_token
        return browser


# ---------------------------------------------------------------------------
# CE-2 Model: SnapshotDevToolsObserver 3.0s dispatch_after vs CefShutdown()
# ---------------------------------------------------------------------------

@dataclass
class _SimCefRegistration:
    released: bool = False


class _SimSnapshotDevToolsObserver:
    def __init__(self, reg: _SimCefRegistration) -> None:
        self.registration: Optional[_SimCefRegistration] = reg
        self.finished = False

    def finish_with_image(self, cef_unloaded: bool) -> bool:
        """Models lines 708-722; returns True if registration was released after library unload."""
        if self.finished:
            return False
        self.finished = True
        reg = self.registration
        self.registration = None
        if reg is not None:
            reg.released = True
            return cef_unloaded
        return False


class _BaselineSnapshotShutdownModel:
    """Faithful model of 3e8fb53 CEFBridgeEngine.mm lines 664-722 & 1757-1799."""

    def __init__(self) -> None:
        self.now_sec: float = 0.0
        self.cef_shutdown_called: bool = False
        self.cef_library_unloaded: bool = False
        self.registrations: List[_SimCefRegistration] = []
        self.gcd_queue: List[Tuple[float, _SimSnapshotDevToolsObserver, Callable[[], None]]] = []
        self.released_after_unload: bool = False

    def capture_snapshot(self, tabs_present: bool = True) -> None:
        if not tabs_present:
            return
        reg = _SimCefRegistration()
        self.registrations.append(reg)
        obs = _SimSnapshotDevToolsObserver(reg)

        def _timeout_block() -> None:
            # Lines 668-672: captures CefRefPtr<SnapshotDevToolsObserver> selfRef(this)
            if obs.finish_with_image(self.cef_library_unloaded):
                self.released_after_unload = True

        self.gcd_queue.append((self.now_sec + 3.0, obs, _timeout_block))

    def shutdown(self) -> Tuple[int, bool]:
        """Models lines 1780-1798: 15 * 10ms pump, then CefShutdown() + cef_unload_library()."""
        for _ in range(15):
            self.now_sec += 0.01
            # Only fire GCD blocks whose deadline <= now_sec
            remaining = []
            for fire_at, obs, fn in self.gcd_queue:
                if fire_at <= self.now_sec:
                    fn()
                else:
                    remaining.append((fire_at, obs, fn))
            self.gcd_queue = remaining

        self.cef_shutdown_called = True
        live_at_shutdown = sum(1 for r in self.registrations if not r.released)
        self.cef_library_unloaded = True
        return live_at_shutdown, self.released_after_unload

    def advance_to(self, target_sec: float) -> None:
        self.now_sec = target_sec
        remaining = []
        for fire_at, obs, fn in self.gcd_queue:
            if fire_at <= self.now_sec:
                fn()
            else:
                remaining.append((fire_at, obs, fn))
        self.gcd_queue = remaining


# ---------------------------------------------------------------------------
# CE-3 Model: CEFEngineAdapter.handle(for:) resurrecting closed handles
# ---------------------------------------------------------------------------

class _BaselineCEFAdapterHandleModel:
    """Faithful model of 3e8fb53 CEFEngineAdapter.swift lines 70-105, 329-337, 576-586
    and baseline AppState.swift lines 1882-1884."""

    def __init__(self) -> None:
        self.tab_handles_by_string: Dict[str, uuid.UUID] = {}
        self.handle_to_location: Dict[uuid.UUID, Tuple[str, bool]] = {}
        self.main_queue_events: List[Tuple[str, str, str, str]] = []
        self.privacy_stats_records: List[Tuple[str, str]] = []

    def create_tab(self, tab_uuid: uuid.UUID, window_id: str, is_private: bool) -> uuid.UUID:
        tab_id = str(tab_uuid).upper()
        self.tab_handles_by_string[tab_id] = tab_uuid
        self.handle_to_location[tab_uuid] = (window_id, is_private)
        return tab_uuid

    def destroy_tab(self, tab_uuid: uuid.UUID) -> None:
        tab_id = str(tab_uuid).upper()
        self.tab_handles_by_string.pop(tab_id, None)
        self.handle_to_location.pop(tab_uuid, None)

    def enqueue_io_tracker_block(self, tab_id: str, blocked_host: str, blocked_url: str, page_host: str) -> None:
        self.main_queue_events.append((tab_id, blocked_host, blocked_url, page_host))

    def handle_for(self, tab_id: str) -> Optional[uuid.UUID]:
        # Lines 329-337:
        if tab_id in self.tab_handles_by_string:
            return self.tab_handles_by_string[tab_id]
        try:
            return uuid.UUID(tab_id)
        except ValueError:
            return None

    def drain_main_queue(self) -> List[Optional[uuid.UUID]]:
        returned_handles: List[Optional[uuid.UUID]] = []
        while self.main_queue_events:
            tab_id, blocked_host, _blocked_url, page_host = self.main_queue_events.pop(0)
            handle = self.handle_for(tab_id)
            returned_handles.append(handle)
            if handle is not None:
                # Baseline AppState.swift:1882-1884 unconditionally records block
                self.privacy_stats_records.append((blocked_host, page_host))
        return returned_handles


# ---------------------------------------------------------------------------
# Verification entry point
# ---------------------------------------------------------------------------

def _verify_baseline_sources() -> None:
    cef_mm = _git_show(f"{BASELINE_COMMIT}:{BASELINE_CEF_BRIDGE_PATH}")
    cef_swift = _git_show(f"{BASELINE_COMMIT}:{BASELINE_CEF_ADAPTER_PATH}")
    app_state_swift = _git_show(f"{BASELINE_COMMIT}:{BASELINE_APP_STATE_PATH}")

    # 1. Verify CE-1 source signatures in 3e8fb53:CEFBridgeEngine.mm (inside SafariumCefClient, not SafariumDevToolsClient)
    cef_client_src = _extract_block(cef_mm, "class SafariumCefClient : public CefClient", 6000)
    on_after_created = _extract_block(cef_client_src, "void OnAfterCreated(CefRefPtr<CefBrowser> browser)", 1500)
    ptk_assert(
        "// Fallback: pick first unbound TabRecord" in on_after_created
        and "if (!kv.second->browser)" in on_after_created,
        "Baseline OnAfterCreated missing fallback unbound TabRecord loop",
    )
    destroy_tab = _extract_block(cef_mm, "- (void)destroyTabWithId:(NSString *)tabId", 1300)
    ptk_assert(
        "_tabsById.erase(it);" in destroy_tab,
        "Baseline destroyTabWithId missing _tabsById.erase(it) when browser is nil",
    )

    # 2. Verify CE-2 source signatures in 3e8fb53:CEFBridgeEngine.mm
    snapshot_obs = _extract_block(cef_mm, "class SnapshotDevToolsObserver", 3200)
    ptk_assert(
        "3.0 * NSEC_PER_SEC" in snapshot_obs
        and "CefRefPtr<SnapshotDevToolsObserver> selfRef(this);" in snapshot_obs
        and "CefRefPtr<CefRegistration> registration_;" in snapshot_obs,
        "Baseline SnapshotDevToolsObserver missing 3.0s dispatch_after selfRef/registration_ capture",
    )
    shutdown_fn = _extract_block(cef_mm, "- (void)shutdown {", 2500)
    ptk_assert(
        "i < 15 && !_tabsById.empty()" in shutdown_fn and "CefShutdown();" in shutdown_fn,
        "Baseline shutdown missing 15-iteration pump before CefShutdown()",
    )

    # 3. Verify CE-3 source signatures in 3e8fb53:CEFEngineAdapter.swift & AppState.swift
    handle_fn = _extract_block(cef_swift, "private func handle(for tabId: String) -> BrowserTabHandle?", 400)
    ptk_assert(
        "if let uuid = UUID(uuidString: tabId)" in handle_fn
        and "return BrowserTabHandle(id: uuid)" in handle_fn,
        "Baseline CEFEngineAdapter.handle(for:) missing UUID fallback resurrection",
    )
    tracker_fn = _extract_block(app_state_swift, "didBlockTracker event: BrowserTrackerBlockEvent", 300)
    ptk_assert(
        "privacyStats.recordBlock(host: event.blockedHost, pageHost: event.pageHost" in tracker_fn,
        "Baseline AppState.didBlockTracker missing unconditional privacyStats.recordBlock",
    )


def _verify_eliminated_at_head() -> None:
    for rel_path in ELIMINATED_CEF_FILES:
        abs_path = REPO_ROOT / rel_path
        ptk_assert(
            not abs_path.exists(),
            f"Dead CEF file still exists in workspace: {rel_path}",
        )

    native_adapter_path = REPO_ROOT / "Sources" / "Safarium" / "Engine" / "NativeChromiumEngineAdapter.swift"
    ptk_assert(native_adapter_path.is_file(), "NativeChromiumEngineAdapter.swift missing")
    native_src = native_adapter_path.read_text(encoding="utf-8")
    ptk_assert(
        re.search(r"func\s+handle\(forTabId\s+tabId:\s*SafariumTabId\)\s*->\s*BrowserTabHandle\?\s*\{\s*tabIdToHandle\[tabId\]\s*\}", native_src)
        is not None,
        "NativeChromiumEngineAdapter.handle(forTabId:) must be a pure tabIdToHandle lookup without UUID synthesis",
    )

    for src_file in sorted((REPO_ROOT / "Sources").rglob("*")):
        if not src_file.is_file() or src_file.suffix not in (".swift", ".mm", ".h", ".c", ".cpp"):
            continue
        text = src_file.read_text(encoding="utf-8", errors="replace")
        ptk_assert(
            "CEFBridgeEngine" not in text and "CEFEngineAdapter" not in text,
            f"Stale CEF symbol reference found in {src_file.relative_to(REPO_ROOT)}",
        )


@invariant_counterexample(
    "INV-012",
    "Legacy CEFBridgeEngine Lifecycle, Threading & TabRecord Matching",
)
def verify_inv_012_counterexamples(prng: SplitMix64) -> str:
    # Step 0: Confirm baseline 3e8fb53 vulnerable code & R2 elimination in current workspace
    _verify_baseline_sources()
    _verify_eliminated_at_head()

    # Step 1 (CE-1): createTabWithId + destroyTabWithId before OnAfterCreated binds CefBrowser to wrong TabRecord
    ce1 = _BaselineCEFBridgeTabModel()
    t1_id = f"tab-{prng.next_ascii(6, 10)}"
    t2_id = f"tab-{prng.next_ascii(6, 10)}"
    while t2_id == t1_id:
        t2_id = f"tab-{prng.next_ascii(6, 10)}"
    doomed_url = f"https://{prng.next_hostname(include_ips=False, include_local=False)}/doomed"
    victim_url = f"https://{prng.next_hostname(include_ips=False, include_local=False)}/victim"

    ce1.create_tab_with_id(t1_id, doomed_url, is_private=True)
    ce1.destroy_tab_with_id(t1_id)
    ce1.create_tab_with_id(t2_id, victim_url, is_private=False)

    b1 = ce1.pump_one_on_after_created()
    b2 = ce1.pump_one_on_after_created()
    ptk_assert(b1 is not None and b2 is not None, "Expected two pending OnAfterCreated events")
    t2_rec = ce1._tabs_by_id[t2_id]
    ptk_assert(
        t2_rec.browser is b1
        and b1.origin_tab_id == t1_id
        and ce1._tab_id_by_browser_id.get(b1.browser_id) == t2_id
        and b2 in ce1._orphaned_browsers,
        "CE-1 failed to reproduce wrong TabRecord binding",
    )

    # Step 2 (CE-2): SnapshotDevToolsObserver 3.0s dispatch_after holds CefRegistration past CefShutdown()
    ce2 = _BaselineSnapshotShutdownModel()
    ce2.capture_snapshot(tabs_present=True)
    shutdown_delay = prng.next_float(0.05, 2.50)
    ce2.now_sec += shutdown_delay
    live_at_shutdown, _ = ce2.shutdown()
    ptk_assert(
        live_at_shutdown == 1 and ce2.cef_shutdown_called and ce2.cef_library_unloaded,
        "CE-2 failed: CefRegistration not held live across CefShutdown()",
    )
    ce2.advance_to(3.05)
    ptk_assert(
        ce2.released_after_unload and ce2.registrations[0].released,
        "CE-2 failed: SnapshotDevToolsObserver did not release CefRegistration after cef_unload_library()",
    )

    # Step 3 (CE-3): CEFEngineAdapter.handle(for:) resurrects closed handles and pollutes privacyStats
    ce3 = _BaselineCEFAdapterHandleModel()
    raw_bytes = bytearray(prng.next_uint64().to_bytes(8, "big") + prng.next_uint64().to_bytes(8, "big"))
    raw_bytes[6] = (raw_bytes[6] & 0x0F) | 0x40
    raw_bytes[8] = (raw_bytes[8] & 0x3F) | 0x80
    priv_uuid = uuid.UUID(bytes=bytes(raw_bytes))
    priv_tab_str = str(priv_uuid).upper()
    tracker_host = "doubleclick.net"
    private_page_host = prng.next_hostname(include_ips=False, include_local=False)

    ce3.create_tab(priv_uuid, window_id="private-win-1", is_private=True)
    ce3.enqueue_io_tracker_block(
        priv_tab_str,
        tracker_host,
        f"https://{tracker_host}/pixel.gif",
        private_page_host,
    )
    ce3.destroy_tab(priv_uuid)
    ptk_assert(
        priv_tab_str not in ce3.tab_handles_by_string and priv_uuid not in ce3.handle_to_location,
        "Closed tab should be absent from tabHandlesByString and handleToLocation",
    )
    resurrected = ce3.drain_main_queue()
    ptk_assert(
        resurrected == [priv_uuid]
        and (tracker_host, private_page_host) in ce3.privacy_stats_records,
        "CE-3 failed: handle(for:) did not resurrect closed handle or leak private pageHost",
    )

    return (
        f"baseline={BASELINE_COMMIT}; "
        f"CE1(destroyed={t1_id}->bound_to={t2_id}, orphaned_browser_id={b2.browser_id}); "
        f"CE2(shutdown_delay={shutdown_delay:.2f}s<3.0s, live_regs_at_CefShutdown={live_at_shutdown}, released_after_unload={ce2.released_after_unload}); "
        f"CE3(resurrected_closed_uuid={priv_tab_str}, leaked_private_host={private_page_host}); "
        f"HEAD_R2_eliminated={len(ELIMINATED_CEF_FILES)}_files"
    )


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--mode" not in args:
        args = ["--mode", "invariants", *args]
    sys.exit(ptk.run_main(args))
