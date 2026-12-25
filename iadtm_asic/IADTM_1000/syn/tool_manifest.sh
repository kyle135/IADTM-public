#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
# Usage: tool_manifest.sh <manifest|check> <tools.lock> <out-file>
# Environment: VERILATOR, LIBRELANE_PYTHON, LIBRELANE_PREPROCESS_YOSYS, LIBRELANE_OPENROAD,
#              LIBRELANE_RUNTIME_LIB_DIR, LIBRELANE_PDK_ROOT, SOURCE_DATE_EPOCH, HDL_FILES
set -u

mode=$1
lock=$2
out=${3:-/dev/stdout}

declare -A actual
actual[VERILATOR]=$("$VERILATOR" --version 2>/dev/null | head -1)
actual[YOSYS_SLANG]=$("$LIBRELANE_PREPROCESS_YOSYS" -V 2>/dev/null | head -1)
actual[LIBRELANE]=$("$LIBRELANE_PYTHON" -c 'import librelane; print(librelane.__version__)' 2>/dev/null | tail -1)
# Ties the register bits that YOSYS_SLANG leaves undriven (BUG-091): iadtm_ip/tools/slang_reset_ties.py
actual[PYSLANG]=$("$LIBRELANE_PYTHON" -c 'import pyslang; print(pyslang.__version__)' 2>/dev/null | tail -1)
actual[OPENROAD]=$(LD_LIBRARY_PATH="${LIBRELANE_RUNTIME_LIB_DIR:-}:${LD_LIBRARY_PATH:-}" \
    "$LIBRELANE_OPENROAD" -version 2>/dev/null | tail -1 | awk '{print $1}')
pdk_versions=$(ls "$LIBRELANE_PDK_ROOT/ciel/sky130/versions" 2>/dev/null)
actual[PDK_VERSION]=$(echo "$pdk_versions" | head -1)
actual[PDK_FAMILY]=$(ls "$LIBRELANE_PDK_ROOT/ciel/sky130/versions/${actual[PDK_VERSION]}" 2>/dev/null | grep -x 'sky130A')
actual[PDK_STD_CELL_LIBRARY]=$(ls "$LIBRELANE_PDK_ROOT/ciel/sky130/versions/${actual[PDK_VERSION]}/sky130A/libs.ref" 2>/dev/null | grep -x 'sky130_fd_sc_hd')

keys="VERILATOR YOSYS_SLANG LIBRELANE PYSLANG OPENROAD PDK_FAMILY PDK_STD_CELL_LIBRARY PDK_VERSION"

if [ "$mode" = "check" ]; then
    status=0
    for key in $keys; do
        expected=$(grep "^$key=" "$lock" | head -1 | cut -d= -f2-)
        if [ "${actual[$key]}" != "$expected" ]; then
            echo "[TOOLS] MISMATCH $key" >&2
            echo "          pinned: $expected" >&2
            echo "          found:  ${actual[$key]:-<missing>}" >&2
            status=1
        fi
    done
    [ $status -eq 0 ] && echo "[TOOLS] All pinned tool versions match $lock"
    exit $status
fi

{
    echo "# IADTM_1000 tool manifest"
    echo "generated_utc=$(date -u -d "@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y-%m-%dT%H:%M:%SZ)"
    echo "source_date_epoch=${SOURCE_DATE_EPOCH:-}"
    for key in $keys; do
        echo "$key=${actual[$key]}"
    done
    echo "pdk_versions_present=$(echo $pdk_versions)"
    echo "hdl_file_count=$(echo $HDL_FILES | wc -w)"
    echo "hdl_sha256=$(for f in $HDL_FILES; do sha256sum "$f"; done | sha256sum | cut -d' ' -f1)"
    echo "# per-file hashes"
    for f in $HDL_FILES; do sha256sum "$f"; done
} > "$out"
echo "[TOOLS] Wrote $out"
