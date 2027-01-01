#!/usr/bin/env python3
"""Canonical R1 Benchmark Runner for Safarium.

Compiles unmodified baseline (detached git worktree at commit 3e8fb53) and HEAD
with identical -O flags, executes 3 warmups + 10 measured iterations sequentially
with zero parallel contention, verifies semantic + disk durability equivalence,
and asserts (baseline_composite_median / head_composite_median) >= 100.0.
"""

import argparse
import glob
import json
import math
import os
import shutil
import statistics
import subprocess
import sys
import tempfile

BASELINE_COMMIT = "3e8fb5368eb817bf44f9bfd761cbdb8b90529911"
TARGET_TRIPLE = "x86_64-apple-macosx26.0"
WARMUP_RUNS = 3
MEASURED_RUNS = 10


def run_cmd(cmd, cwd=None, capture=True):
    res = subprocess.run(
        cmd,
        cwd=cwd,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
        text=True,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed ({res.returncode}): {' '.join(cmd)}\n"
            f"STDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
        )
    return res


def get_sdk_path():
    return run_cmd(["xcrun", "--show-sdk-path"]).stdout.strip()


def swift_sources_for_tree(tree_root):
    safarium_dir = os.path.join(tree_root, "Sources", "Safarium")
    files = []
    files.extend(sorted(glob.glob(os.path.join(safarium_dir, "Models", "*.swift"))))
    files.extend(sorted(glob.glob(os.path.join(safarium_dir, "Theme", "*.swift"))))
    files.append(os.path.join(safarium_dir, "Engine", "BrowserEngineProtocol.swift"))

    # Check if StartPageBackgroundLuminance is already defined inside Models/
    # (post-M2b decoupling) or still requires StartPage/StartPageBackgrounds.swift (3e8fb53).
    models_text = ""
    for f in sorted(glob.glob(os.path.join(safarium_dir, "Models", "*.swift"))):
        with open(f, "r", encoding="utf-8", errors="replace") as fh:
            models_text += fh.read() + "\n"

    needs_startpage = "enum StartPageBackgroundLuminance" not in models_text
    if needs_startpage:
        sp_bg = os.path.join(safarium_dir, "StartPage", "StartPageBackgrounds.swift")
        if os.path.exists(sp_bg):
            files.append(sp_bg)

    has_flush_sync = "func flushSync" in models_text
    return files, has_flush_sync


def compile_swift_benchmark(tree_root, bench_swift, out_bin, sdk_path, extra_flags=None):
    sources, has_flush_sync = swift_sources_for_tree(tree_root)
    cmd = [
        "swiftc",
        "-target", TARGET_TRIPLE,
        "-sdk", sdk_path,
        "-O",
        "-parse-as-library",
    ]
    if has_flush_sync:
        cmd.append("-DOPTIMIZED_HEAD")
    if extra_flags:
        cmd.extend(extra_flags)
    cmd.extend(sources)
    cmd.append(bench_swift)
    cmd.extend(["-o", out_bin])
    run_cmd(cmd)


def compile_tracker_benchmark(tree_root, bench_mm, out_bin):
    cef_dir = os.path.join(tree_root, "Sources", "CEFBridge")
    tracker_mm = os.path.join(cef_dir, "TrackerBlocker.mm")
    cmd = [
        "clang++",
        "-std=c++17",
        "-O2",
        "-x", "objective-c++",
        f"-I{cef_dir}",
        tracker_mm,
        bench_mm,
        "-o", out_bin,
    ]
    run_cmd(cmd)


def stats_summary(values):
    s = sorted(values)
    n = len(s)
    p95_idx = min(n - 1, max(0, int(math.ceil(0.95 * n)) - 1))
    return {
        "min": s[0],
        "median": statistics.median(s),
        "p95": s[p95_idx],
    }


def run_composite_binary(bin_path, work_tmp_dir):
    persist_dir = tempfile.mkdtemp(prefix="persist_", dir=work_tmp_dir)
    try:
        res = run_cmd([bin_path, "--persistence-dir", persist_dir])
        return json.loads(res.stdout)
    finally:
        shutil.rmtree(persist_dir, ignore_errors=True)


def run_simple_binary(bin_path):
    res = run_cmd([bin_path])
    return json.loads(res.stdout)


def print_component_table(title, base_samples, head_samples, keys):
    print(f"\n=== {title} ===")
    header = (
        f"{'Component':<24} | {'Base min':>9} {'Base med':>9} {'Base p95':>9} | "
        f"{'HEAD min':>9} {'HEAD med':>9} {'HEAD p95':>9} | {'Speedup':>9}"
    )
    print(header)
    print("-" * len(header))
    summaries = {}
    for k in keys:
        bs = stats_summary([x[k] for x in base_samples])
        hs = stats_summary([x[k] for x in head_samples])
        sp = bs["median"] / hs["median"] if hs["median"] > 0 else float("inf")
        summaries[k] = {"baseline": bs, "head": hs, "speedup": sp}
        print(
            f"{k:<24} | {bs['min']:9.3f} {bs['median']:9.3f} {bs['p95']:9.3f} | "
            f"{hs['min']:9.3f} {hs['median']:9.3f} {hs['p95']:9.3f} | {sp:8.2f}x"
        )
    return summaries


