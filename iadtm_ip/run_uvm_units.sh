#!/usr/bin/env bash
set -euo pipefail

# Run UVM-capable unit testbenches across iadtm_ip/units.
# Discovery rule: any unit that contains HVL sources importing uvm_pkg or uvm macros.


script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root_dir="$script_dir"
units_dir="$root_dir/units"

list_only=0
continue_on_error=1
limit=""
log_root="$root_dir/.uvm-run-logs"
jobs=1
total_cores=""

# Preferred targets in order unless overridden.
target_sequence=("verilator_uvm_smoke_stable" "verilator_uvm_smoke" "questa_all" "xilinx_all")
forced_target=""

usage() {
    cat <<'EOF'
Usage: run_uvm_units.sh [options]

Options:
  --list-only            Print discovered UVM-capable units and exit
  --target <name>        Force a single make target for every unit
  --limit <N>            Run only first N discovered units
    -j, --jobs <N>         Number of units to run in parallel (default: 1)
    --total-cores <N>      Override detected host core count for auto-splitting
  --stop-on-error        Stop after first failing unit
  --continue-on-error    Continue after failures (default)
  --log-dir <path>       Directory for per-unit logs (default: .uvm-run-logs)
  -h, --help             Show this help

Examples:
  ./run_uvm_units.sh --list-only
  ./run_uvm_units.sh
    ./run_uvm_units.sh --jobs 4
  ./run_uvm_units.sh --target verilator_uvm_smoke_stable --stop-on-error
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --list-only)
            list_only=1
            ;;
        --target)
            shift
            forced_target="${1:-}"
            if [[ -z "$forced_target" ]]; then
                echo "ERROR: --target requires a value" >&2
                exit 2
            fi
            ;;
        --limit)
            shift
            limit="${1:-}"
            if [[ ! "$limit" =~ ^[0-9]+$ ]] || [[ "$limit" -eq 0 ]]; then
                echo "ERROR: --limit must be a positive integer" >&2
                exit 2
            fi
            ;;
        -j|--jobs)
            shift
            jobs="${1:-}"
            if [[ ! "$jobs" =~ ^[0-9]+$ ]] || [[ "$jobs" -eq 0 ]]; then
                echo "ERROR: --jobs must be a positive integer" >&2
                exit 2
            fi
            ;;
        --total-cores)
            shift
            total_cores="${1:-}"
            if [[ ! "$total_cores" =~ ^[0-9]+$ ]] || [[ "$total_cores" -eq 0 ]]; then
                echo "ERROR: --total-cores must be a positive integer" >&2
                exit 2
            fi
            ;;
        --stop-on-error)
            continue_on_error=0
            ;;
        --continue-on-error)
            continue_on_error=1
            ;;
        --log-dir)
            shift
            log_root="${1:-}"
            if [[ -z "$log_root" ]]; then
                echo "ERROR: --log-dir requires a value" >&2
                exit 2
            fi
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

if [[ ! -d "$UNITS_DIR" ]]; then
    echo "ERROR: units directory not found: $UNITS_DIR" >&2
    exit 1
fi

if [[ -z "$TOTAL_CORES" ]]; then
    TOTAL_CORES="$(nproc 2>/dev/null || echo 1)"
fi

if [[ "$TOTAL_CORES" -lt 1 ]]; then
    TOTAL_CORES=1
fi

find_unit_dir() {
    local p="$1"
    local unit_root="$UNITS_DIR"
    p="$(cd "$(dirname "$p")" && pwd)"
    while [[ "$p" != "/" ]]; do
        # Stop at units root; do not escalate to repo-level Makefile.
        if [[ "$p" == "$unit_root" ]]; then
            return 1
        fi
        if [[ -f "$p/Makefile" ]]; then
            printf '%s\n' "$p"
            return 0
        fi
        p="$(dirname "$p")"
    done
    return 1
}

# shellcheck disable=SC2016
mapfile -t uvm_files < <(grep -RIlE 'import[[:space:]]+uvm_pkg::\*|`include[[:space:]]+"uvm_macros\.svh"' "$UNITS_DIR" --include='*.sv' --include='*.svh' 2>/dev/null | sort)

