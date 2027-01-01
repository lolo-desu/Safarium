#!/usr/bin/env python3
"""Canonical R4 invariant verification runner for Safarium (INV-001..INV-027).

Discovers and runs all Swift, C++/ObjC++, and Python invariant verifiers in
Tests/Invariants/proofs/ and Tests/Invariants/counterexamples/, verifying that:
  - Every proven invariant holds (PROVEN / PASS)
  - Every disproved invariant reproduces a concrete counterexample (COUNTEREXAMPLE_VERIFIED)
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
TESTS_DIR = REPO_ROOT / "Tests"
FIXTURES_DIR = TESTS_DIR / "Fixtures"
INVARIANTS_DIR = TESTS_DIR / "Invariants"
PROOFS_DIR = INVARIANTS_DIR / "proofs"
COUNTEREXAMPLES_DIR = INVARIANTS_DIR / "counterexamples"
SOURCES_DIR = REPO_ROOT / "Sources"

EXPECTED_INV_IDS = [f"INV-{i:03d}" for i in range(1, 28)]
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


def discover_invariant_shards(root: Path) -> Dict[str, List[Path]]:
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


def infer_role(path: Path) -> str:
    parts = {part.lower() for part in path.parts}
    if "counterexamples" in parts:
        return "counterexample"
    if "proofs" in parts:
        return "proof"
    return "unknown"


def parse_fallback_stdout(
    stdout: str,
    returncode: int,
    shard_path: Path,
    language: str,
) -> List[Dict[str, Any]]:
    results: List[Dict[str, Any]] = []
    pattern = re.compile(r"\b(INV-\d{3})\b\s*:\s*(PROVEN|PASS|COUNTEREXAMPLE_VERIFIED|FAIL)\b(.*)")
    role = infer_role(shard_path)

    for line in stdout.splitlines():
        m = pattern.search(line)
        if m:
            inv_id, status, rest = m.group(1), m.group(2), m.group(3).strip()
            mode = "counterexample" if (status == "COUNTEREXAMPLE_VERIFIED" or role == "counterexample") else "proof"
            results.append({
                "id": inv_id,
                "bug_id": None,
                "prop_id": None,
                "inv_id": inv_id,
                "title": shard_path.stem,
                "mode": mode,
                "status": status,
                "trials_run": 1,
                "seed": DEFAULT_SEED,
                "shrink_steps": 0,
                "counterexample": rest if mode == "counterexample" else None,
                "message": rest or status.lower(),
                "elapsed_ms": 0.0,
                "commit": None,
                "language": language,
            })

    if not results:
        m_inv = re.search(r"(INV[-_]\d{3})", shard_path.stem, re.IGNORECASE)
        inv_id = m_inv.group(1).upper().replace("_", "-") if m_inv else shard_path.stem
        mode = "counterexample" if role == "counterexample" else "proof"
        if returncode == 0:
            status = "COUNTEREXAMPLE_VERIFIED" if mode == "counterexample" else "PASS"
        else:
            status = "FAIL"
        results.append({
            "id": inv_id,
            "bug_id": None,
            "prop_id": None,
            "inv_id": inv_id,
            "title": shard_path.stem,
            "mode": mode,
            "status": status,
            "trials_run": 1,
            "seed": DEFAULT_SEED,
            "shrink_steps": 0,
            "counterexample": stdout.strip()[:300] if mode == "counterexample" and returncode == 0 else None,
            "message": stdout.strip()[:300] or f"exit={returncode}",
            "elapsed_ms": 0.0,
            "commit": None,
            "language": language,
        })
    return results


def compile_swift_invariants(
    swiftc: str,
    arch: str,
    sdk: str,
    shard_paths: Sequence[Path],
    output_bin: Path,
    work_dir: Path,
    env: Dict[str, str],
    needs_driver: bool = True,
) -> None:
    safarium_sources = active_safarium_swift_sources(REPO_ROOT)
    abi_dir = SOURCES_DIR / "NativeChromiumABI"
    abi_header = abi_dir / "SafariumChromeABI.h"
    kit_swift = FIXTURES_DIR / "PropertyTestKit.swift"

    compile_inputs: List[str] = [str(kit_swift)] + [str(p) for p in safarium_sources] + [str(p) for p in shard_paths]

    if needs_driver:
        extra_regs = find_swift_register_funcs(shard_paths)
        reg_lines = "\n".join(f"        {fn}(PropertyTestRegistry.shared)" for fn in extra_regs)
        driver_path = work_dir / f"InvDriverMain_{output_bin.stem}.swift"
        driver_path.write_text(
            f"""import Foundation

