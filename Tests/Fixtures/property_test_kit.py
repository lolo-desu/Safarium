"""Zero-dependency deterministic property-based testing, shrinking, and invariant
verification kit for Safarium Python test shards (Python 3.9+ stdlib only).
"""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
import json
import math
import sys
import time
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Tuple, TypeVar

T = TypeVar("T")

MASK64 = 0xFFFFFFFFFFFFFFFF
DEFAULT_SEED = 0x5AFA121020260001


# ---------------------------------------------------------------------------
# Deterministic PRNGs (SplitMix64 & XorShift64*)
# ---------------------------------------------------------------------------

class SplitMix64:
    """Deterministic 64-bit SplitMix64 PRNG matching Swift & C++ implementations."""

    def __init__(self, seed: int = DEFAULT_SEED) -> None:
        self.state: int = seed & MASK64

    def next_uint64(self) -> int:
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK64
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
        return (z ^ (z >> 31)) & MASK64

    def fork(self) -> "SplitMix64":
        return SplitMix64(self.next_uint64() ^ 0xA0761D6478BD642F)

    def next_int(self, lo: int, hi: int) -> int:
        if lo > hi:
            raise ValueError(f"Empty range [{lo}, {hi}]")
        span = hi - lo + 1
        if span == 1:
            return lo
        threshold = ((1 << 64) - span) % span
        while True:
            r = self.next_uint64()
            if r >= threshold:
                return lo + (r % span)

    def next_float(self, lo: float = 0.0, hi: float = 1.0) -> float:
        unit = (self.next_uint64() >> 11) * (1.0 / float(1 << 53))
        return lo + unit * (hi - lo)

    def next_bool(self, probability: float = 0.5) -> bool:
        if probability <= 0.0:
            return False
        if probability >= 1.0:
            return True
        return self.next_float() < probability

    def pick(self, seq: Sequence[T]) -> T:
        if not seq:
            raise ValueError("Cannot pick from empty sequence")
        return seq[self.next_int(0, len(seq) - 1)]

    def shuffle(self, items: List[T]) -> List[T]:
        for i in range(len(items) - 1, 0, -1):
            j = self.next_int(0, i)
            if i != j:
                items[i], items[j] = items[j], items[i]
        return items

    def next_ascii(
        self,
        min_len: int = 0,
        max_len: int = 24,
        alphabet: str = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_",
    ) -> str:
        hi = max(min_len, max_len)
        length = self.next_int(min_len, hi)
        return "".join(alphabet[self.next_int(0, len(alphabet) - 1)] for _ in range(length))

    def next_unicode(self, min_len: int = 0, max_len: int = 20) -> str:
        pool = "abcXYZ019-_./:?&= 中文测试ßéñ"
        hi = max(min_len, max_len)
        length = self.next_int(min_len, hi)
        return "".join(pool[self.next_int(0, len(pool) - 1)] for _ in range(length))

    def next_hostname(self, include_ips: bool = True, include_local: bool = True) -> str:
        if include_local and self.next_bool(0.12):
            return self.pick(["localhost", "127.0.0.1", "[::1]", "printer.local", "nas.local"])
        if include_ips and self.next_bool(0.15):
            return (
                f"{self.next_int(1, 254)}.{self.next_int(0, 255)}."
                f"{self.next_int(0, 255)}.{self.next_int(1, 254)}"
            )
        tlds = ["com", "org", "net", "io", "dev", "com.cn", "co.uk", "co.jp"]
        labels = [
            self.next_ascii(2, 10, "abcdefghijklmnopqrstuvwxyz0123456789")
            for _ in range(self.next_int(1, 3))
        ]
        return ".".join(labels + [self.pick(tlds)])

    def next_url(self, include_special: bool = True) -> str:
        if include_special and self.next_bool(0.18):
            return self.pick([
                "",
                "   ",
                "about:blank",
                "safarium://start",
                "mailto:user@example.com",
                "http://localhost:8080/test",
                "http://127.0.0.1:3000/api",
                "http://192.168.1.10/admin",
                "https://1.1.1.1/dns-query",
                "https://[2001:db8::1]/",
            ])
        scheme = "https" if self.next_bool(0.7) else "http"
        host = self.next_hostname(include_ips=True, include_local=False)
        depth = self.next_int(0, 3)
        path = "".join(
            "/" + self.next_ascii(1, 8, "abcdefghijklmnopqrstuvwxyz0123456789_-")
            for _ in range(depth)
        )
        if self.next_bool(0.25):
            path += "?q=" + self.next_ascii(1, 8, "abcdefghijklmnopqrstuvwxyz0123456789")
        return f"{scheme}://{host}{path}"


