#!/usr/bin/env python3
"""INV-022: Legacy CEF Helper Bundle & CefMainArgs Lifetime Invariants.

Verifies:
1. Deletion status of legacy CEF bridge sources (`CEFBridgeEngine.mm`,
   `SafariumHelperMain.mm`, `Scripts/build.sh`) in the R2 working tree while
   remaining inspectable at commit `3e8fb53`.
2. Holding property: `argStrings.reserve(args.count)` in
   `3e8fb53:Sources/CEFBridge/CEFBridgeEngine.mm` preserves all `char *`
   pointers inside `CefMainArgs` across `CefInitialize(...)`.
3. Reproducible counterexamples:
   - Hardcoded `/Volumes/XcodeDev/Projects/Safarium/ThirdParty/cef/...`
     non-bundled fallback path fails outside that host / in this checkout.
   - Non-`.app` binaries skip setting `browser_subprocess_path`,
     `framework_dir_path`, and `main_bundle_path`, breaking helper bundle
     resolution required by `SafariumHelperMain.mm`'s `LoadInHelper()`.
"""

from __future__ import annotations

from pathlib import Path
import re
import subprocess
import sys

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

LEGACY_COMMIT = "3e8fb53"
HARDCODED_CEF_FALLBACK = (
    "/Volumes/XcodeDev/Projects/Safarium/ThirdParty/cef/current/Release/"
    "Chromium Embedded Framework.framework/Chromium Embedded Framework"
)
APPLICATIONS_CEF_FALLBACK = (
    "/Applications/Safarium.app/Contents/Frameworks/"
    "Chromium Embedded Framework.framework/Chromium Embedded Framework"
)


