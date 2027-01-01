#!/usr/bin/env python3
"""Measure wc -l and comment-stripped SLOC against BASELINE.md (commit 3e8fb53)."""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple

BASELINE_COMMIT = "3e8fb5368eb817bf44f9bfd761cbdb8b90529911"
SCOPE_ROOTS = ("Sources", "Scripts", "Resources", "chromium")
EXCLUDED_DIR_NAMES = {".git", "__pycache__", "build", "Tests", "docs"}
EXCLUDED_FILE_NAMES = {".DS_Store"}
ACTIVE_SWIFT_EXCLUDED = {
    "Sources/Safarium/App/SafariumApp.swift",
    "Sources/Safarium/Engine/CEFEngineAdapter.swift",
}

C_STYLE_EXTS = {".swift", ".h", ".mm", ".c", ".cpp", ".cc", ".m", ".modulemap"}
HASH_STYLE_EXTS = {
    ".sh",
    ".py",
    ".gn",
    ".ini",
    ".yml",
    ".yaml",
    ".nix",
    ".envrc",
    ".gitignore",
    ".gitattributes",
    ".gitmodules",
}
HASH_STYLE_NAMES = {
    "series",
    "platform_resources.txt",
    ".envrc",
    ".gitignore",
    ".gitattributes",
    ".gitmodules",
}
XML_STYLE_EXTS = {".plist", ".xml", ".svg"}
XML_COMMENT_RE = re.compile(r"<!--.*?-->", re.DOTALL)

EXPECTED_BASELINE = {
    "total": {"files": 110, "wc_l": 37506, "sloc": 32911},
    "sources": {"files": 40, "wc_l": 26922, "sloc": 23137},
    "safarium": {"files": 33, "wc_l": 23498, "sloc": 20293},
    "active_swift": {"files": 31, "wc_l": 21946, "sloc": 18964},
}


def is_binary_bytes(data: bytes) -> bool:
    return b"\x00" in data[:8192]


def strip_c_comments(text: str) -> str:
    """Strip // and /* ... */ (including nested) while preserving string literals."""
    out: List[str] = []
    i = 0
    n = len(text)
    in_str: Optional[str] = None
    in_triple = False
    block_depth = 0

    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        if block_depth > 0:
            if c == "/" and nxt == "*":
                block_depth += 1
                i += 2
                continue
            if c == "*" and nxt == "/":
                block_depth -= 1
                i += 2
                continue
            if c == "\n":
                out.append("\n")
            i += 1
            continue

        if in_triple:
            if text.startswith('"""', i):
                out.append('"""')
                in_triple = False
                i += 3
                continue
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            i += 1
            continue

        if in_str is not None:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if c == in_str:
                in_str = None
            i += 1
            continue

        if text.startswith('"""', i):
            out.append('"""')
            in_triple = True
            i += 3
            continue

        if c in ('"', "'"):
            in_str = c
            out.append(c)
            i += 1
            continue

        if c == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue

        if c == "/" and nxt == "*":
            block_depth = 1
            i += 2
            continue

        out.append(c)
        i += 1

    return "".join(out)


def count_file_metrics(rel_path: str, data: bytes) -> Tuple[int, int, int, bool]:
    """Return (bytes, wc_l, sloc, is_binary) matching BASELINE.md §1."""
    size = len(data)
    if is_binary_bytes(data):
        return size, 0, 0, True

    wc_l = data.count(b"\n")
    text = data.decode("utf-8", errors="replace")
    ext = os.path.splitext(rel_path)[1].lower()
    base = os.path.basename(rel_path)

    if ext in C_STYLE_EXTS:
        stripped = strip_c_comments(text)
        sloc = sum(1 for ln in stripped.splitlines() if ln.strip())
    elif ext in HASH_STYLE_EXTS or base in HASH_STYLE_NAMES:
        sloc = sum(
            1
            for ln in text.splitlines()
            if ln.strip() and not ln.lstrip().startswith("#")
        )
    elif ext in XML_STYLE_EXTS:
        stripped = XML_COMMENT_RE.sub("", text)
        sloc = sum(1 for ln in stripped.splitlines() if ln.strip())
    else:
        sloc = sum(1 for ln in text.splitlines() if ln.strip())

    return size, wc_l, sloc, False