class XorShift64Star:
    def __init__(self, seed: int = DEFAULT_SEED) -> None:
        sm = SplitMix64(seed)
        init = sm.next_uint64()
        self.state = init if init != 0 else 0x9E3779B97F4A7C15

    def next_uint64(self) -> int:
        x = self.state
        x ^= (x >> 12) & MASK64
        x ^= (x << 25) & MASK64
        x ^= (x >> 27) & MASK64
        self.state = x & MASK64
        return (self.state * 0x2545F4914F6CDD1D) & MASK64


# ---------------------------------------------------------------------------
# Shrinking Primitives
# ---------------------------------------------------------------------------

def shrink_int(value: int) -> List[int]:
    if value == 0:
        return []
    cands: List[int] = [0]
    if value < 0:
        cands.append(-value)
    cur = int(value / 2)
    while cur != 0:
        cands.append(cur)
        cur = int(cur / 2)
    if value > 1:
        cands.append(value - 1)
    elif value < -1:
        cands.append(value + 1)
    seen = {value}
    out: List[int] = []
    for c in cands:
        if c not in seen:
            seen.add(c)
            out.append(c)
    return out


def shrink_float(value: float) -> List[float]:
    if value == 0.0 or not math.isfinite(value):
        return []
    cands: List[float] = [0.0]
    if value < 0.0:
        cands.append(-value)
    rounded = round(value)
    if rounded != value:
        cands.append(float(rounded))
    half = value / 2.0
    if abs(half) > 1e-9 and half != value:
        cands.append(half)
    return cands


def shrink_str(s: str) -> List[str]:
    if not s:
        return []
    cands: List[str] = [""]
    if len(s) > 1:
        mid = len(s) // 2
        cands.append(s[:mid])
        cands.append(s[mid:])
        for i in range(min(len(s), 16)):
            cands.append(s[:i] + s[i + 1:])
    seen = {s}
    out: List[str] = []
    for c in cands:
        if c not in seen:
            seen.add(c)
            out.append(c)
    return out


def shrink_list(
    items: List[T],
    shrink_elem: Optional[Callable[[T], List[T]]] = None,
) -> List[List[T]]:
    if not items:
        return []
    out: List[List[T]] = [[]]
    if len(items) > 1:
        mid = len(items) // 2
        out.append(items[:mid])
        out.append(items[mid:])
        for i in range(min(len(items), 24)):
            out.append(items[:i] + items[i + 1:])
    if shrink_elem is not None:
        for i in range(min(len(items), 12)):
            for cand in shrink_elem(items[i])[:4]:
                copy = list(items)
                copy[i] = cand
                out.append(copy)
    return out


# ---------------------------------------------------------------------------
# Assertions, Results & `for_all`
# ---------------------------------------------------------------------------

class PropertyFailure(AssertionError):
    """Raised when a property assertion fails."""


def ptk_assert(condition: bool, message: str = "Assertion failed") -> None:
    if not condition:
        raise PropertyFailure(message)


@dataclass
class TestResult:
    id: str
    bug_id: Optional[str]
    prop_id: Optional[str]
    inv_id: Optional[str]
    title: str
    mode: str
    status: str  # PASS, FAIL, PROVEN, COUNTEREXAMPLE_VERIFIED, SKIP
    trials_run: int
    seed: str
    shrink_steps: int
    counterexample: Optional[str]
    message: str
    elapsed_ms: float
    commit: Optional[str]
    language: str = "python"

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)

    def formatted_line(self) -> str:
        if self.bug_id:
            label = f"{self.prop_id}({self.bug_id})" if self.prop_id else self.bug_id
        elif self.inv_id:
            label = self.inv_id
        else:
            label = self.id
        parts = [f"{label}: {self.status}", f" [{self.mode}, trials={self.trials_run}, seed={self.seed}"]
        if self.shrink_steps > 0:
            parts.append(f", shrinks={self.shrink_steps}")
        parts.append(f", {self.elapsed_ms:.2f}ms]")
        if self.counterexample:
            parts.append(f" counterexample={self.counterexample}")
        if self.message and self.status not in ("PASS", "PROVEN"):
            parts.append(f" -- {self.message}")
        return "".join(parts)


