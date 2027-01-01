#!/usr/bin/env python3
"""INV-024: Build Script Partitioning & Chromium Patch Hook Wiring counterexample verifier.

Audits HEAD across all INV-024 clauses:
1. Build script portability & source partitioning:
   - Legacy Scripts/build.sh (which hardcoded /Volumes/XcodeDev/Projects/Safarium) is deleted.
   - Scripts/build_native_ui_framework.sh resolves PROJECT_ROOT dynamically, supports arm64/x86_64
     via SAFARIUM_ARCH / uname -m, excludes CEF-specific Swift files (SafariumApp.swift,
     CEFEngineAdapter.swift), defines -DSAFARIUM_NATIVE_FRAMEWORK, and passes `bash -n`.
2. Patch series & git apply --check applicability:
   - chromium/patches/series lists safarium-chrome-bridge-sources.patch before safarium-chrome-hooks.patch.
   - safarium-chrome-bridge-sources.patch applies cleanly (`git apply --check`) onto an empty repo.
   - safarium-chrome-hooks.patch has exact unified-diff hunk arithmetic and applies cleanly
     (`git apply --check`) onto a synthetic Chromium pre-image reconstructed from its hunks.
3. Reproduces concrete HEAD counterexamples:
   - Unwired hooks: TrySafariumSeparateTabFullscreen, SafariumChromeBridge::OnFullscreenStateChanged,
     and SafariumChromeBridge::FocusLocationBar are declared/implemented in
     safarium-chrome-bridge-sources.patch, yet have 0 call sites in safarium-chrome-hooks.patch
     (or any other patch under chromium/patches/).
   - Hardcoded dialog_top_ = 52 in browser_view_layout_impl.cc when viewport is hidden/empty.
   - Shared single 1x1 extension_anchor_view_ per BrowserEntry mutated in-place before ExecuteUserAction.
"""

from __future__ import annotations

from pathlib import Path
import re
import subprocess
import sys
import tempfile
from typing import Dict, List, Tuple

REPO_ROOT = Path(__file__).resolve().parents[3]
FIXTURES_DIR = REPO_ROOT / "Tests" / "Fixtures"
if str(FIXTURES_DIR) not in sys.path:
    sys.path.insert(0, str(FIXTURES_DIR))

from property_test_kit import (  # noqa: E402
    SplitMix64,
    invariant_counterexample,
    ptk_assert,
    run_main,
)


def _extract_added_lines_by_file(patch_text: str) -> Dict[str, List[Tuple[int, str]]]:
    """Return {target_rel_path: [(patch_line_no, line_without_plus), ...]} for '+' lines."""
    by_file: Dict[str, List[Tuple[int, str]]] = {}
    cur_file: str | None = None
    for idx, line in enumerate(patch_text.splitlines(), start=1):
        if line.startswith("+++ b/"):
            cur_file = line[6:].strip()
            by_file.setdefault(cur_file, [])
        elif line.startswith("+++ /dev/null"):
            cur_file = None
        elif cur_file is not None and line.startswith("+") and not line.startswith("+++ "):
            by_file[cur_file].append((idx, line[1:]))
    return by_file


def _build_synthetic_preimage_from_patch(patch_text: str, dest_dir: Path) -> List[str]:
    """Reconstruct minimal pre-image files from unified diff hunks and verify hunk arithmetic."""
    files: Dict[str, Dict[int, List[str]]] = {}
    cur_file: str | None = None
    lines = patch_text.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("--- a/"):
            cur_file = line[6:].strip()
            ptk_assert(
                i + 1 < len(lines) and lines[i + 1].startswith(f"+++ b/{cur_file}"),
                f"Malformed file header at line {i + 1}: {line}",
            )
            files.setdefault(cur_file, {})
            i += 2
            continue
        m = re.match(r"^@@ -(\d+),(\d+) \+(\d+),(\d+) @@", line)
        if m and cur_file is not None:
            old_start, old_len, _new_start, new_len = map(int, m.groups())
            i += 1
            old_body: List[str] = []
            new_count = 0
            while i < len(lines) and not lines[i].startswith(("--- a/", "@@ ")):
                hl = lines[i]
                if hl.startswith(" "):
                    old_body.append(hl[1:])
                    new_count += 1
                elif hl.startswith("-"):
                    old_body.append(hl[1:])
                elif hl.startswith("+"):
                    new_count += 1
                else:
                    raise AssertionError(f"Unexpected diff line at {i + 1}: {hl!r}")
                i += 1
            ptk_assert(
                len(old_body) == old_len and new_count == new_len,
                f"Hunk length mismatch in {cur_file}@{old_start}: "
                f"got (-{len(old_body)}, +{new_count}), expected (-{old_len}, +{new_len})",
            )
            files[cur_file][old_start] = old_body
            continue
        i += 1

    for rel, hunks in files.items():
        max_end = max(start + len(body) - 1 for start, body in hunks.items())
        buf = [f"// placeholder {k}" for k in range(1, max_end + 1)]
        for start, body in hunks.items():
            for offset, text in enumerate(body):
                buf[start - 1 + offset] = text
        target = dest_dir / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text("\n".join(buf) + "\n", encoding="utf-8")

    return sorted(files.keys())


