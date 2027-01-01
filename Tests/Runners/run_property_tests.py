#!/usr/bin/env python3
"""Canonical R3 property test runner for Safarium (BUG-001..BUG-084).

Discovers and executes sharded Swift, C++/ObjC++, and Python property tests
under Tests/PropertyTests/, with support for `--verify-prefix` to assert
all 84 pre-fix (<commit>~1) checks FAIL while all 84 HEAD checks PASS.
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
TESTS_DIR = REPO_ROOT / "Tests"
FIXTURES_DIR = TESTS_DIR / "Fixtures"
PROPERTY_TESTS_DIR = TESTS_DIR / "PropertyTests"
SOURCES_DIR = REPO_ROOT / "Sources"
SAFARIUM_DIR = SOURCES_DIR / "Safarium"
ABI_DIR = SOURCES_DIR / "NativeChromiumABI"
ABI_HEADER = ABI_DIR / "SafariumChromeABI.h"
TRACKER_BLOCKER_MM = SOURCES_DIR / "CEFBridge" / "TrackerBlocker.mm"

EXPECTED_BUG_IDS = [f"BUG-{i:03d}" for i in range(1, 85)]
DEFAULT_SEED = "0x5AFA121020260001"


def build_env() -> Dict[str, str]:
    env = os.environ.copy()
    if not env.get("DEVELOPER_DIR"):
        xcode_dev = Path("/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer")
        if xcode_dev.is_dir():
            env["DEVELOPER_DIR"] = str(xcode_dev)
    return env


def run_cmd(
    cmd: Sequence[str],
    env: Optional[Dict[str, str]] = None,
    cwd: Optional[Path] = None,
    check: bool = False,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        list(cmd),
        env=env,
        cwd=str(cwd) if cwd else None,
        text=True,
        capture_output=True,
        check=check,
    )


def resolve_toolchain(env: Dict[str, str]) -> Tuple[str, str, str, str]:
    arch = env.get("SAFARIUM_ARCH") or platform.machine()
    sdk = run_cmd(["xcrun", "--show-sdk-path"], env=env, check=True).stdout.strip()
    swiftc = run_cmd(["xcrun", "--find", "swiftc"], env=env, check=True).stdout.strip()
    clangxx = run_cmd(["xcrun", "--find", "clang++"], env=env, check=True).stdout.strip()
    return arch, sdk, swiftc, clangxx


def active_safarium_swift_sources(repo_root: Path = REPO_ROOT) -> List[Path]:
    saf_dir = repo_root / "Sources" / "Safarium"
    excluded = {
        (saf_dir / "App" / "SafariumApp.swift").resolve(),
        (saf_dir / "Engine" / "CEFEngineAdapter.swift").resolve(),
    }
    files: List[Path] = []
    if not saf_dir.is_dir():
        return files
    for p in sorted(saf_dir.rglob("*.swift")):
        if p.resolve() in excluded:
            continue
        files.append(p)
    return files


def parse_shard_directives(path: Path) -> Dict[str, str]:
    directives: Dict[str, str] = {}
    try:
        with path.open("r", encoding="utf-8", errors="replace") as fh:
            for idx, line in enumerate(fh):
                if idx >= 40:
                    break
                m = re.search(r"PTK_PREFIX_COMMIT\s*:\s*([0-9a-fA-F]{7,40})", line)
                if m:
                    directives["prefix_commit"] = m.group(1)
                m2 = re.search(r"PTK_PREFIX_MODE\s*:\s*(\w+)", line)
                if m2:
                    directives["prefix_mode"] = m2.group(1)
    except OSError:
        pass
    return directives


def has_swift_at_main(path: Path) -> bool:
    text = path.read_text(encoding="utf-8", errors="replace")
    return bool(re.search(r"^\s*@main\b", text, re.MULTILINE))


def find_swift_register_funcs(paths: Sequence[Path]) -> List[str]:
    funcs: List[str] = []
    pattern = re.compile(
        r"^\s*(?:public\s+|internal\s+)?func\s+(register[A-Za-z0-9_]*)\s*\(\s*(?:_\s+\w+|\w+)\s*:\s*PropertyTestRegistry\s*\)",
        re.MULTILINE,
    )
    for p in paths:
        text = p.read_text(encoding="utf-8", errors="replace")
        for m in pattern.finditer(text):
            funcs.append(m.group(1))
    return funcs


def has_cpp_main(path: Path) -> bool:
    text = path.read_text(encoding="utf-8", errors="replace")
    return bool(re.search(r"\bint\s+main\s*\(", text) or re.search(r"\bPTK_MAIN\s*\(", text))


def discover_shards(root: Path) -> Dict[str, List[Path]]:
    swift_shards: List[Path] = []
    cpp_shards: List[Path] = []
    py_shards: List[Path] = []
    if not root.is_dir():
        return {"swift": swift_shards, "cpp": cpp_shards, "python": py_shards}

    for p in sorted(root.rglob("*")):
        if not p.is_file():
            continue
        if any(part.startswith(".") or part == "__pycache__" for part in p.relative_to(root).parts):
            continue
        if p.suffix == ".swift":
            swift_shards.append(p)
        elif p.suffix in (".cpp", ".cc", ".mm"):
            cpp_shards.append(p)
        elif p.suffix == ".py":
            if p.name == "__init__.py" or p.name.startswith("_"):
                continue
            py_shards.append(p)

    return {"swift": swift_shards, "cpp": cpp_shards, "python": py_shards}


class WorktreeCache:
    def __init__(self, base_tmp: Path, env: Dict[str, str]) -> None:
        self.base_tmp = base_tmp
        self.env = env
        self.worktrees: Dict[str, Path] = {}

    def get_prefix_worktree(self, commit: str) -> Path:
        key = f"{commit}~1"
        if key in self.worktrees:
            return self.worktrees[key]
        wt_dir = self.base_tmp / f"wt_{commit[:10]}_prefix"
        res = run_cmd(
            ["git", "-C", str(REPO_ROOT), "worktree", "add", "--detach", str(wt_dir), key],
            env=self.env,
        )
        if res.returncode != 0:
            raise RuntimeError(f"git worktree add {key} failed:\n{res.stderr}")
        self.worktrees[key] = wt_dir
        return wt_dir

    def cleanup(self) -> None:
        for wt_dir in self.worktrees.values():
            run_cmd(
                ["git", "-C", str(REPO_ROOT), "worktree", "remove", "--force", str(wt_dir)],
                env=self.env,
            )
        if self.worktrees:
            run_cmd(["git", "-C", str(REPO_ROOT), "worktree", "prune"], env=self.env)
        self.worktrees.clear()


def compile_swift_binary(
    swiftc: str,
    arch: str,
    sdk: str,
    repo_root: Path,
    shard_paths: Sequence[Path],
    output_bin: Path,
    work_dir: Path,
    env: Dict[str, str],
    needs_driver: bool = True,
) -> None:
    safarium_sources = active_safarium_swift_sources(repo_root)
    abi_dir = repo_root / "Sources" / "NativeChromiumABI"
    abi_header = abi_dir / "SafariumChromeABI.h"
    kit_swift = FIXTURES_DIR / "PropertyTestKit.swift"

    compile_inputs: List[str] = [str(kit_swift)] + [str(p) for p in safarium_sources] + [str(p) for p in shard_paths]

    if needs_driver:
        extra_regs = find_swift_register_funcs(shard_paths)
        reg_lines = "\n".join(f"        {fn}(PropertyTestRegistry.shared)" for fn in extra_regs)
        driver_path = work_dir / f"DriverMain_{output_bin.stem}.swift"
        driver_path.write_text(
            f"""import Foundation