@dataclass
class ForAllOutcome:
    passed: bool
    trials_run: int
    shrink_steps: int
    counterexample: Optional[str]
    message: str


def for_all(
    trials: int,
    seed: int,
    gen: Callable[[SplitMix64, int], T],
    prop: Callable[[T], Any],
    shrink: Optional[Callable[[T], Iterable[T]]] = None,
    describe: Callable[[T], str] = repr,
    max_shrink_steps: int = 200,
) -> ForAllOutcome:
    prng = SplitMix64(seed)
    count = max(1, trials)

    for trial in range(count):
        sample = gen(prng, trial)
        try:
            prop(sample)
        except Exception as exc:
            current = sample
            last_msg = str(exc) or exc.__class__.__name__
            steps = 0
            if shrink is not None:
                improved = True
                while improved and steps < max_shrink_steps:
                    improved = False
                    for cand in shrink(current):
                        if steps >= max_shrink_steps:
                            break
                        try:
                            prop(cand)
                        except Exception as cand_exc:
                            current = cand
                            last_msg = str(cand_exc) or cand_exc.__class__.__name__
                            steps += 1
                            improved = True
                            break
            return ForAllOutcome(
                passed=False,
                trials_run=trial + 1,
                shrink_steps=steps,
                counterexample=describe(current),
                message=last_msg,
            )

    return ForAllOutcome(
        passed=True,
        trials_run=count,
        shrink_steps=0,
        counterexample=None,
        message="ok",
    )


# ---------------------------------------------------------------------------
# Registry, Decorators & CLI Runner
# ---------------------------------------------------------------------------

def _derive_seed(base: int, tag: str) -> int:
    h = (0xCBF29CE484222325 ^ base) & MASK64
    for b in tag.encode("utf-8"):
        h ^= b
        h = (h * 0x100000001B3) & MASK64
    return h


def _seed_hex(seed: int) -> str:
    return f"0x{seed & MASK64:016x}"


def _default_prop_id(bug_id: str) -> str:
    if bug_id.startswith("BUG-"):
        return "P" + bug_id[4:]
    return bug_id


@dataclass
class _PropertyEntry:
    bug_id: str
    prop_id: str
    title: str
    commit: str
    default_trials: Optional[int] = None
    head_fn: Optional[Callable[[int, int], TestResult]] = None
    prefix_fn: Optional[Callable[[int, int], TestResult]] = None


@dataclass
class _InvariantEntry:
    inv_id: str
    title: str
    kind: str  # "proof" or "counterexample"
    check_fn: Callable[[int, int], TestResult]