if [[ ${#uvm_files[@]} -eq 0 ]]; then
    echo "No UVM-capable sources found under $UNITS_DIR"
    exit 0
fi

mapfile -t units < <(
    for f in "${uvm_files[@]}"; do
        find_unit_dir "$f" || true
    done | awk 'NF' | sort -u
)

if [[ -n "$LIMIT" ]] && [[ ${#units[@]} -gt "$LIMIT" ]]; then
    units=("${units[@]:0:$LIMIT}")
fi

if [[ ${#units[@]} -eq 0 ]]; then
    echo "No unit directories with Makefiles matched UVM-capable sources."
    exit 0
fi

printf 'Discovered %d UVM-capable units:\n' "${#units[@]}"
for u in "${units[@]}"; do
    rel="${u#$ROOT_DIR/}"
    echo "  - $rel"
done

if [[ "$LIST_ONLY" -eq 1 ]]; then
    exit 0
fi

mkdir -p "$LOG_ROOT"
start_ts="$(date +%Y%m%d_%H%M%S)"
run_dir="$LOG_ROOT/run_$start_ts"
mkdir -p "$run_dir"
status_dir="$run_dir/status"
mkdir -p "$status_dir"

declare -a passed=()
declare -a failed=()

PER_UNIT_CORES=$((TOTAL_CORES / JOBS))
if [[ "$PER_UNIT_CORES" -lt 1 ]]; then
    PER_UNIT_CORES=1
fi

echo "Core split: total=$TOTAL_CORES jobs=$JOBS per-unit=$PER_UNIT_CORES"

run_for_unit() {
    local unit_dir="$1"
    local rel="${unit_dir#$ROOT_DIR/}"
    local unit_slug="${rel//\//__}"
    local log_file="$run_dir/${unit_slug}.log"
    local status_file="$status_dir/${unit_slug}.status"

    local targets=()
    if [[ -n "$FORCED_TARGET" ]]; then
        targets=("$FORCED_TARGET")
    else
        targets=("${TARGET_SEQUENCE[@]}")
    fi

    for t in "${targets[@]}"; do
        if make -C "$unit_dir" -n "$t" >/dev/null 2>&1; then
            echo "[$rel] running target: $t"
            if make -C "$unit_dir" VERILATOR_BUILD_JOBS="$PER_UNIT_CORES" "$t" >"$log_file" 2>&1; then
                echo "[$rel] PASS ($t)"
                printf 'PASS\t%s\t%s\n' "$unit_dir" "$t" >"$status_file"
                return 0
            fi
            echo "[$rel] FAIL ($t) - see $log_file"
            printf 'FAIL\t%s\t%s\n' "$unit_dir" "$t" >"$status_file"
            return 1
        fi
    done

    echo "[$rel] SKIP (no supported UVM target found)"
    printf 'SKIP\t%s\t%s\n' "$unit_dir" "no-target" >"$status_file"
    return 2
}

if [[ "$JOBS" -le 1 ]]; then
    for unit in "${units[@]}"; do
        if run_for_unit "$unit"; then
            passed+=("$unit")
        else
            rc=$?
            if [[ "$rc" -eq 2 ]]; then
                # Skip is treated as failure visibility so user can follow up.
                failed+=("$unit (no-target)")
            else
                failed+=("$unit")
            fi
            if [[ "$CONTINUE_ON_ERROR" -eq 0 ]]; then
                break
            fi
        fi
    done
else
    if [[ "$CONTINUE_ON_ERROR" -eq 0 ]]; then
        echo "[WARN] --stop-on-error with --jobs>1 stops scheduling new units after first detected failure." >&2
    fi

    active=0
    idx=0
    total="${#units[@]}"
    stop_scheduling=0

    while [[ "$idx" -lt "$total" ]] || [[ "$active" -gt 0 ]]; do
        while [[ "$idx" -lt "$total" ]] && [[ "$active" -lt "$JOBS" ]] && [[ "$stop_scheduling" -eq 0 ]]; do
            unit="${units[$idx]}"
            run_for_unit "$unit" &
            active=$((active + 1))
            idx=$((idx + 1))
        done

        if [[ "$active" -gt 0 ]]; then
            if ! wait -n; then
                if [[ "$CONTINUE_ON_ERROR" -eq 0 ]]; then
                    stop_scheduling=1
                fi
            fi
            active=$((active - 1))
        fi
    done

    while IFS=$'\t' read -r st unit _target; do
        case "$st" in
            PASS)
                passed+=("$unit")
                ;;
            FAIL)
                failed+=("$unit")
                ;;
            SKIP)
                failed+=("$unit (no-target)")
                ;;
        esac
    done < <(cat "$status_dir"/*.status 2>/dev/null || true)
fi

echo
echo "UVM run summary"
echo "  Logs: $run_dir"
echo "  Passed: ${#passed[@]}"
echo "  Failed: ${#failed[@]}"

if [[ ${#failed[@]} -gt 0 ]]; then
    echo "  Failed units:"
    for f in "${failed[@]}"; do
        echo "    - ${f#$ROOT_DIR/}"
    done
    exit 1
fi

exit 0