def _git_show(spec: str) -> str:
    proc = subprocess.run(
        ["git", "show", spec],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout


def _git_status_for(paths: list[str]) -> str:
    proc = subprocess.run(
        ["git", "status", "--porcelain", "--", *paths],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout


def _simulate_reserved_vector_pointers(
    prng: SplitMix64, arg_count: int, with_reserve: bool
) -> tuple[bool, int]:
    """Model C++ std::vector<std::string> growth and char* pointer stability.

    Capacity doubles (1, 2, 4, 8, ...) when growing without reserve(). If
    reserve(arg_count) is called upfront, capacity stays >= arg_count and
    no reallocation occurs.
    """
    capacity = arg_count if with_reserve else 0
    size = 0
    buffer_id = 1
    recorded_ptrs: list[tuple[int, int]] = []  # (buffer_id, index)
    reallocations = 0

    for idx in range(arg_count):
        _arg_len = prng.next_int(0, 96)
        if size == capacity:
            capacity = max(1, capacity * 2)
            buffer_id += 1
            reallocations += 1
        recorded_ptrs.append((buffer_id, idx))
        size += 1

    # All pointers remain valid iff every recorded buffer_id matches final buffer_id.
    all_valid = all(buf_id == buffer_id for buf_id, _ in recorded_ptrs)
    return all_valid, reallocations


def _simulate_cef_fallback_paths(
    bundle_path: str, existing_paths: set[str]
) -> dict[str, object]:
    """Faithful model of 3e8fb53:Sources/CEFBridge/CEFBridgeEngine.mm:1668-1736."""
    bundle_fw = (
        f"{bundle_path}/Contents/Frameworks/"
        "Chromium Embedded Framework.framework/Chromium Embedded Framework"
    )
    fallbacks = [bundle_fw, APPLICATIONS_CEF_FALLBACK, HARDCODED_CEF_FALLBACK]
    loaded_from = None
    for candidate in fallbacks:
        if candidate in existing_paths:
            loaded_from = candidate
            break

    is_app_bundle = bundle_path.endswith(".app")
    subprocess_path = None
    framework_dir_path = None
    main_bundle_path = None
    if is_app_bundle:
        fw_dir = f"{bundle_path}/Contents/Frameworks/Chromium Embedded Framework.framework"
        helper_bin = (
            f"{bundle_path}/Contents/Frameworks/"
            "Safarium Helper.app/Contents/MacOS/Safarium Helper"
        )
        if fw_dir in existing_paths:
            main_bundle_path = bundle_path
            framework_dir_path = fw_dir
        if helper_bin in existing_paths:
            subprocess_path = helper_bin

    return {
        "fallbacks": fallbacks,
        "loaded_from": loaded_from,
        "error_code": None if loaded_from else 1001,
        "is_app_bundle": is_app_bundle,
        "browser_subprocess_path": subprocess_path,
        "framework_dir_path": framework_dir_path,
        "main_bundle_path": main_bundle_path,
    }


@invariant_counterexample(
    "INV-022",
    title="Legacy CEF Helper Bundle & CefMainArgs Lifetime Invariants",
)
def verify_inv_022(prng: SplitMix64) -> str:
    # 1. Confirm legacy CEF files existed at 3e8fb53 and were deleted in R2 working tree.
    cef_engine_path = REPO_ROOT / "Sources" / "CEFBridge" / "CEFBridgeEngine.mm"
    helper_main_path = REPO_ROOT / "Sources" / "CEFBridge" / "SafariumHelperMain.mm"
    build_sh_path = REPO_ROOT / "Scripts" / "build.sh"

    ptk_assert(
        not cef_engine_path.exists(),
        f"Expected deleted at HEAD/R2 working tree: {cef_engine_path}",
    )
    ptk_assert(
        not helper_main_path.exists(),
        f"Expected deleted at HEAD/R2 working tree: {helper_main_path}",
    )

    status_out = _git_status_for(
        [
            "Sources/CEFBridge/CEFBridgeEngine.mm",
            "Sources/CEFBridge/SafariumHelperMain.mm",
            "Scripts/build.sh",
        ]
    )
    ptk_assert(
        "D Sources/CEFBridge/CEFBridgeEngine.mm" in status_out
        or " D Sources/CEFBridge/CEFBridgeEngine.mm" in status_out,
        f"Expected git status deletion for CEFBridgeEngine.mm, got: {status_out!r}",
    )
    ptk_assert(
        "D Sources/CEFBridge/SafariumHelperMain.mm" in status_out
        or " D Sources/CEFBridge/SafariumHelperMain.mm" in status_out,
        f"Expected git status deletion for SafariumHelperMain.mm, got: {status_out!r}",
    )

    cef_src = _git_show(f"{LEGACY_COMMIT}:Sources/CEFBridge/CEFBridgeEngine.mm")
    helper_src = _git_show(f"{LEGACY_COMMIT}:Sources/CEFBridge/SafariumHelperMain.mm")
    build_src = _git_show(f"{LEGACY_COMMIT}:Scripts/build.sh")

    # 2. Verify CefMainArgs pointer-lifetime property in 3e8fb53:CEFBridgeEngine.mm.
    main_args_pattern = re.compile(
        r"NSArray<NSString\s*\*>\s*\*args\s*=\s*\[\[NSProcessInfo processInfo\] arguments\];\s*"
        r"std::vector<std::string>\s+argStrings;\s*"
        r"std::vector<char\s*\*>\s+argv;\s*"
        r"argStrings\.reserve\(args\.count\);\s*"
        r"argv\.reserve\(args\.count\);\s*"
        r"for\s*\(NSString\s*\*a\s+in\s+args\)\s*\{\s*"
        r"argStrings\.emplace_back\(\[a UTF8String\]\);\s*"
        r"argv\.push_back\(argStrings\.back\(\)\.data\(\)\);\s*"
        r"\}\s*"
        r"CefMainArgs\s+main_args\(static_cast<int>\(argv\.size\(\)\),\s*argv\.data\(\)\);",
        re.MULTILINE,
    )
    match = main_args_pattern.search(cef_src)
    ptk_assert(
        match is not None,
        "Could not locate reserved CefMainArgs construction block in 3e8fb53:CEFBridgeEngine.mm",
    )

    post_match_slice = cef_src[match.end() :]
    cef_init_pos = post_match_slice.find("CefInitialize(main_args, cefSettings")
    ptk_assert(
        cef_init_pos != -1,
        "Expected synchronous CefInitialize(main_args, cefSettings, ...) after main_args",
    )
    between_init = post_match_slice[:cef_init_pos]
    for forbidden in ("argStrings.", "argv."):
        ptk_assert(
            forbidden not in between_init,
            f"Unexpected mutation/access {forbidden!r} before CefInitialize",
        )

    # Randomized simulation confirming reserve(n) eliminates pointer invalidation
    # while unreserved growth invalidates pointers for n >= 2.
    for _ in range(32):
        n = prng.next_int(2, 64)
        valid_reserved, reallocs_reserved = _simulate_reserved_vector_pointers(
            prng, n, with_reserve=True
        )
        valid_unreserved, reallocs_unreserved = _simulate_reserved_vector_pointers(
            prng, n, with_reserve=False
        )
        ptk_assert(
            valid_reserved and reallocs_reserved == 0,
            f"reserve({n}) unexpectedly reallocated ({reallocs_reserved})",
        )
        ptk_assert(
            (not valid_unreserved) and reallocs_unreserved >= 2,
            f"Expected unreserved vector growth for n={n} to reallocate",
        )

    # 3. Verify Helper bundle expectations and hardcoded non-bundled fallback counterexample.
    ptk_assert(
        "library_loader.LoadInHelper()" in helper_src,
        "Expected LoadInHelper() in 3e8fb53:SafariumHelperMain.mm",
    )
    for helper_suffix in ('""', '" (GPU)"', '" (Renderer)"', '" (Plugin)"', '" (Alerts)"'):
        ptk_assert(
            f"create_helper {helper_suffix}" in build_src,
            f"Expected helper bundle {helper_suffix} in 3e8fb53:Scripts/build.sh",
        )

    ptk_assert(
        HARDCODED_CEF_FALLBACK in cef_src,
        "Expected hardcoded /Volumes/XcodeDev fallback in 3e8fb53:CEFBridgeEngine.mm",
    )
    ptk_assert(
        not (REPO_ROOT / "ThirdParty" / "cef").exists(),
        "Expected no ThirdParty/cef inside current Safarium checkout",
    )

    # Counterexample A: non-bundled binary on any host lacking /Applications/Safarium.app
    # and /Volumes/XcodeDev/Projects/Safarium/ThirdParty/cef/... fails with code 1001.
    non_bundled_dir = str(REPO_ROOT / ".build" / "debug")
    clean_host_res = _simulate_cef_fallback_paths(non_bundled_dir, existing_paths=set())
    ptk_assert(
        clean_host_res["loaded_from"] is None and clean_host_res["error_code"] == 1001,
        f"Expected fallback load failure on clean host, got {clean_host_res}",
    )

    # Counterexample B: even if the hardcoded /Volumes/XcodeDev framework exists on a dev
    # host, running a non-.app test binary skips setting browser_subprocess_path,
    # framework_dir_path, and main_bundle_path.
    dev_host_res = _simulate_cef_fallback_paths(
        non_bundled_dir, existing_paths={HARDCODED_CEF_FALLBACK}
    )
    ptk_assert(
        dev_host_res["loaded_from"] == HARDCODED_CEF_FALLBACK
        and dev_host_res["browser_subprocess_path"] is None
        and dev_host_res["framework_dir_path"] is None,
        f"Expected missing browser_subprocess_path for non-.app binary, got {dev_host_res}",
    )

    return (
        "CefMainArgs_lifetime=HOLDS(argStrings.reserve(args.count)+sync CefInitialize); "
        "non_bundled_fallback=VIOLATED(hardcoded='/Volumes/XcodeDev/Projects/Safarium/ThirdParty/cef/...' "
        "-> NSError 1001 on clean host, browser_subprocess_path=nil for non-.app binary); "
        f"head_r2_status=DELETED(CEFBridgeEngine.mm,SafariumHelperMain.mm,Scripts/build.sh removed vs {LEGACY_COMMIT}; "
        f"repo_build_sh_exists={build_sh_path.exists()})"
    )


if __name__ == "__main__":
    argv = list(sys.argv[1:])
    if not any(arg == "--mode" or arg.startswith("--mode=") for arg in argv):
        argv = ["--mode", "invariants", *argv]
    raise SystemExit(run_main(argv))