class Registry:
    def __init__(self) -> None:
        self.properties: Dict[str, _PropertyEntry] = {}
        self.invariants: List[_InvariantEntry] = []

    def clear(self) -> None:
        self.properties.clear()
        self.invariants.clear()

    def _entry(self, bug_id: str, prop_id: str, title: str, commit: str, trials: Optional[int]) -> _PropertyEntry:
        pid = prop_id or _default_prop_id(bug_id)
        if bug_id not in self.properties:
            self.properties[bug_id] = _PropertyEntry(
                bug_id=bug_id,
                prop_id=pid,
                title=title,
                commit=commit,
                default_trials=trials,
            )
        entry = self.properties[bug_id]
        if title and not entry.title:
            entry.title = title
        if commit and not entry.commit:
            entry.commit = commit
        if trials is not None and entry.default_trials is None:
            entry.default_trials = trials
        return entry

    def register_property(
        self,
        bug_id: str,
        prop_id: str = "",
        title: str = "",
        commit: str = "",
        trials: Optional[int] = None,
        head: Optional[Callable[[SplitMix64, int], Any]] = None,
        prefix: Optional[Callable[[SplitMix64, int], Any]] = None,
    ) -> None:
        entry = self._entry(bug_id, prop_id, title, commit, trials)

        def make_runner(mode_str: str, is_prefix: bool, fn: Callable[[SplitMix64, int], Any]) -> Callable[[int, int], TestResult]:
            def _run(base_seed: int, cli_trials: int) -> TestResult:
                n = trials if trials is not None else cli_trials
                eff_seed = _derive_seed(base_seed, f"{bug_id}:{mode_str}")
                prng = SplitMix64(eff_seed)
                t0 = time.perf_counter()
                for t in range(n):
                    try:
                        fn(prng, t)
                    except Exception as exc:
                        ms = (time.perf_counter() - t0) * 1000.0
                        return TestResult(
                            id=bug_id,
                            bug_id=bug_id,
                            prop_id=entry.prop_id,
                            inv_id=None,
                            title=entry.title,
                            mode=mode_str,
                            status="FAIL",
                            trials_run=t + 1,
                            seed=_seed_hex(eff_seed),
                            shrink_steps=0,
                            counterexample=f"trial={t}",
                            message=str(exc) or exc.__class__.__name__,
                            elapsed_ms=ms,
                            commit=entry.commit or None,
                            language="python",
                        )
                ms = (time.perf_counter() - t0) * 1000.0
                return TestResult(
                    id=bug_id,
                    bug_id=bug_id,
                    prop_id=entry.prop_id,
                    inv_id=None,
                    title=entry.title,
                    mode=mode_str,
                    status="PASS",
                    trials_run=n,
                    seed=_seed_hex(eff_seed),
                    shrink_steps=0,
                    counterexample=None,
                    message="pre-fix logic unexpectedly passed" if is_prefix else "ok",
                    elapsed_ms=ms,
                    commit=entry.commit or None,
                    language="python",
                )
            return _run

        if head is not None:
            entry.head_fn = make_runner("head", False, head)
        if prefix is not None:
            entry.prefix_fn = make_runner("prefix", True, prefix)

    def register_for_all(
        self,
        bug_id: str,
        gen: Callable[[SplitMix64, int], T],
        prop_id: str = "",
        title: str = "",
        commit: str = "",
        trials: Optional[int] = None,
        shrink: Optional[Callable[[T], Iterable[T]]] = None,
        describe: Callable[[T], str] = repr,
        head: Optional[Callable[[T], Any]] = None,
        prefix: Optional[Callable[[T], Any]] = None,
    ) -> None:
        entry = self._entry(bug_id, prop_id, title, commit, trials)

        def make_runner(mode_str: str, is_prefix: bool, fn: Callable[[T], Any]) -> Callable[[int, int], TestResult]:
            def _run(base_seed: int, cli_trials: int) -> TestResult:
                n = trials if trials is not None else cli_trials
                eff_seed = _derive_seed(base_seed, f"{bug_id}:{mode_str}")
                t0 = time.perf_counter()
                out = for_all(n, eff_seed, gen, fn, shrink=shrink, describe=describe)
                ms = (time.perf_counter() - t0) * 1000.0
                return TestResult(
                    id=bug_id,
                    bug_id=bug_id,
                    prop_id=entry.prop_id,
                    inv_id=None,
                    title=entry.title,
                    mode=mode_str,
                    status="PASS" if out.passed else "FAIL",
                    trials_run=out.trials_run,
                    seed=_seed_hex(eff_seed),
                    shrink_steps=out.shrink_steps,
                    counterexample=out.counterexample,
                    message=("pre-fix logic unexpectedly passed" if (is_prefix and out.passed) else out.message),
                    elapsed_ms=ms,
                    commit=entry.commit or None,
                    language="python",
                )
            return _run

        if head is not None:
            entry.head_fn = make_runner("head", False, head)
        if prefix is not None:
            entry.prefix_fn = make_runner("prefix", True, prefix)

    def register_invariant_proof(
        self,
        inv_id: str,
        title: str,
        verify: Callable[[SplitMix64, int], Any],
        trials: Optional[int] = None,
    ) -> None:
        def _run(base_seed: int, cli_trials: int) -> TestResult:
            n = trials if trials is not None else cli_trials
            eff_seed = _derive_seed(base_seed, f"{inv_id}:proof")
            prng = SplitMix64(eff_seed)
            t0 = time.perf_counter()
            for t in range(n):
                try:
                    verify(prng, t)
                except Exception as exc:
                    ms = (time.perf_counter() - t0) * 1000.0
                    return TestResult(
                        id=inv_id,
                        bug_id=None,
                        prop_id=None,
                        inv_id=inv_id,
                        title=title,
                        mode="proof",
                        status="FAIL",
                        trials_run=t + 1,
                        seed=_seed_hex(eff_seed),
                        shrink_steps=0,
                        counterexample=f"trial={t}",
                        message=str(exc) or exc.__class__.__name__,
                        elapsed_ms=ms,
                        commit=None,
                        language="python",
                    )
            ms = (time.perf_counter() - t0) * 1000.0
            return TestResult(
                id=inv_id,
                bug_id=None,
                prop_id=None,
                inv_id=inv_id,
                title=title,
                mode="proof",
                status="PROVEN",
                trials_run=n,
                seed=_seed_hex(eff_seed),
                shrink_steps=0,
                counterexample=None,
                message="proven",
                elapsed_ms=ms,
                commit=None,
                language="python",
            )

        self.invariants.append(_InvariantEntry(inv_id=inv_id, title=title, kind="proof", check_fn=_run))

    def register_invariant_counterexample(
        self,
        inv_id: str,
        title: str,
        verify: Callable[[SplitMix64], str],
    ) -> None:
        def _run(base_seed: int, _cli_trials: int) -> TestResult:
            eff_seed = _derive_seed(base_seed, f"{inv_id}:counterexample")
            prng = SplitMix64(eff_seed)
            t0 = time.perf_counter()
            try:
                ce = verify(prng)
                ms = (time.perf_counter() - t0) * 1000.0
                if not ce:
                    return TestResult(
                        id=inv_id,
                        bug_id=None,
                        prop_id=None,
                        inv_id=inv_id,
                        title=title,
                        mode="counterexample",
                        status="FAIL",
                        trials_run=1,
                        seed=_seed_hex(eff_seed),
                        shrink_steps=0,
                        counterexample=None,
                        message="counterexample verifier returned empty witness",
                        elapsed_ms=ms,
                        commit=None,
                        language="python",
                    )
                return TestResult(
                    id=inv_id,
                    bug_id=None,
                    prop_id=None,
                    inv_id=inv_id,
                    title=title,
                    mode="counterexample",
                    status="COUNTEREXAMPLE_VERIFIED",
                    trials_run=1,
                    seed=_seed_hex(eff_seed),
                    shrink_steps=0,
                    counterexample=str(ce),
                    message="counterexample verified",
                    elapsed_ms=ms,
                    commit=None,
                    language="python",
                )
            except Exception as exc:
                ms = (time.perf_counter() - t0) * 1000.0
                return TestResult(
                    id=inv_id,
                    bug_id=None,
                    prop_id=None,
                    inv_id=inv_id,
                    title=title,
                    mode="counterexample",
                    status="FAIL",
                    trials_run=1,
                    seed=_seed_hex(eff_seed),
                    shrink_steps=0,
                    counterexample=None,
                    message=f"failed to reproduce counterexample: {exc}",
                    elapsed_ms=ms,
                    commit=None,
                    language="python",
                )

        self.invariants.append(_InvariantEntry(inv_id=inv_id, title=title, kind="counterexample", check_fn=_run))