def _verify_build_script_partitioning_and_portability() -> Dict[str, object]:
    legacy_build_sh = REPO_ROOT / "Scripts" / "build.sh"
    ptk_assert(
        not legacy_build_sh.exists(),
        f"Expected legacy Scripts/build.sh to be deleted, but found {legacy_build_sh}",
    )

    build_script = REPO_ROOT / "Scripts" / "build_native_ui_framework.sh"
    ptk_assert(build_script.is_file(), f"Missing {build_script}")
    script_text = build_script.read_text(encoding="utf-8")

    # Syntax check via bash -n
    bash_check = subprocess.run(
        ["bash", "-n", str(build_script)],
        text=True,
        capture_output=True,
        check=False,
    )
    ptk_assert(
        bash_check.returncode == 0,
        f"build_native_ui_framework.sh failed bash -n: {bash_check.stderr}",
    )

    # Portability checks: dynamic SCRIPT_DIR / PROJECT_ROOT, dynamic ARCH, no hardcoded repo path
    ptk_assert('SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"' in script_text,
               "build_native_ui_framework.sh missing dynamic SCRIPT_DIR")
    ptk_assert('PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"' in script_text,
               "build_native_ui_framework.sh missing dynamic PROJECT_ROOT")
    ptk_assert('ARCH="${SAFARIUM_ARCH:-$(uname -m)}"' in script_text,
               "build_native_ui_framework.sh missing portable ARCH resolution")
    ptk_assert("/Volumes/XcodeDev/Projects/Safarium" not in script_text,
               "build_native_ui_framework.sh must not hardcode /Volumes/XcodeDev/Projects/Safarium")

    # Source partitioning checks: excludes CEF files & defines -DSAFARIUM_NATIVE_FRAMEWORK
    ptk_assert("*/Sources/Safarium/App/SafariumApp.swift|*/Sources/Safarium/Engine/CEFEngineAdapter.swift" in script_text,
               "build_native_ui_framework.sh missing CEF exclusion filter")
    ptk_assert("-DSAFARIUM_NATIVE_FRAMEWORK" in script_text,
               "build_native_ui_framework.sh missing -DSAFARIUM_NATIVE_FRAMEWORK")

    # Verify excluded files do not exist / are excluded cleanly from active Swift set
    all_swift = sorted((REPO_ROOT / "Sources" / "Safarium").rglob("*.swift"))
    excluded_names = {"SafariumApp.swift", "CEFEngineAdapter.swift"}
    partitioned = [p for p in all_swift if p.name not in excluded_names]
    ptk_assert(len(partitioned) > 0, "Expected non-empty active Swift source list")
    for p in partitioned:
        txt = p.read_text(encoding="utf-8", errors="replace")
        ptk_assert("CEFEngineAdapter" not in txt, f"Active native file {p} references CEFEngineAdapter")

    return {
        "legacy_build_sh_deleted": True,
        "native_swift_count": len(partitioned),
    }


