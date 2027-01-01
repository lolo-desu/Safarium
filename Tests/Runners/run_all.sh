#!/usr/bin/env bash
set -uo pipefail

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
cd "${PROJECT_ROOT}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

now_sec() {
  python3 -c 'import time; print(f"{time.time():.3f}")'
}

elapsed_sec() {
  python3 -c 'import sys; print(f"{max(0.0, float(sys.argv[2]) - float(sys.argv[1])):.2f}")' "$1" "$2"
}

step_build_and_abi() {
  local fw_path="${PROJECT_ROOT}/build/SafariumUI.framework"
  local dylib_path="${fw_path}/Versions/A/SafariumUI"
  local clang_bin sdk_path
  clang_bin="$(xcrun --find clang)"
  sdk_path="$(xcrun --show-sdk-path)"

  ./Scripts/build_native_ui_framework.sh "${fw_path}" || return $?
  codesign --verify --strict "${fw_path}" || return $?

  echo "==> Checking exported symbol _SafariumUIEntryPoint..."
  local sym_line
  sym_line="$(nm -gU "${dylib_path}" | grep -E '_SafariumUIEntryPoint$' || true)"
  if [[ -z "${sym_line}" ]]; then
    echo "ERROR: _SafariumUIEntryPoint not exported by ${dylib_path}" >&2
    return 1
  fi
  echo "${sym_line}"

  echo "==> Running dlopen/dlsym C probe..."
  cat > "${TMP_DIR}/dlopen_probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <dylib-path>\n", argv[0]);
        return 2;
    }
    void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        fprintf(stderr, "dlopen failed: %s\n", dlerror());
        return 1;
    }
    void *sym = dlsym(handle, "SafariumUIEntryPoint");
    if (!sym) {
        fprintf(stderr, "dlsym(SafariumUIEntryPoint) failed: %s\n", dlerror());
        dlclose(handle);
        return 1;
    }
    printf("dlopen/dlsym OK: SafariumUIEntryPoint=%p\n", sym);
    dlclose(handle);
    return 0;
}
EOF
  "${clang_bin}" -isysroot "${sdk_path}" -Wall -Wextra -Werror "${TMP_DIR}/dlopen_probe.c" -o "${TMP_DIR}/dlopen_probe" || return $?
  "${TMP_DIR}/dlopen_probe" "${fw_path}/SafariumUI" || return $?
}

STEP_NAMES=(
  "Build SafariumUI.framework + codesign + nm + dlopen"
  "SLOC & wc -l >=50% Gate (measure_sloc.py --check)"
  "R1 Benchmarks >=100x (run_benchmarks.py)"
  "R3 Property Tests 84/84 (--verify-prefix)"
  "R4 Invariants 27/27 (--require-all-27)"
  "Scripts Unit Tests (unittest Tests/Scripts)"
)

STEP_STATUS=()
STEP_CODES=()
STEP_TIMES=()
PASS_COUNT=0
TOTAL_STEPS=${#STEP_NAMES[@]}

run_step() {
  local idx="$1"
  local name="${STEP_NAMES[$idx]}"
  shift
  echo ""
  echo "================================================================================"
  echo "[$((idx + 1))/${TOTAL_STEPS}] ${name}"
  echo "================================================================================"
  local t0 t1 rc dt
  t0="$(now_sec)"
  "$@"
  rc=$?
  t1="$(now_sec)"
  dt="$(elapsed_sec "${t0}" "${t1}")"

  STEP_CODES+=("${rc}")
  STEP_TIMES+=("${dt}")
  if [[ ${rc} -eq 0 ]]; then
    STEP_STATUS+=("PASS")
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    STEP_STATUS+=("FAIL")
  fi
}

run_step 0 step_build_and_abi
run_step 1 python3 Tests/Runners/measure_sloc.py --check
run_step 2 python3 Tests/Runners/run_benchmarks.py
run_step 3 python3 Tests/Runners/run_property_tests.py --verify-prefix
run_step 4 python3 Tests/Runners/run_invariants.py --require-all-27
run_step 5 python3 -m unittest discover -s Tests/Scripts -p 'test_*.py'

echo ""
echo "================================================================================"
echo "Safarium Verification Summary"
echo "================================================================================"
printf "%-3s %-53s %-8s %-6s %s\n" "#" "Step" "Status" "Exit" "Time(s)"
echo "--------------------------------------------------------------------------------"
for i in "${!STEP_NAMES[@]}"; do
  printf "%-3d %-53s %-8s %-6s %s\n" \
    "$((i + 1))" \
    "${STEP_NAMES[$i]}" \
    "${STEP_STATUS[$i]}" \
    "${STEP_CODES[$i]}" \
    "${STEP_TIMES[$i]}"
done
echo "--------------------------------------------------------------------------------"

if [[ ${PASS_COUNT} -eq ${TOTAL_STEPS} ]]; then
  echo "OVERALL: PASS (${PASS_COUNT}/${TOTAL_STEPS} passed)"
  exit 0
else
  echo "OVERALL: FAIL (${PASS_COUNT}/${TOTAL_STEPS} passed)"
  exit 1
fi