GLOBAL_REGISTRY = Registry()


def property_test(
    bug_id: str,
    prop_id: str = "",
    title: str = "",
    commit: str = "",
    trials: Optional[int] = None,
) -> Callable[[Callable[[SplitMix64, int], Any]], Callable[[SplitMix64, int], Any]]:
    def decorator(fn: Callable[[SplitMix64, int], Any]) -> Callable[[SplitMix64, int], Any]:
        GLOBAL_REGISTRY.register_property(
            bug_id=bug_id,
            prop_id=prop_id,
            title=title or (fn.__doc__ or fn.__name__).strip().splitlines()[0],
            commit=commit,
            trials=trials,
            head=fn,
        )
        return fn
    return decorator


def prefix_repro(
    bug_id: str,
    prop_id: str = "",
    title: str = "",
    commit: str = "",
    trials: Optional[int] = None,
) -> Callable[[Callable[[SplitMix64, int], Any]], Callable[[SplitMix64, int], Any]]:
    def decorator(fn: Callable[[SplitMix64, int], Any]) -> Callable[[SplitMix64, int], Any]:
        GLOBAL_REGISTRY.register_property(
            bug_id=bug_id,
            prop_id=prop_id,
            title=title or (fn.__doc__ or fn.__name__).strip().splitlines()[0],
            commit=commit,
            trials=trials,
            prefix=fn,
        )
        return fn
    return decorator