def _verify_patch_applicability() -> Dict[str, object]:
    series_path = REPO_ROOT / "chromium" / "patches" / "series"
    ptk_assert(series_path.is_file(), f"Missing {series_path}")
    series_lines = [ln.strip() for ln in series_path.read_text(encoding="utf-8").splitlines() if ln.strip() and not ln.strip().startswith("#")]
    bridge_rel = "safarium/safarium-chrome-bridge-sources.patch"
    hooks_rel = "safarium/safarium-chrome-hooks.patch"
    ptk_assert(bridge_rel in series_lines and hooks_rel in series_lines,
               f"series missing safarium patches: {series_lines}")
    ptk_assert(series_lines.index(bridge_rel) < series_lines.index(hooks_rel),
               "safarium-chrome-bridge-sources.patch must precede safarium-chrome-hooks.patch in series")

    bridge_patch = REPO_ROOT / "chromium" / "patches" / bridge_rel
    hooks_patch = REPO_ROOT / "chromium" / "patches" / hooks_rel
    ptk_assert(bridge_patch.is_file() and hooks_patch.is_file(), "Missing safarium patch files")

    with tempfile.TemporaryDirectory(prefix="safarium_inv024_") as td:
        td_path = Path(td)
        # 1. bridge-sources creates 6 new files; verify `git apply --check` on fresh repo.
        bridge_repo = td_path / "bridge"
        bridge_repo.mkdir()
        subprocess.run(["git", "init", "-q"], cwd=bridge_repo, check=True)
        res_bridge = subprocess.run(
            ["git", "apply", "--check", str(bridge_patch)],
            cwd=bridge_repo,
            text=True,
            capture_output=True,
            check=False,
        )
        ptk_assert(
            res_bridge.returncode == 0,
            f"safarium-chrome-bridge-sources.patch failed git apply --check: {res_bridge.stderr}",
        )

        # 2. hooks patch edits 7 Chromium files; build synthetic pre-image and run `git apply --check`.
        hooks_repo = td_path / "hooks"
        hooks_repo.mkdir()
        subprocess.run(["git", "init", "-q"], cwd=hooks_repo, check=True)
        patched_files = _build_synthetic_preimage_from_patch(hooks_patch.read_text(encoding="utf-8"), hooks_repo)
        subprocess.run(["git", "add", "."], cwd=hooks_repo, check=True)
        res_hooks = subprocess.run(
            ["git", "apply", "--check", str(hooks_patch)],
            cwd=hooks_repo,
            text=True,
            capture_output=True,
            check=False,
        )
        ptk_assert(
            res_hooks.returncode == 0,
            f"safarium-chrome-hooks.patch failed git apply --check: {res_hooks.stderr}",
        )

    return {
        "bridge_patch_git_apply_check": "ok",
        "hooks_patch_git_apply_check": "ok",
        "hooks_patched_files": patched_files,
    }