@main
struct PTKSwiftDriverMain {{
    @MainActor
    static func main() {{
{reg_lines}
        let code = PropertyTestCLI.runMain(args: CommandLine.arguments)
        Foundation.exit(code)
    }}
}}
""",
            encoding="utf-8",
        )
        compile_inputs.append(str(driver_path))

    cmd = [
        swiftc,
        "-target",
        f"{arch}-apple-macosx26.0",
        "-sdk",
        sdk,
        "-Onone",
        "-parse-as-library",
        "-DSAFARIUM_NATIVE_FRAMEWORK",
        "-import-objc-header",
        str(abi_header),
        "-Xcc",
        f"-I{abi_dir}",
        *compile_inputs,
        "-framework",
        "AppKit",
        "-framework",
        "Cocoa",
        "-framework",
        "Foundation",
        "-framework",
        "SwiftUI",
        "-framework",
        "QuartzCore",
        "-framework",
        "CoreGraphics",
        "-framework",
        "UniformTypeIdentifiers",
        "-framework",
        "Security",
        "-framework",
        "Combine",
        "-o",
        str(output_bin),
    ]
    res = run_cmd(cmd, env=env)
    if res.returncode != 0:
        raise RuntimeError(f"Swift property test compilation failed ({output_bin.name}):\n{res.stderr}\n{res.stdout}")


def compile_tracker_blocker_obj(
    clangxx: str,
    repo_root: Path,
    obj_path: Path,
    env: Dict[str, str],
) -> None:
    tb_mm = repo_root / "Sources" / "CEFBridge" / "TrackerBlocker.mm"
    cef_dir = repo_root / "Sources" / "CEFBridge"
    cmd = [
        clangxx,
        "-std=c++17",
        "-O2",
        "-Wall",
        "-Wextra",
        "-x",
        "objective-c++",
        "-c",
        str(tb_mm),
        f"-I{cef_dir}",
        "-o",
        str(obj_path),
    ]
    res = run_cmd(cmd, env=env)
    if res.returncode != 0:
        raise RuntimeError(f"TrackerBlocker.mm compilation failed:\n{res.stderr}")


def compile_cpp_binary(
    clangxx: str,
    repo_root: Path,
    tracker_obj: Path,
    shard_paths: Sequence[Path],
    output_bin: Path,
    work_dir: Path,
    env: Dict[str, str],
    needs_driver: bool = True,
) -> None:
    cef_dir = repo_root / "Sources" / "CEFBridge"
    abi_dir = repo_root / "Sources" / "NativeChromiumABI"
    has_objcpp = any(p.suffix == ".mm" for p in shard_paths)

    inputs: List[str] = [str(tracker_obj)]
    for p in shard_paths:
        if p.suffix == ".mm":
            inputs.extend(["-x", "objective-c++", str(p)])
        else:
            inputs.extend(["-x", "c++", str(p)])

    if needs_driver:
        driver_cpp = work_dir / f"driver_{output_bin.stem}.cpp"
        driver_cpp.write_text(
            '#include "property_test_kit.hpp"\nPTK_MAIN()\n',
            encoding="utf-8",
        )
        inputs.extend(["-x", "c++", str(driver_cpp)])

    cmd = [
        clangxx,
        "-std=c++17",
        "-O2",
        "-Wall",
        "-Wextra",
        f"-I{cef_dir}",
        f"-I{abi_dir}",
        f"-I{FIXTURES_DIR}",
        *inputs,
        "-framework",
        "Foundation",
    ]
    if has_objcpp:
        cmd.extend(["-framework", "AppKit"])
    cmd.extend(["-o", str(output_bin)])

    res = run_cmd(cmd, env=env)
    if res.returncode != 0:
        raise RuntimeError(f"C++ property test compilation failed ({output_bin.name}):\n{res.stderr}\n{res.stdout}")


def run_compiled_binary(
    bin_path: Path,
    mode: str,
    seed: str,
    trials: int,
    flt: str,
    work_dir: Path,
    env: Dict[str, str],
    tag: str = "",
) -> List[Dict[str, Any]]:
    suffix = f"_{re.sub(r'[^A-Za-z0-9_-]+', '_', tag)}" if tag else ""
    json_out = work_dir / f"res_{bin_path.stem}_{mode}{suffix}.json"
    if json_out.exists():
        json_out.unlink()
    cmd = [
        str(bin_path),
        "--mode",
        mode,
        "--seed",
        seed,
        "--trials",
        str(trials),
        "--json-out",
        str(json_out),
    ]
    if flt:
        cmd.extend(["--filter", flt])

    run_env = env.copy()
    run_env["SAFARIUM_REPO_ROOT"] = str(REPO_ROOT)
    run_env["SAFARIUM_PTK_MODE"] = mode
    res = run_cmd(cmd, env=run_env)
    if json_out.is_file():
        return json.loads(json_out.read_text(encoding="utf-8"))
    if res.stdout.strip().startswith("["):
        return json.loads(res.stdout)
    if res.returncode != 0:
        raise RuntimeError(f"Binary {bin_path.name} ({mode}, filter={flt or '*'}) exited {res.returncode} without JSON:\n{res.stderr}\n{res.stdout}")
    return []


def list_binary_bug_ids(
    bin_path: Path,
    mode: str,
    env: Dict[str, str],
) -> List[str]:
    run_env = env.copy()
    run_env["SAFARIUM_REPO_ROOT"] = str(REPO_ROOT)
    run_env["SAFARIUM_PTK_MODE"] = mode
    res = run_cmd([str(bin_path), "--list"], env=run_env)
    if res.returncode != 0:
        raise RuntimeError(f"Binary {bin_path.name} --list exited {res.returncode}:\n{res.stderr}\n{res.stdout}")
    bug_ids: List[str] = []
    seen: Set[str] = set()
    for line in res.stdout.splitlines():
        m = re.match(r"^PROP\s+(\S+)\s+(\S+)\s+prefix=(true|false)\b", line.strip())
        if not m:
            continue
        bug_id, _, has_prefix = m.group(1), m.group(2), m.group(3)
        if mode == "prefix" and has_prefix != "true":
            continue
        if bug_id not in seen:
            seen.add(bug_id)
            bug_ids.append(bug_id)
    return bug_ids


def run_python_shard(
    shard_path: Path,
    mode: str,
    seed: str,
    trials: int,
    flt: str,
    work_dir: Path,
    env: Dict[str, str],
) -> List[Dict[str, Any]]:
    json_out = work_dir / f"py_{shard_path.stem}_{mode}.json"
    harness = work_dir / "py_shard_harness.py"
    harness.write_text(
        """import importlib.util