def invariant_proof(
    inv_id: str,
    title: str = "",
    trials: Optional[int] = None,
) -> Callable[[Callable[[SplitMix64, int], Any]], Callable[[SplitMix64, int], Any]]:
    def decorator(fn: Callable[[SplitMix64, int], Any]) -> Callable[[SplitMix64, int], Any]:
        GLOBAL_REGISTRY.register_invariant_proof(
            inv_id=inv_id,
            title=title or (fn.__doc__ or fn.__name__).strip().splitlines()[0],
            verify=fn,
            trials=trials,
        )
        return fn
    return decorator


def invariant_counterexample(
    inv_id: str,
    title: str = "",
) -> Callable[[Callable[[SplitMix64], str]], Callable[[SplitMix64], str]]:
    def decorator(fn: Callable[[SplitMix64], str]) -> Callable[[SplitMix64], str]:
        GLOBAL_REGISTRY.register_invariant_counterexample(
            inv_id=inv_id,
            title=title or (fn.__doc__ or fn.__name__).strip().splitlines()[0],
            verify=fn,
        )
        return fn
    return decorator


def _parse_seed(raw: str) -> int:
    raw = raw.strip()
    return int(raw, 16) if raw.lower().startswith("0x") else int(raw, 10)


def run_main(argv: Optional[Sequence[str]] = None, registry: Optional[Registry] = None) -> int:
    parser = argparse.ArgumentParser(description="Safarium Python Property Test Runner")
    parser.add_argument("--seed", default=hex(DEFAULT_SEED))
    parser.add_argument("--trials", type=int, default=100)
    parser.add_argument("--mode", choices=["head", "prefix", "invariants"], default="head")
    parser.add_argument("--filter", default="")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--list", action="store_true")
    args = parser.parse_args(list(argv) if argv is not None else sys.argv[1:])

    reg = registry or GLOBAL_REGISTRY
    seed = _parse_seed(args.seed)
    trials = max(1, args.trials)
    flt = args.filter.lower()

    def matches(*parts: str) -> bool:
        if not flt:
            return True
        return any(flt in p.lower() for p in parts if p)

    if args.list:
        for p in reg.properties.values():
            if matches(p.bug_id, p.prop_id, p.title):
                print(f"PROP {p.bug_id} {p.prop_id} prefix={p.prefix_fn is not None} -- {p.title}")
        for inv in reg.invariants:
            if matches(inv.inv_id, inv.kind, inv.title):
                print(f"INV {inv.inv_id} {inv.kind} -- {inv.title}")
        return 0

    results: List[TestResult] = []
    exit_code = 0

    if args.mode == "head":
        for p in reg.properties.values():
            if not matches(p.bug_id, p.prop_id, p.title) or p.head_fn is None:
                continue
            res = p.head_fn(seed, trials)
            if res.status == "FAIL":
                exit_code = 1
            results.append(res)
    elif args.mode == "prefix":
        for p in reg.properties.values():
            if not matches(p.bug_id, p.prop_id, p.title) or p.prefix_fn is None:
                continue
            res = p.prefix_fn(seed, trials)
            if res.status != "FAIL":
                exit_code = 1
            results.append(res)
    else:
        for inv in reg.invariants:
            if not matches(inv.inv_id, inv.kind, inv.title):
                continue
            res = inv.check_fn(seed, trials)
            if inv.kind == "proof":
                if res.status not in ("PROVEN", "PASS"):
                    exit_code = 1
            else:
                if res.status != "COUNTEREXAMPLE_VERIFIED":
                    exit_code = 1
            results.append(res)

    payload = json.dumps([r.to_dict() for r in results], indent=2, sort_keys=True)
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as fh:
            fh.write(payload + "\n")

    if args.json:
        print(payload)
    else:
        for r in results:
            print(r.formatted_line())

    return exit_code