def main():
    parser = argparse.ArgumentParser(description="Run Safarium R1 Benchmarks (3e8fb53 vs HEAD).")
    parser.add_argument(
        "--baseline-only",
        action="store_true",
        help="Compile and run baseline worktree + HEAD smoke without failing on >=100x assertion.",
    )
    parser.add_argument(
        "--skip-head",
        action="store_true",
        help="Only compile and run the detached baseline worktree (3e8fb53), skipping HEAD (useful during concurrent Wave 1 edits).",
    )
    parser.add_argument(
        "--json-out",
        default=None,
        help="Optional path to write full benchmark JSON report.",
    )
    args = parser.parse_args()

    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    bench_dir = os.path.join(repo_root, "Tests", "Benchmarks")
    composite_swift = os.path.join(bench_dir, "CompositeBenchmark.swift")
    tracker_mm_bench = os.path.join(bench_dir, "TrackerBlockerBenchmark.mm")
    subsystem_swift = os.path.join(bench_dir, "SubsystemBenchmarks.swift")

    worktree_dir = f"/tmp/safarium_bench_baseline_{os.getpid()}"
    bin_tmp_dir = tempfile.mkdtemp(prefix=f"safarium_bench_bins_{os.getpid()}_")

    try:
        print(f"[R1] Creating detached git worktree at {BASELINE_COMMIT[:7]} -> {worktree_dir}")
        run_cmd(["git", "worktree", "add", "--detach", worktree_dir, BASELINE_COMMIT], cwd=repo_root)

        sdk_path = get_sdk_path()

        base_composite_bin = os.path.join(bin_tmp_dir, "composite_baseline")
        head_composite_bin = os.path.join(bin_tmp_dir, "composite_head")
        base_tracker_bin = os.path.join(bin_tmp_dir, "tracker_baseline")
        head_tracker_bin = os.path.join(bin_tmp_dir, "tracker_head")
        head_subsystem_bin = os.path.join(bin_tmp_dir, "subsystem_head")

        print("[R1] Compiling baseline CompositeBenchmark (3e8fb53)...")
        compile_swift_benchmark(worktree_dir, composite_swift, base_composite_bin, sdk_path)
        print("[R1] Compiling baseline TrackerBlockerBenchmark (3e8fb53)...")
        compile_tracker_benchmark(worktree_dir, tracker_mm_bench, base_tracker_bin)

        if args.skip_head:
            base_subsystem_bin = os.path.join(bin_tmp_dir, "subsystem_baseline")
            print("[R1] Compiling baseline SubsystemBenchmarks (3e8fb53)...")
            compile_swift_benchmark(worktree_dir, subsystem_swift, base_subsystem_bin, sdk_path)
            print("[R1] Running smoke pass on baseline binaries (--skip-head)...")
            comp_sample = run_composite_binary(base_composite_bin, bin_tmp_dir)
            trk_sample = run_simple_binary(base_tracker_bin)
            sub_sample = run_simple_binary(base_subsystem_bin)
            print("Baseline Composite sample:", json.dumps(comp_sample, indent=2))
            print("Baseline TrackerBlocker sample:", json.dumps(trk_sample, indent=2))
            print("Baseline Subsystem sample:", json.dumps(sub_sample, indent=2))
            print("PASS: --skip-head baseline verification completed cleanly.")
            return

        print("[R1] Compiling HEAD CompositeBenchmark...")
        compile_swift_benchmark(repo_root, composite_swift, head_composite_bin, sdk_path)

        print("[R1] Compiling HEAD TrackerBlockerBenchmark...")
        compile_tracker_benchmark(repo_root, tracker_mm_bench, head_tracker_bin)

        print("[R1] Compiling HEAD SubsystemBenchmarks (B4, B6)...")
        compile_swift_benchmark(repo_root, subsystem_swift, head_subsystem_bin, sdk_path)

        # Warmups (sequential, no parallel contention)
        print(f"[R1] Running {WARMUP_RUNS} warmups...")
        for _ in range(WARMUP_RUNS):
            run_composite_binary(base_composite_bin, bin_tmp_dir)
            run_composite_binary(head_composite_bin, bin_tmp_dir)
            run_simple_binary(base_tracker_bin)
            run_simple_binary(head_tracker_bin)
            run_simple_binary(head_subsystem_bin)

        # Measured iterations (alternating baseline / HEAD sequentially)
        print(f"[R1] Running {MEASURED_RUNS} measured iterations...")
        comp_base_runs = []
        comp_head_runs = []
        trk_base_runs = []
        trk_head_runs = []
        sub_runs = []

        for _ in range(MEASURED_RUNS):
            comp_base_runs.append(run_composite_binary(base_composite_bin, bin_tmp_dir))
            comp_head_runs.append(run_composite_binary(head_composite_bin, bin_tmp_dir))
            trk_base_runs.append(run_simple_binary(base_tracker_bin))
            trk_head_runs.append(run_simple_binary(head_tracker_bin))
            sub_runs.append(run_simple_binary(head_subsystem_bin))

        # Verify deterministic checksums & disk durability equivalence
        base_ck = {r["checksum"] for r in comp_base_runs}
        head_ck = {r["checksum"] for r in comp_head_runs}
        base_dck = {r["disk_checksum"] for r in comp_base_runs}
        head_dck = {r["disk_checksum"] for r in comp_head_runs}
        trk_base_ck = {r["checksum"] for r in trk_base_runs}
        trk_head_ck = {r["checksum"] for r in trk_head_runs}

        if len(base_ck) != 1 or base_ck != head_ck:
            raise AssertionError(f"Composite in-memory checksum mismatch: base={base_ck}, head={head_ck}")
        if len(base_dck) != 1 or base_dck != head_dck:
            raise AssertionError(f"Composite disk checksum mismatch: base={base_dck}, head={head_dck}")
        if len(trk_base_ck) != 1 or trk_base_ck != trk_head_ck:
            raise AssertionError(f"TrackerBlocker checksum mismatch: base={trk_base_ck}, head={trk_head_ck}")

        comp_keys = [
            "history_privacy_write_ms",
            "grouped_suggestions_ms",
            "url_parsing_ms",
            "state_lookups_ms",
            "download_formatting_ms",
            "composite_total_ms",
        ]
        comp_summary = print_component_table("CompositeBenchmark (ms)", comp_base_runs, comp_head_runs, comp_keys)

        trk_keys = [
            "extract_host_ms",
            "is_tracker_ms",
            "should_upgrade_ms",
            "tracker_total_ms",
        ]
        trk_summary = print_component_table("TrackerBlockerBenchmark (50k calls/API, ms)", trk_base_runs, trk_head_runs, trk_keys)

        b4_base_med = statistics.median([x["b4_baseline_ms"] for x in sub_runs])
        b4_opt_med = statistics.median([x["b4_optimized_ms"] for x in sub_runs])
        b6_base_med = statistics.median([x["b6_baseline_ms"] for x in sub_runs])
        b6_opt_med = statistics.median([x["b6_optimized_ms"] for x in sub_runs])
        print("\n=== SubsystemBenchmarks (HEAD, ms) ===")
        print(f"B4 (history day-bucketing 2k x50): base_med={b4_base_med:.3f} ms, opt_med={b4_opt_med:.3f} ms, speedup={b4_base_med/b4_opt_med:.2f}x")
        print(f"B6 (pixel sampling 1024x1024 x20): base_med={b6_base_med:.3f} ms, opt_med={b6_opt_med:.3f} ms, speedup={b6_base_med/b6_opt_med:.2f}x")

        print(f"\n[R1] Checksums verified: composite={next(iter(head_ck))} disk={next(iter(head_dck))} tracker={next(iter(trk_head_ck))}")

        composite_speedup = comp_summary["composite_total_ms"]["speedup"]
        print(f"[R1] Composite Total Speedup (baseline_median / head_median): {composite_speedup:.2f}x")

        report = {
            "baseline_commit": BASELINE_COMMIT,
            "warmups": WARMUP_RUNS,
            "measured_runs": MEASURED_RUNS,
            "composite": comp_summary,
            "tracker_blocker": trk_summary,
            "subsystems": {
                "b4_baseline_median_ms": b4_base_med,
                "b4_optimized_median_ms": b4_opt_med,
                "b4_speedup": b4_base_med / b4_opt_med,
                "b6_baseline_median_ms": b6_base_med,
                "b6_optimized_median_ms": b6_opt_med,
                "b6_speedup": b6_base_med / b6_opt_med,
            },
            "checksums": {
                "composite": next(iter(head_ck)),
                "disk": next(iter(head_dck)),
                "tracker": next(iter(trk_head_ck)),
            },
            "composite_speedup": composite_speedup,
        }

        if args.json_out:
            with open(args.json_out, "w", encoding="utf-8") as fh:
                json.dump(report, fh, indent=2)

        if not args.baseline_only:
            if composite_speedup < 100.0:
                print(
                    f"FAIL: Composite speedup {composite_speedup:.2f}x < 100.0x required by R1.",
                    file=sys.stderr,
                )
                sys.exit(1)
            print("PASS: R1 >= 100.0x composite speedup satisfied!")
        else:
            print("PASS: --baseline-only verification completed cleanly.")

    finally:
        if os.path.exists(worktree_dir):
            subprocess.run(
                ["git", "worktree", "remove", "--force", worktree_dir],
                cwd=repo_root,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            shutil.rmtree(worktree_dir, ignore_errors=True)
        shutil.rmtree(bin_tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    main()