import json
import sys
from pathlib import Path
import unittest

shard_path = Path(sys.argv[1])
mode = sys.argv[2]
seed = sys.argv[3]
trials = sys.argv[4]
flt = sys.argv[5]
json_out = sys.argv[6]

import property_test_kit as ptk
ptk.GLOBAL_REGISTRY.clear()

spec = importlib.util.spec_from_file_location(f"ptk_shard_{shard_path.stem}", str(shard_path))
if spec is None or spec.loader is None:
    raise RuntimeError(f"Unable to import {shard_path}")
mod = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = mod
spec.loader.exec_module(mod)

if ptk.GLOBAL_REGISTRY.properties:
    argv = ["--mode", mode, "--seed", seed, "--trials", trials, "--json-out", json_out]
    if flt:
        argv.extend(["--filter", flt])
    code = ptk.run_main(argv, registry=ptk.GLOBAL_REGISTRY)
    sys.exit(code)

# Fallback: unittest discovery inside the shard (head mode only unless prefix attr exists)
loader = unittest.TestLoader()
suite = loader.loadTestsFromModule(mod)
results = []
if suite.countTestCases() > 0 and mode == "head":
    stream = open("/dev/null", "w", encoding="utf-8")
    runner = unittest.TextTestRunner(stream=stream, verbosity=0)
    ut_res = runner.run(suite)
    stream.close()
    failed_ids = {t.id(): err for t, err in ut_res.failures + ut_res.errors}
    def iter_tests(s):
        for item in s:
            if isinstance(item, unittest.TestSuite):
                yield from iter_tests(item)
            else:
                yield item
    for tc in iter_tests(suite):
        tid = tc.id()
        m_bug = None
        for part in tid.split("."):
            if part.upper().startswith("BUG_") or part.upper().startswith("BUG-"):
                m_bug = part.upper().replace("_", "-")
        is_fail = tid in failed_ids
        results.append({
            "id": m_bug or tid,
            "bug_id": m_bug,
            "prop_id": ("P" + m_bug[4:]) if (m_bug and m_bug.startswith("BUG-")) else None,
            "inv_id": None,
            "title": tid,
            "mode": mode,
            "status": "FAIL" if is_fail else "PASS",
            "trials_run": 1,
            "seed": seed,
            "shrink_steps": 0,
            "counterexample": tid if is_fail else None,
            "message": failed_ids.get(tid, "ok"),
            "elapsed_ms": 0.0,
            "commit": None,
            "language": "python",
        })