@invariant_counterexample(
    "INV-024",
    title="Build script partitioning/portability holds & patches apply, while 3 bridge hooks are unwired and dialog_top_=52 is hardcoded",
)
def verify_inv_024(_prng: SplitMix64) -> str:
    build_info = _verify_build_script_partitioning_and_portability()
    patch_info = _verify_patch_applicability()

    bridge_patch_path = REPO_ROOT / "chromium" / "patches" / "safarium" / "safarium-chrome-bridge-sources.patch"
    hooks_patch_path = REPO_ROOT / "chromium" / "patches" / "safarium" / "safarium-chrome-hooks.patch"
    bridge_text = bridge_patch_path.read_text(encoding="utf-8")
    hooks_text = hooks_patch_path.read_text(encoding="utf-8")

    bridge_added = _extract_added_lines_by_file(bridge_text)
    hooks_added = _extract_added_lines_by_file(hooks_text)

    # Verify declarations exist in safarium_hooks.h and safarium_chrome_bridge.h
    hooks_h_lines = "\n".join(line for _, line in bridge_added["chrome/browser/ui/safarium/safarium_hooks.h"])
    bridge_h_lines = "\n".join(line for _, line in bridge_added["chrome/browser/ui/safarium/safarium_chrome_bridge.h"])
    bridge_mm_lines = bridge_added["chrome/browser/ui/safarium/safarium_chrome_bridge.mm"]

    ptk_assert("TrySafariumSeparateTabFullscreen(" in hooks_h_lines, "Expected TrySafariumSeparateTabFullscreen in safarium_hooks.h")
    ptk_assert("OnFullscreenStateChanged(" in bridge_h_lines, "Expected OnFullscreenStateChanged in safarium_chrome_bridge.h")
    ptk_assert("FocusLocationBar(" in bridge_h_lines, "Expected FocusLocationBar in safarium_chrome_bridge.h")

    # Gather all '+' lines in safarium-chrome-hooks.patch AND any other patch under chromium/patches/
    other_patch_added: List[Tuple[str, int, str]] = []
    for p in sorted((REPO_ROOT / "chromium" / "patches").rglob("*.patch")):
        if p.resolve() == bridge_patch_path.resolve():
            continue
        rel_p = str(p.relative_to(REPO_ROOT))
        for target_file, entries in _extract_added_lines_by_file(p.read_text(encoding="utf-8")).items():
            for ln, txt in entries:
                other_patch_added.append((f"{rel_p}:{target_file}", ln, txt))

    def find_call_sites(symbol: str) -> List[str]:
        hits: List[str] = []
        pat = re.compile(rf"\b{re.escape(symbol)}\s*\(")
        for src, ln, txt in other_patch_added:
            if pat.search(txt):
                hits.append(f"{src}:{ln}")
        return hits

    # Counterexample 1: 3 declared bridge hooks are never called in safarium-chrome-hooks.patch (or any other patch)
    missing_hooks: List[str] = []
    for sym in ("TrySafariumSeparateTabFullscreen", "OnFullscreenStateChanged", "FocusLocationBar"):
        sites = find_call_sites(sym)
        ptk_assert(len(sites) == 0, f"Unexpectedly found external call sites for {sym}: {sites}")
        missing_hooks.append(sym)

    # Also verify FocusLocationBar has 0 call sites even inside safarium_chrome_bridge.mm
    focus_calls_in_mm = [
        (ln, txt)
        for ln, txt in bridge_mm_lines
        if re.search(r"\bFocusLocationBar\s*\(", txt)
        and not txt.lstrip().startswith("void ")
    ]
    ptk_assert(len(focus_calls_in_mm) == 0, f"FocusLocationBar called unexpectedly in bridge.mm: {focus_calls_in_mm}")

    # Verify wired hooks for contrast (ensures we aren't mis-parsing)
    for wired_sym in (
        "IsSafariumActiveForBrowserView",
        "GetSafariumViewportRect",
        "NotifySafariumHoverURL",
        "GetSafariumExtensionAnchorView",
        "OnBrowserViewAddedToWidget",
        "OnBrowserViewRemovedFromWidget",
        "OnBrowserViewActivationChanged",
    ):
        ptk_assert(len(find_call_sites(wired_sym)) >= 1, f"Expected {wired_sym} to be wired in hooks patch")

    # Counterexample 2: browser_view_layout_impl.cc hardcodes `dialog_top_ = 52;` in the hidden-viewport branch
    layout_lines = hooks_added["chrome/browser/ui/views/frame/layout/browser_view_layout_impl.cc"]
    hardcoded_dialog_top_lines = [
        (ln, txt.strip())
        for ln, txt in layout_lines
        if re.search(r"\bdialog_top_\s*=\s*52\s*;", txt)
    ]
    ptk_assert(
        len(hardcoded_dialog_top_lines) >= 1,
        "Expected hardcoded `dialog_top_ = 52;` in browser_view_layout_impl.cc hunk",
    )

    # Verify it sits inside the hidden-viewport else branch (after `SetBoundsRect(gfx::Rect());`)
    hidden_idx = next(
        (i for i, (_, txt) in enumerate(layout_lines) if "multi_contents_view->SetBoundsRect(gfx::Rect())" in txt),
        None,
    )
    ptk_assert(hidden_idx is not None, "Expected empty multi_contents_view SetBoundsRect in hidden-viewport branch")
    dialog_idx = next(
        (i for i, (_, txt) in enumerate(layout_lines) if re.search(r"\bdialog_top_\s*=\s*52\s*;", txt)),
        None,
    )
    ptk_assert(dialog_idx is not None and dialog_idx > hidden_idx,
               "Expected dialog_top_ = 52 in hidden-viewport branch after SetBoundsRect(gfx::Rect())")

    # Counterexample 3: Single shared 1x1 extension_anchor_view_ per BrowserEntry mutated in-place
    single_anchor_create = [
        ln for ln, txt in bridge_mm_lines
        if "anchor->SetBoundsRect(gfx::Rect(0, 0, 1, 1))" in txt
    ]
    single_anchor_mutate = [
        ln for ln, txt in bridge_mm_lines
        if "entry->extension_anchor_view()->SetBoundsRect(ar)" in txt
    ]
    ptk_assert(
        bool(single_anchor_create) and bool(single_anchor_mutate),
        "Expected single shared 1x1 extension_anchor_view_ mutated in-place by TriggerExtensionAction",
    )

    return (
        f"build_sh_deleted={build_info['legacy_build_sh_deleted']}; "
        f"native_swift_files={build_info['native_swift_count']}; "
        f"git_apply_check=(bridge:{patch_info['bridge_patch_git_apply_check']},hooks:{patch_info['hooks_patch_git_apply_check']}); "
        f"unwired_hooks_in_chromium_patches={missing_hooks} (0 call sites); "
        f"hardcoded_dialog_top={hardcoded_dialog_top_lines[0][1]}@hooks_patch_line_{hardcoded_dialog_top_lines[0][0]}; "
        f"shared_1x1_extension_anchor=bridge_patch_lines({single_anchor_create[0]},{single_anchor_mutate[0]})"
    )


if __name__ == "__main__":
    argv = list(sys.argv[1:])
    if "--mode" not in argv:
        argv = ["--mode", "invariants", *argv]
    sys.exit(run_main(argv))