@main
struct PTKInvariantDriverMain {{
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
        raise RuntimeError(f"Swift invariant compilation failed ({output_bin.name}):\n{res.stderr}\n{res.stdout}")


def compile_tracker_blocker_obj(clangxx: str, obj_path: Path, env: Dict[str, str]) -> None:
    tb_mm = SOURCES_DIR / "CEFBridge" / "TrackerBlocker.mm"
    cef_dir = SOURCES_DIR / "CEFBridge"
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


def compile_cpp_invariants(
    clangxx: str,
    tracker_obj: Path,
    shard_paths: Sequence[Path],
    output_bin: Path,
    work_dir: Path,
    env: Dict[str, str],
    needs_driver: bool = True,
) -> None:
    cef_dir = SOURCES_DIR / "CEFBridge"
    abi_dir = SOURCES_DIR / "NativeChromiumABI"
    has_objcpp = any(p.suffix == ".mm" for p in shard_paths)

    inputs: List[str] = [str(tracker_obj)]
    for p in shard_paths:
        if p.suffix == ".mm":
            inputs.extend(["-x", "objective-c++", str(p)])
        else:
            inputs.extend(["-x", "c++", str(p)])

    if needs_driver:
        driver_cpp = work_dir / f"inv_driver_{output_bin.stem}.cpp"
        driver_cpp.write_text('#include "property_test_kit.hpp"\nPTK_MAIN()\n', encoding="utf-8")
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
        raise RuntimeError(f"C++ invariant compilation failed ({output_bin.name}):\n{res.stderr}\n{res.stdout}")


def run_compiled_invariant_binary(
    bin_path: Path,
    seed: str,
    trials: int,
    flt: str,
    work_dir: Path,
    env: Dict[str, str],
    shard_hint: Optional[Path] = None,
    language: str = "swift",
) -> List[Dict[str, Any]]:
    json_out = work_dir / f"inv_res_{bin_path.stem}.json"
    cmd = [
        str(bin_path),
        "--mode",
        "invariants",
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
    run_env["SAFARIUM_PTK_MODE"] = "invariants"
    res = run_cmd(cmd, env=run_env)

    if json_out.is_file():
        return json.loads(json_out.read_text(encoding="utf-8"))
    if res.stdout.strip().startswith("["):
        return json.loads(res.stdout)
    if shard_hint is not None:
        return parse_fallback_stdout(res.stdout + "\n" + res.stderr, res.returncode, shard_hint, language)
    if res.returncode != 0:
        raise RuntimeError(f"Invariant binary {bin_path.name} failed:\n{res.stderr}\n{res.stdout}")
    return []


def run_python_invariant_shard(
    shard_path: Path,
    seed: str,
    trials: int,
    flt: str,
    work_dir: Path,
    env: Dict[str, str],
) -> List[Dict[str, Any]]:
    json_out = work_dir / f"inv_py_{shard_path.stem}.json"
    harness = work_dir / "py_inv_harness.py"
    harness.write_text(
        """import importlib.util
import io
import contextlib
import json
import sys
from pathlib import Path

shard_path = Path(sys.argv[1])
seed = sys.argv[2]
trials = sys.argv[3]
flt = sys.argv[4]
json_out = sys.argv[5]

import property_test_kit as ptk
ptk.GLOBAL_REGISTRY.clear()

buf = io.StringIO()
spec = importlib.util.spec_from_file_location(f"ptk_inv_{shard_path.stem}", str(shard_path))
if spec is None or spec.loader is None:
    raise RuntimeError(f"Unable to import {shard_path}")
mod = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = mod

with contextlib.redirect_stdout(buf):
    spec.loader.exec_module(mod)

if ptk.GLOBAL_REGISTRY.invariants:
    argv = ["--mode", "invariants", "--seed", seed, "--trials", trials, "--json-out", json_out]
    if flt:
        argv.extend(["--filter", flt])
    code = ptk.run_main(argv, registry=ptk.GLOBAL_REGISTRY)
    sys.exit(code)

# Standalone Python script fallback
sys.stdout.write(buf.getvalue())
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
    py_env["SAFARIUM_PTK_MODE"] = "invariants"

    res = run_cmd(
        [sys.executable, str(harness), str(shard_path), seed, str(trials), flt, str(json_out)],
        env=py_env,
        cwd=REPO_ROOT,
    )
    if json_out.is_file():
        return json.loads(json_out.read_text(encoding="utf-8"))

    # If the shard did not register via property_test_kit, execute directly as a standalone script
    cli_args = [sys.executable, str(shard_path)]
    standalone = run_cmd(cli_args, env=py_env, cwd=REPO_ROOT)
    if standalone.stdout.strip().startswith("["):
        return json.loads(standalone.stdout)
    return parse_fallback_stdout(standalone.stdout + "\n" + standalone.stderr, standalone.returncode, shard_path, "python")


def evaluate_results(results: List[Dict[str, Any]], require_all_27: bool) -> int:
    failures: List[Dict[str, Any]] = []
    proven_count = 0
    ce_count = 0
    covered_invs: Set[str] = set()

    print("\n=== Safarium Formal Invariant & Counterexample Summary ===")
    for r in sorted(results, key=lambda x: (x.get("inv_id") or x.get("id") or "", x.get("mode") or "")):
        inv_id = str(r.get("inv_id") or r.get("id") or "")
        mode = str(r.get("mode") or "")
        status = str(r.get("status") or "")
        if inv_id.startswith("INV-"):
            covered_invs.add(inv_id)

        ok = False
        if mode == "counterexample":
            ok = (status == "COUNTEREXAMPLE_VERIFIED")
            if ok:
                ce_count += 1
        else:
            ok = (status in ("PROVEN", "PASS"))
            if ok:
                proven_count += 1

        if not ok:
            failures.append(r)

        extra = f" witness={r.get('counterexample')}" if (mode == "counterexample" and r.get("counterexample")) else ""
        print(f"  {inv_id:<10} {mode:<15} {status:<24} [{r.get('language')}] {r.get('title')}{extra}")

    covered_27 = covered_invs & set(EXPECTED_INV_IDS)
    missing_27 = [inv for inv in EXPECTED_INV_IDS if inv not in covered_27]

    print(
        f"\nInvariants checked={len(results)} | Proven(PASS/PROVEN)={proven_count} | "
        f"Counterexamples(COUNTEREXAMPLE_VERIFIED)={ce_count} | Failed={len(failures)} | "
        f"INV-001..027 coverage={len(covered_27)}/27"
    )

    if failures:
        print("\nFAILED INVARIANT CHECKS:")
        for r in failures:
            print(f"  - {r.get('id')} ({r.get('mode')}): status={r.get('status')} -- {r.get('message')}")
        return 1

    if require_all_27 and missing_27:
        print(f"\nMISSING INVARIANTS ({len(missing_27)}): {', '.join(missing_27)}")
        return 1

    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Run Safarium invariant proofs and counterexamples (INV-001..INV-027)")
    parser.add_argument("--seed", default=DEFAULT_SEED)
    parser.add_argument("--trials", type=int, default=100)
    parser.add_argument("--filter", default="")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--require-all-27", action="store_true", help="Fail unless all INV-001..INV-027 are covered")
    parser.add_argument("--allow-empty", action="store_true", help="Exit 0 if no invariant shards exist yet")
    parser.add_argument("--keep-build", action="store_true")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args(list(argv) if argv is not None else sys.argv[1:])

    shards = discover_invariant_shards(INVARIANTS_DIR)
    total_shards = sum(len(v) for v in shards.values())
    if total_shards == 0:
        msg = f"No invariant shards found under {INVARIANTS_DIR}"
        if args.allow_empty and not args.require_all_27:
            print(msg + " (allowed via --allow-empty)")
            return 0
        print("ERROR: " + msg, file=sys.stderr)
        return 1

    env = build_env()
    arch, sdk, swiftc, clangxx = resolve_toolchain(env)

    tmp_obj = tempfile.TemporaryDirectory(prefix="safarium_inv_")
    work_dir = Path(tmp_obj.name)
    results: List[Dict[str, Any]] = []
    exit_code = 0

    try:
        # 1. Swift shards
        if shards["swift"]:
            solo_swift = [p for p in shards["swift"] if has_swift_at_main(p)]
            batch_swift = [p for p in shards["swift"] if not has_swift_at_main(p)]

            if batch_swift:
                swift_bin = work_dir / "swift_invariant_tests"
                if args.verbose:
                    print(f"[build] Compiling {len(batch_swift)} Swift invariant shards into {swift_bin.name}...")
                compile_swift_invariants(swiftc, arch, sdk, batch_swift, swift_bin, work_dir, env, needs_driver=True)
                results.extend(run_compiled_invariant_binary(swift_bin, args.seed, args.trials, args.filter, work_dir, env))

            for idx, p in enumerate(solo_swift):
                solo_bin = work_dir / f"swift_inv_solo_{idx}_{p.stem}"
                compile_swift_invariants(swiftc, arch, sdk, [p], solo_bin, work_dir, env, needs_driver=False)
                results.extend(
                    run_compiled_invariant_binary(
                        solo_bin, args.seed, args.trials, args.filter, work_dir, env, shard_hint=p, language="swift"
                    )
                )

        # 2. C++ shards
        if shards["cpp"]:
            tb_obj = work_dir / "TrackerBlocker.o"
            if args.verbose:
                print("[build] Compiling TrackerBlocker.mm...")
            compile_tracker_blocker_obj(clangxx, tb_obj, env)

            solo_cpp = [p for p in shards["cpp"] if has_cpp_main(p)]
            batch_cpp = [p for p in shards["cpp"] if not has_cpp_main(p)]

            if batch_cpp:
                cpp_bin = work_dir / "cpp_invariant_tests"
                if args.verbose:
                    print(f"[build] Compiling {len(batch_cpp)} C++ invariant shards into {cpp_bin.name}...")
                compile_cpp_invariants(clangxx, tb_obj, batch_cpp, cpp_bin, work_dir, env, needs_driver=True)
                results.extend(run_compiled_invariant_binary(cpp_bin, args.seed, args.trials, args.filter, work_dir, env, language="cpp"))

            for idx, p in enumerate(solo_cpp):
                solo_bin = work_dir / f"cpp_inv_solo_{idx}_{p.stem}"
                compile_cpp_invariants(clangxx, tb_obj, [p], solo_bin, work_dir, env, needs_driver=False)
                results.extend(
                    run_compiled_invariant_binary(
                        solo_bin, args.seed, args.trials, args.filter, work_dir, env, shard_hint=p, language="cpp"
                    )
                )

        # 3. Python shards
        for p in shards["python"]:
            results.extend(run_python_invariant_shard(p, args.seed, args.trials, args.filter, work_dir, env))

        payload = {
            "seed": args.seed,
            "trials": args.trials,
            "results": results,
        }
        if args.json_out:
            Path(args.json_out).write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")

        if args.json:
            print(json.dumps(payload, indent=2, sort_keys=True))
            bad = False
            covered = {r.get("inv_id") or r.get("id") for r in results} & set(EXPECTED_INV_IDS)
            for r in results:
                mode = r.get("mode")
                status = r.get("status")
                if mode == "counterexample" and status != "COUNTEREXAMPLE_VERIFIED":
                    bad = True
                elif mode != "counterexample" and status not in ("PROVEN", "PASS"):
                    bad = True
            if not results or bad or (args.require_all_27 and len(covered) != 27):
                exit_code = 1
        else:
            exit_code = evaluate_results(results, args.require_all_27)
    finally:
        if args.keep_build:
            print(f"[keep-build] Retained temporary directory: {work_dir}")
            tmp_obj._finalizer.detach()  # noqa: SLF001
        else:
            tmp_obj.cleanup()

    return exit_code


if __name__ == "__main__":
    sys.exit(main())