Path(json_out).write_text(json.dumps(results, indent=2), encoding="utf-8")
sys.exit(1 if any(r["status"] == "FAIL" for r in results) else 0)
""",
        encoding="utf-8",
    )

    py_env = env.copy()
    existing_pp = py_env.get("PYTHONPATH", "")
    pp_parts = [str(FIXTURES_DIR), str(REPO_ROOT / "Scripts"), str(REPO_ROOT)]
    if existing_pp:
        pp_parts.append(existing_pp)
    py_env["PYTHONPATH"] = os.pathsep.join(pp_parts)
    py_env["SAFARIUM_REPO_ROOT"] = str(REPO_ROOT)
    py_env["SAFARIUM_PTK_MODE"] = mode

    res = run_cmd(
        [sys.executable, str(harness), str(shard_path), mode, seed, str(trials), flt, str(json_out)],
        env=py_env,
        cwd=REPO_ROOT,
    )
    if json_out.is_file():
        return json.loads(json_out.read_text(encoding="utf-8"))
    raise RuntimeError(f"Python shard {shard_path.name} ({mode}) failed without JSON:\n{res.stderr}\n{res.stdout}")


def execute_mode(
    mode: str,
    shards: Dict[str, List[Path]],
    seed: str,
    trials: int,
    flt: str,
    work_dir: Path,
    wt_cache: WorktreeCache,
    env: Dict[str, str],
    arch: str,
    sdk: str,
    swiftc: str,
    clangxx: str,
    verbose: bool,
) -> List[Dict[str, Any]]:
    all_results: List[Dict[str, Any]] = []

    # Separate optional commit-specific prefix shards (`PTK_PREFIX_COMMIT: <hash>`)
    normal_swift: List[Path] = []
    wt_swift: List[Tuple[str, Path]] = []
    for p in shards["swift"]:
        d = parse_shard_directives(p)
        if d.get("prefix_commit"):
            if mode == "prefix":
                wt_swift.append((d["prefix_commit"], p))
        else:
            normal_swift.append(p)

    normal_cpp: List[Path] = []
    wt_cpp: List[Tuple[str, Path]] = []
    for p in shards["cpp"]:
        d = parse_shard_directives(p)
        if d.get("prefix_commit"):
            if mode == "prefix":
                wt_cpp.append((d["prefix_commit"], p))
        else:
            normal_cpp.append(p)

    # 1. Swift unified binary + any @main shards
    if normal_swift:
        solo_swift = [p for p in normal_swift if has_swift_at_main(p)]
        batch_swift = [p for p in normal_swift if not has_swift_at_main(p)]

        if batch_swift:
            swift_bin = work_dir / "swift_property_tests"
            if not swift_bin.exists():
                if verbose:
                    print(f"[build] Compiling {len(batch_swift)} Swift property shards into {swift_bin.name}...")
                compile_swift_binary(swiftc, arch, sdk, REPO_ROOT, batch_swift, swift_bin, work_dir, env, needs_driver=True)
            if flt:
                all_results.extend(run_compiled_binary(swift_bin, mode, seed, trials, flt, work_dir, env, tag=flt))
            else:
                discovered_ids = sorted(list_binary_bug_ids(swift_bin, mode, env))
                if not discovered_ids:
                    all_results.extend(run_compiled_binary(swift_bin, mode, seed, trials, "", work_dir, env))
                else:
                    for i in range(0, len(discovered_ids), 2):
                        pair = discovered_ids[i : i + 2]
                        pair_flt = ",".join(pair)
                        if verbose:
                            print(f"[run] {swift_bin.name} ({mode}) --filter {pair_flt}")
                        all_results.extend(
                            run_compiled_binary(swift_bin, mode, seed, trials, pair_flt, work_dir, env, tag=pair_flt)
                        )

        for idx, p in enumerate(solo_swift):
            solo_bin = work_dir / f"swift_solo_{idx}_{p.stem}"
            if not solo_bin.exists():
                compile_swift_binary(swiftc, arch, sdk, REPO_ROOT, [p], solo_bin, work_dir, env, needs_driver=False)
            all_results.extend(run_compiled_binary(solo_bin, mode, seed, trials, flt, work_dir, env))

    # 1b. Worktree Swift prefix shards (if any)
    for commit, p in wt_swift:
        wt_root = wt_cache.get_prefix_worktree(commit)
        wt_bin = work_dir / f"swift_wt_{commit[:8]}_{p.stem}"
        compile_swift_binary(
            swiftc, arch, sdk, wt_root, [p], wt_bin, work_dir, env, needs_driver=not has_swift_at_main(p)
        )
        all_results.extend(run_compiled_binary(wt_bin, "prefix", seed, trials, flt, work_dir, env))

    # 2. C++ unified binary + any standalone main shards
    if normal_cpp:
        tb_obj = work_dir / "TrackerBlocker.o"
        if not tb_obj.exists():
            if verbose:
                print("[build] Compiling TrackerBlocker.mm...")
            compile_tracker_blocker_obj(clangxx, REPO_ROOT, tb_obj, env)

        solo_cpp = [p for p in normal_cpp if has_cpp_main(p)]
        batch_cpp = [p for p in normal_cpp if not has_cpp_main(p)]

        if batch_cpp:
            cpp_bin = work_dir / "cpp_property_tests"
            if not cpp_bin.exists():
                if verbose:
                    print(f"[build] Compiling {len(batch_cpp)} C++ property shards into {cpp_bin.name}...")
                compile_cpp_binary(clangxx, REPO_ROOT, tb_obj, batch_cpp, cpp_bin, work_dir, env, needs_driver=True)
            all_results.extend(run_compiled_binary(cpp_bin, mode, seed, trials, flt, work_dir, env))

        for idx, p in enumerate(solo_cpp):
            solo_bin = work_dir / f"cpp_solo_{idx}_{p.stem}"
            if not solo_bin.exists():
                compile_cpp_binary(clangxx, REPO_ROOT, tb_obj, [p], solo_bin, work_dir, env, needs_driver=False)
            all_results.extend(run_compiled_binary(solo_bin, mode, seed, trials, flt, work_dir, env))

    # 2b. Worktree C++ prefix shards (if any)
    for commit, p in wt_cpp:
        wt_root = wt_cache.get_prefix_worktree(commit)
        wt_obj = work_dir / f"TrackerBlocker_{commit[:8]}.o"
        if not wt_obj.exists():
            compile_tracker_blocker_obj(clangxx, wt_root, wt_obj, env)
        wt_bin = work_dir / f"cpp_wt_{commit[:8]}_{p.stem}"
        compile_cpp_binary(
            clangxx, wt_root, wt_obj, [p], wt_bin, work_dir, env, needs_driver=not has_cpp_main(p)
        )
        all_results.extend(run_compiled_binary(wt_bin, "prefix", seed, trials, flt, work_dir, env))

    # 3. Python shards
    for p in shards["python"]:
        d = parse_shard_directives(p)
        if d.get("prefix_commit") and mode != "prefix":
            continue
        py_env = env.copy()
        if d.get("prefix_commit") and mode == "prefix":
            wt_root = wt_cache.get_prefix_worktree(d["prefix_commit"])
            py_env["SAFARIUM_PREFIX_WORKTREE"] = str(wt_root)
        all_results.extend(run_python_shard(p, mode, seed, trials, flt, work_dir, py_env))

    return all_results


def print_summary(
    head_results: List[Dict[str, Any]],
    prefix_results: List[Dict[str, Any]],
    verify_prefix: bool,
    allow_partial: bool,
) -> int:
    head_by_bug: Dict[str, Dict[str, Any]] = {}
    for r in head_results:
        bid = r.get("bug_id") or r.get("id")
        if bid:
            head_by_bug[bid] = r

    prefix_by_bug: Dict[str, Dict[str, Any]] = {}
    for r in prefix_results:
        bid = r.get("bug_id") or r.get("id")
        if bid:
            prefix_by_bug[bid] = r

    head_fails = [r for r in head_results if r.get("status") != "PASS"]
    prefix_missed = [r for r in prefix_results if r.get("status") != "FAIL"]

    print("\n=== Safarium Property Test Summary ===")
    for r in sorted(head_results, key=lambda x: x.get("bug_id") or x.get("id") or ""):
        bid = r.get("bug_id") or r.get("id")
        pid = r.get("prop_id") or ""
        label = f"{pid}({bid})" if pid and pid != bid else str(bid)
        if verify_prefix:
            pr = prefix_by_bug.get(str(bid))
            p_status = pr.get("status") if pr else "MISSING"
            p_tag = "CAUGHT(FAIL)" if p_status == "FAIL" else f"MISSED({p_status})"
            print(f"  {label:<18} HEAD={r.get('status'):<4}  PRE-FIX={p_tag:<16} [{r.get('language')}] {r.get('title')}")
        else:
            print(f"  {label:<18} HEAD={r.get('status'):<4} [{r.get('language')}, trials={r.get('trials_run')}] {r.get('title')}")

    if verify_prefix:
        covered_head = set(head_by_bug.keys()) & set(EXPECTED_BUG_IDS)
        covered_prefix = set(prefix_by_bug.keys()) & set(EXPECTED_BUG_IDS)
        head_pass_84 = sum(1 for b in EXPECTED_BUG_IDS if head_by_bug.get(b, {}).get("status") == "PASS")
        prefix_fail_84 = sum(1 for b in EXPECTED_BUG_IDS if prefix_by_bug.get(b, {}).get("status") == "FAIL")

        missing_head = [b for b in EXPECTED_BUG_IDS if b not in covered_head]
        missing_prefix = [b for b in EXPECTED_BUG_IDS if b not in covered_prefix]

        print(f"\nHEAD PASS:    {head_pass_84}/84 (total head results={len(head_results)}, failures={len(head_fails)})")
        print(f"PRE-FIX FAIL: {prefix_fail_84}/84 (total prefix results={len(prefix_results)}, missed={len(prefix_missed)})")

        if head_fails:
            print("\nFAILURES ON HEAD:")
            for r in head_fails:
                print(f"  - {r.get('id')}: {r.get('message')} (ce={r.get('counterexample')})")
        if prefix_missed:
            print("\nPRE-FIX REPROS THAT FAILED TO CATCH BUG:")
            for r in prefix_missed:
                print(f"  - {r.get('id')}: status={r.get('status')} ({r.get('message')})")
        if not allow_partial and (missing_head or missing_prefix):
            if missing_head:
                print(f"\nMISSING HEAD TESTS ({len(missing_head)}): {', '.join(missing_head[:15])}{'...' if len(missing_head) > 15 else ''}")
            if missing_prefix:
                print(f"MISSING PRE-FIX TESTS ({len(missing_prefix)}): {', '.join(missing_prefix[:15])}{'...' if len(missing_prefix) > 15 else ''}")
            return 1
        if head_fails or prefix_missed:
            return 1
        if not allow_partial and (head_pass_84 != 84 or prefix_fail_84 != 84):
            return 1
        return 0

    print(f"\nHEAD total={len(head_results)}, passed={len(head_results) - len(head_fails)}, failed={len(head_fails)}")
    return 1 if head_fails else 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Run Safarium property test shards (BUG-001..BUG-084)")
    parser.add_argument("--verify-prefix", action="store_true", help="Verify all 84 pre-fix (<commit>~1) checks FAIL and all 84 HEAD checks PASS")
    parser.add_argument("--mode", choices=["head", "prefix", "both"], default="head")
    parser.add_argument("--seed", default=DEFAULT_SEED)
    parser.add_argument("--trials", type=int, default=100)
    parser.add_argument("--filter", default="")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--allow-partial", action="store_true", help="Allow <84 bugs during incremental development")
    parser.add_argument("--allow-empty", action="store_true", help="Exit 0 when no shards exist yet")
    parser.add_argument("--keep-build", action="store_true", help="Keep temporary build artifacts")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args(list(argv) if argv is not None else sys.argv[1:])

    effective_mode = "both" if args.verify_prefix else args.mode
    shards = discover_shards(PROPERTY_TESTS_DIR)
    total_shards = sum(len(v) for v in shards.values())
    if total_shards == 0:
        msg = f"No property test shards found under {PROPERTY_TESTS_DIR}"
        if args.allow_empty and not args.verify_prefix:
            print(msg + " (allowed via --allow-empty)")
            return 0
        print("ERROR: " + msg, file=sys.stderr)
        return 1

    env = build_env()
    arch, sdk, swiftc, clangxx = resolve_toolchain(env)

    tmp_obj = tempfile.TemporaryDirectory(prefix="safarium_ptk_")
    work_dir = Path(tmp_obj.name)
    wt_cache = WorktreeCache(work_dir, env)

    head_results: List[Dict[str, Any]] = []
    prefix_results: List[Dict[str, Any]] = []
    exit_code = 0

    try:
        if effective_mode in ("head", "both"):
            head_results = execute_mode(
                "head", shards, args.seed, args.trials, args.filter,
                work_dir, wt_cache, env, arch, sdk, swiftc, clangxx, args.verbose,
            )
        if effective_mode in ("prefix", "both"):
            prefix_results = execute_mode(
                "prefix", shards, args.seed, args.trials, args.filter,
                work_dir, wt_cache, env, arch, sdk, swiftc, clangxx, args.verbose,
            )

        payload = {
            "seed": args.seed,
            "trials": args.trials,
            "verify_prefix": args.verify_prefix,
            "head": head_results,
            "prefix": prefix_results,
        }
        if args.json_out:
            Path(args.json_out).write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")

        if args.json:
            print(json.dumps(payload, indent=2, sort_keys=True))
            if args.verify_prefix:
                head_by_bug = {r.get("bug_id") or r.get("id"): r for r in head_results}
                prefix_by_bug = {r.get("bug_id") or r.get("id"): r for r in prefix_results}
                head_pass = sum(1 for b in EXPECTED_BUG_IDS if head_by_bug.get(b, {}).get("status") == "PASS")
                pref_fail = sum(1 for b in EXPECTED_BUG_IDS if prefix_by_bug.get(b, {}).get("status") == "FAIL")
                any_head_fail = any(r.get("status") != "PASS" for r in head_results)
                any_pref_miss = any(r.get("status") != "FAIL" for r in prefix_results)
                if any_head_fail or any_pref_miss or (not args.allow_partial and (head_pass != 84 or pref_fail != 84)):
                    exit_code = 1
            elif effective_mode == "prefix":
                if not prefix_results or any(r.get("status") != "FAIL" for r in prefix_results):
                    exit_code = 1
            else:
                if not head_results or any(r.get("status") != "PASS" for r in head_results):
                    exit_code = 1
        else:
            if effective_mode == "prefix":
                missed = [r for r in prefix_results if r.get("status") != "FAIL"]
                for r in prefix_results:
                    print(f"  {r.get('id')}: PRE-FIX={r.get('status')} [{r.get('language')}] {r.get('title')}")
                exit_code = 1 if (not prefix_results or missed) else 0
            else:
                exit_code = print_summary(head_results, prefix_results, args.verify_prefix, args.allow_partial)
    finally:
        wt_cache.cleanup()
        if args.keep_build:
            print(f"[keep-build] Retained temporary directory: {work_dir}")
            tmp_obj._finalizer.detach()  # noqa: SLF001
        else:
            tmp_obj.cleanup()

    return exit_code


if __name__ == "__main__":
    sys.exit(main())