def iter_git_tree_files(repo_root: Path, rev: str) -> Iterable[Tuple[str, bytes]]:
    ls_out = subprocess.check_output(
        ["git", "-C", str(repo_root), "ls-tree", "-r", "-z", rev, "--", *SCOPE_ROOTS]
    )
    entries: List[Tuple[str, str]] = []
    for raw in ls_out.split(b"\x00"):
        if not raw:
            continue
        meta, path_bytes = raw.split(b"\t", 1)
        parts = meta.decode("ascii").split(" ")
        if parts[1] != "blob":
            continue
        entries.append((path_bytes.decode("utf-8"), parts[2]))

    if not entries:
        return

    proc = subprocess.Popen(
        ["git", "-C", str(repo_root), "cat-file", "--batch"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
    )
    assert proc.stdin is not None and proc.stdout is not None
    query = "".join(f"{oid}\n" for _, oid in entries).encode("ascii")
    proc.stdin.write(query)
    proc.stdin.close()

    for rel_path, _ in entries:
        header = proc.stdout.readline().decode("ascii").strip()
        _, obj_type, size_str = header.split(" ")
        assert obj_type == "blob"
        size = int(size_str)
        data = proc.stdout.read(size)
        trail = proc.stdout.read(1)
        assert trail == b"\n"
        yield rel_path, data

    rc = proc.wait()
    if rc != 0:
        raise RuntimeError(f"git cat-file --batch exited with {rc}")


def iter_worktree_files(repo_root: Path) -> Iterable[Tuple[str, bytes]]:
    for root_name in SCOPE_ROOTS:
        root_dir = repo_root / root_name
        if not root_dir.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(root_dir):
            dirnames[:] = sorted(
                d for d in dirnames if d not in EXCLUDED_DIR_NAMES
            )
            for fname in sorted(filenames):
                if fname in EXCLUDED_FILE_NAMES:
                    continue
                full_path = Path(dirpath) / fname
                if full_path.is_symlink():
                    continue
                rel_path = full_path.relative_to(repo_root).as_posix()
                yield rel_path, full_path.read_bytes()


def empty_bucket() -> Dict[str, int]:
    return {"files": 0, "bytes": 0, "wc_l": 0, "sloc": 0}


def add_bucket(bucket: Dict[str, int], size: int, wc_l: int, sloc: int) -> None:
    bucket["files"] += 1
    bucket["bytes"] += size
    bucket["wc_l"] += wc_l
    bucket["sloc"] += sloc


def aggregate_metrics(files: Iterable[Tuple[str, bytes]]) -> Dict[str, object]:
    categories: Dict[str, Dict[str, int]] = {
        "Sources/Safarium": empty_bucket(),
        "Sources/CEFBridge": empty_bucket(),
        "Sources/NativeChromiumABI": empty_bucket(),
        "Scripts": empty_bucket(),
        "Resources": empty_bucket(),
        "chromium": empty_bucket(),
    }
    safarium_subdirs: Dict[str, Dict[str, int]] = {}
    chromium_patches = empty_bucket()
    chromium_non_patch = empty_bucket()
    active_swift = empty_bucket()
    sources_other = empty_bucket()

    for rel_path, data in files:
        size, wc_l, sloc, is_bin = count_file_metrics(rel_path, data)
        top = rel_path.split("/", 1)[0]

        # Exclude binary files from non-binary scope, except Resources/*.icns matches BASELINE.md §1.5 (0 lines/0 SLOC)
        if is_bin:
            if rel_path.startswith("Resources/"):
                add_bucket(categories["Resources"], size, 0, 0)
            continue

        if rel_path.startswith("Sources/Safarium/"):
            add_bucket(categories["Sources/Safarium"], size, wc_l, sloc)
            parts = rel_path.split("/")
            subdir = parts[2] if len(parts) > 3 else "(root)"
            if subdir not in safarium_subdirs:
                safarium_subdirs[subdir] = empty_bucket()
            add_bucket(safarium_subdirs[subdir], size, wc_l, sloc)
            if rel_path.endswith(".swift") and rel_path not in ACTIVE_SWIFT_EXCLUDED:
                add_bucket(active_swift, size, wc_l, sloc)
        elif rel_path.startswith("Sources/CEFBridge/"):
            add_bucket(categories["Sources/CEFBridge"], size, wc_l, sloc)
        elif rel_path.startswith("Sources/NativeChromiumABI/"):
            add_bucket(categories["Sources/NativeChromiumABI"], size, wc_l, sloc)
        elif rel_path.startswith("Sources/"):
            add_bucket(sources_other, size, wc_l, sloc)
        elif top == "Scripts":
            add_bucket(categories["Scripts"], size, wc_l, sloc)
        elif top == "Resources":
            add_bucket(categories["Resources"], size, wc_l, sloc)
        elif top == "chromium":
            add_bucket(categories["chromium"], size, wc_l, sloc)
            if rel_path.startswith("chromium/patches/"):
                add_bucket(chromium_patches, size, wc_l, sloc)
            else:
                add_bucket(chromium_non_patch, size, wc_l, sloc)

    sources_total = empty_bucket()
    for key in ("Sources/Safarium", "Sources/CEFBridge", "Sources/NativeChromiumABI"):
        for metric in sources_total:
            sources_total[metric] += categories[key][metric]
    for metric in sources_total:
        sources_total[metric] += sources_other[metric]

    total = empty_bucket()
    for bucket in categories.values():
        for metric in total:
            total[metric] += bucket[metric]
    for metric in total:
        total[metric] += sources_other[metric]

    return {
        "total": total,
        "sources": sources_total,
        "safarium": categories["Sources/Safarium"],
        "active_swift": active_swift,
        "categories": categories,
        "safarium_subdirs": dict(sorted(safarium_subdirs.items())),
        "chromium_patches": chromium_patches,
        "chromium_non_patch": chromium_non_patch,
    }


def verify_baseline(baseline: Dict[str, object]) -> None:
    for key, exp in EXPECTED_BASELINE.items():
        actual = baseline[key]
        for metric, exp_val in exp.items():
            act_val = actual[metric]  # type: ignore[index]
            if act_val != exp_val:
                raise AssertionError(
                    f"Baseline mismatch for {key}.{metric}: got {act_val}, expected {exp_val}"
                )


def reduction_pct(base_val: int, curr_val: int) -> float:
    if base_val <= 0:
        return 0.0
    return (base_val - curr_val) / base_val * 100.0


def evaluate_gates(
    baseline: Dict[str, object], current: Dict[str, object]
) -> Tuple[Dict[str, Dict[str, object]], bool]:
    gates: Dict[str, Dict[str, object]] = {}
    all_passed = True
    for scope in ("total", "sources", "safarium", "active_swift"):
        b = baseline[scope]  # type: ignore[index]
        c = current[scope]  # type: ignore[index]
        wc_red = reduction_pct(b["wc_l"], c["wc_l"])
        sloc_red = reduction_pct(b["sloc"], c["sloc"])
        passed = (wc_red >= 50.0) and (sloc_red >= 50.0)
        if not passed:
            all_passed = False
        gates[scope] = {
            "baseline_files": b["files"],
            "current_files": c["files"],
            "baseline_wc_l": b["wc_l"],
            "current_wc_l": c["wc_l"],
            "wc_l_reduction_pct": round(wc_red, 2),
            "baseline_sloc": b["sloc"],
            "current_sloc": c["sloc"],
            "sloc_reduction_pct": round(sloc_red, 2),
            "passed": passed,
        }
    return gates, all_passed


def print_report(
    baseline: Dict[str, object],
    current: Dict[str, object],
    gates: Dict[str, Dict[str, object]],
    check_mode: bool,
    all_passed: bool,
) -> None:
    labels = {
        "total": "Total Measured Scope",
        "sources": "Sources/",
        "safarium": "Sources/Safarium/",
        "active_swift": "Active SafariumUI Swift",
    }
    print("=== Safarium SLOC & wc -l Report (Baseline: 3e8fb53 vs HEAD) ===")
    print(
        f"{'Scope':<26} {'Files':>7} {'Base wc-l':>10} {'Curr wc-l':>10} {'Red%':>7} "
        f"{'Base SLOC':>10} {'Curr SLOC':>10} {'Red%':>7} {'Gate':>6}"
    )
    print("-" * 101)
    for scope in ("total", "sources", "safarium", "active_swift"):
        g = gates[scope]
        status = "PASS" if g["passed"] else "FAIL"
        files_str = f"{g['baseline_files']}->{g['current_files']}"
        print(
            f"{labels[scope]:<26} {files_str:>7} {g['baseline_wc_l']:>10,} {g['current_wc_l']:>10,} "
            f"{g['wc_l_reduction_pct']:>6.2f}% {g['baseline_sloc']:>10,} {g['current_sloc']:>10,} "
            f"{g['sloc_reduction_pct']:>6.2f}% {status:>6}"
        )

    print("\n--- Category Breakdown (Current) ---")
    print(f"{'Category':<28} {'Files':>6} {'Bytes':>11} {'wc -l':>9} {'SLOC':>9}")
    print("-" * 67)
    curr_cats: Dict[str, Dict[str, int]] = current["categories"]  # type: ignore[assignment]
    for name, b in curr_cats.items():
        print(f"{name:<28} {b['files']:>6} {b['bytes']:>11,} {b['wc_l']:>9,} {b['sloc']:>9,}")
    cp: Dict[str, int] = current["chromium_patches"]  # type: ignore[assignment]
    cnp: Dict[str, int] = current["chromium_non_patch"]  # type: ignore[assignment]
    print(f"{'  chromium/patches/':<28} {cp['files']:>6} {cp['bytes']:>11,} {cp['wc_l']:>9,} {cp['sloc']:>9,}")
    print(f"{'  chromium/ (non-patch)':<28} {cnp['files']:>6} {cnp['bytes']:>11,} {cnp['wc_l']:>9,} {cnp['sloc']:>9,}")

    print("\n--- Sources/Safarium/ Subdirectories (Current) ---")
    curr_subs: Dict[str, Dict[str, int]] = current["safarium_subdirs"]  # type: ignore[assignment]
    for name, b in curr_subs.items():
        print(f"{name:<28} {b['files']:>6} {b['bytes']:>11,} {b['wc_l']:>9,} {b['sloc']:>9,}")

    if check_mode:
        print(f"\nSLOC >=50% Gate: {'PASS' if all_passed else 'FAIL'}")


def main(argv: Optional[List[str]] = None) -> int:
    default_repo = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description="Measure Safarium wc -l and SLOC vs baseline 3e8fb53.")
    parser.add_argument("--repo", type=Path, default=default_repo, help="Path to Safarium repository root")
    parser.add_argument("--baseline", default=BASELINE_COMMIT, help="Baseline git revision")
    parser.add_argument("--json", action="store_true", help="Output JSON report")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Exit non-zero unless both wc -l and SLOC are reduced >= 50.0%% across all 4 required scopes",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo.resolve()
    baseline_metrics = aggregate_metrics(iter_git_tree_files(repo_root, args.baseline))
    if args.baseline == BASELINE_COMMIT:
        verify_baseline(baseline_metrics)

    current_metrics = aggregate_metrics(iter_worktree_files(repo_root))
    gates, all_passed = evaluate_gates(baseline_metrics, current_metrics)

    if args.json:
        payload = {
            "baseline_rev": args.baseline,
            "baseline": baseline_metrics,
            "current": current_metrics,
            "gates": gates,
            "passed": all_passed,
        }
        print(json.dumps(payload, indent=2))
    else:
        print_report(baseline_metrics, current_metrics, gates, args.check, all_passed)

    if args.check and not all_passed:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
