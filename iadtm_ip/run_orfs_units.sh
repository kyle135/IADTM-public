#!/usr/bin/env bash
set -euo pipefail

# Run all synthesisable units through OpenROAD/Yosys via the `orfs_synth`
# make target.  Discovery rule: any unit Makefile for which
# `make -n orfs_synth` exits 0 (i.e. the target is defined and reachable).
#
# Modelled on run_uvm_units.sh; see that script for full design rationale.

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root_dir="$script_dir"
units_dir="$root_dir/units"

# --------------------------------------------------------------------------
# Defaults
# --------------------------------------------------------------------------
list_only=0
continue_on_error=1
limit=""
log_root="$root_dir/.orfs-run-logs"
jobs=1
orfs_root="${ORFS_ROOT:-${OPENROAD_HOME:-/NAS/tools/openroad}/OpenROAD-flow-scripts}"
platform="${ORFS_PLATFORM:-sky130hd}"
per_unit_timeout="${ORFS_SURVEY_TIMEOUT:-600}"   # seconds; 0 = no timeout
forced_target=""
default_target="orfs_synth"

# --------------------------------------------------------------------------
# Units that are not synthesisable as a standalone top (leaf-gate libraries
# or pure-combinational bit-op sets).  Relative paths from units/.
# --------------------------------------------------------------------------
SKIP_UNITS=(
    "basic_combinational_logic/bit_wise"
    "basic_combinational_logic/logical"
    "basic_combinational_logic/unary"
    "crypto/common"
)

# --------------------------------------------------------------------------
usage() {
    cat <<'EOF'
Usage: run_orfs_units.sh [options]

Runs `make orfs_synth` (or a chosen target) in every synthesisable unit.

Options:
  --list-only              Print discovered units and exit
  --target <name>          Override the make target for every unit
                             (default: orfs_synth)
  --limit <N>              Run only the first N discovered units
  -j, --jobs <N>           Number of units to run in parallel (default: 1)
  --platform <name>        ORFS_PLATFORM override (default: sky130hd)
    --orfs-root <path>       ORFS_ROOT override (default: ${OPENROAD_HOME:-/NAS/tools/openroad}/OpenROAD-flow-scripts)
  --timeout <seconds>      Per-unit synthesis timeout; 0 = unlimited
                             (default: 600)
  --stop-on-error          Stop after first failing unit
  --continue-on-error      Continue after failures (default)
  --log-dir <path>         Directory for per-unit logs
                             (default: .orfs-run-logs)
  -h, --help               Show this help

Environment overrides (equivalent CLI flags take priority):
  ORFS_ROOT                Installation root of OpenROAD-flow-scripts
  ORFS_PLATFORM            Target PDK platform name
  ORFS_SURVEY_TIMEOUT      Per-unit timeout in seconds

Examples:
  ./run_orfs_units.sh --list-only
  ./run_orfs_units.sh
  ./run_orfs_units.sh --jobs 4 --platform nangate45
  ./run_orfs_units.sh --target synthesize_design --stop-on-error
  ./run_orfs_units.sh --limit 5 --timeout 0
EOF
}

# --------------------------------------------------------------------------
# Argument parsing
# --------------------------------------------------------------------------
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
        --platform)
            shift
            platform="${1:-}"
            if [[ -z "$platform" ]]; then
                echo "ERROR: --platform requires a value" >&2
                exit 2
            fi
            ;;
        --orfs-root)
            shift
            orfs_root="${1:-}"
            if [[ -z "$orfs_root" ]]; then
                echo "ERROR: --orfs-root requires a value" >&2
                exit 2
            fi
            ;;
        --timeout)
            shift
            per_unit_timeout="${1:-}"
            if [[ ! "$per_unit_timeout" =~ ^[0-9]+$ ]]; then
                echo "ERROR: --timeout must be a non-negative integer" >&2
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

# --------------------------------------------------------------------------
# Source ORFS env.sh so the ORFS-bundled Yosys wins over any system Yosys.
# This is the same binary that tools.mk's YOSYS variable resolves to.
# --------------------------------------------------------------------------
orfs_env="$orfs_root/env.sh"
if [[ -f "$orfs_env" ]]; then
    # shellcheck disable=SC1090
    source "$orfs_env"
    echo "[run_orfs_units] sourced $orfs_env"
else
    echo "[run_orfs_units] WARNING: $orfs_env not found; using PATH yosys" >&2
fi

if ! command -v yosys >/dev/null 2>&1; then
    echo "ERROR: yosys not on PATH. Source $orfs_env or install OpenROAD." >&2
    exit 1
fi

# --------------------------------------------------------------------------
# Validate units directory
# --------------------------------------------------------------------------
if [[ ! -d "$units_dir" ]]; then
    echo "ERROR: units directory not found: $units_dir" >&2
    exit 1
fi

# --------------------------------------------------------------------------
# Helper: is a unit path in the skip list?
# --------------------------------------------------------------------------
is_skipped() {
    local needle="$1" item
    for item in "${SKIP_UNITS[@]}"; do
        [[ "$needle" == "$item" ]] && return 0
    done
    return 1
}

# --------------------------------------------------------------------------
# Discover synthesisable units.
#
# A Makefile is a candidate if:
#   1. It lives at depth 3 under units/  (ip_category/unit_name/Makefile)
#      OR depth 2 (ip_category/Makefile) — same convention as orfs_survey.
#   2. `make -n <target>` exits 0 (target is reachable without errors).
#   3. The relative path is not in SKIP_UNITS.
# --------------------------------------------------------------------------
target="${forced_target:-$default_target}"

mapfile -t candidate_makefiles < <(
    find "$units_dir" \
         -mindepth 2 -maxdepth 3 \
         \( -name Makefile -o -name makefile \) \
         -not -empty | sort
)

units=()
for mk in "${candidate_makefiles[@]}"; do
    unit_dir="$(dirname "$mk")"
    unit_rel="${unit_dir#"$units_dir"/}"

    is_skipped "$unit_rel" && continue

    # Probe: does this Makefile expose the requested target?
    if make -C "$unit_dir" \
             ORFS_PLATFORM="$platform" \
             ORFS_ROOT="$orfs_root" \
             -n "$target" >/dev/null 2>&1; then
        units+=("$unit_dir")
    fi
done

if [[ -n "$limit" ]] && [[ ${#units[@]} -gt "$limit" ]]; then
    units=("${units[@]:0:$limit}")
fi

if [[ ${#units[@]} -eq 0 ]]; then
    echo "No synthesisable units found under $units_dir (target: $target)"
    exit 0
fi

printf 'Discovered %d synthesisable unit(s)  [target: %s  platform: %s]\n' \
    "${#units[@]}" "$target" "$platform"
for u in "${units[@]}"; do
    echo "  - ${u#"$root_dir"/}"
done

if [[ "$list_only" -eq 1 ]]; then
    exit 0
fi

# --------------------------------------------------------------------------
# Prepare log directories
# --------------------------------------------------------------------------
mkdir -p "$log_root"
start_ts="$(date +%Y%m%d_%H%M%S)"
run_dir="$log_root/run_$start_ts"
mkdir -p "$run_dir"
status_dir="$run_dir/status"
mkdir -p "$status_dir"

echo
echo "Logs: $run_dir"
echo "Yosys: $(command -v yosys)"
echo "Timeout: ${per_unit_timeout}s per unit (0 = unlimited)"
echo

# --------------------------------------------------------------------------
# Worker function: run one unit and write a status file.
# Returns 0 on PASS, 1 on FAIL/TIMEOUT, 2 on SKIP.
# --------------------------------------------------------------------------
run_for_unit() {
    local unit_dir="$1"
    local rel="${unit_dir#"$root_dir"/}"
    local slug="${rel//\//__}"
    local log_file="$run_dir/${slug}.log"
    local status_file="$status_dir/${slug}.status"

    local t_start t_end duration rc
    t_start="$(date +%s)"

    local make_cmd=(
        make -C "$unit_dir"
        ORFS_PLATFORM="$platform"
        ORFS_ROOT="$orfs_root"
        "$target"
    )

    if [[ "$per_unit_timeout" -gt 0 ]]; then
        if timeout "$per_unit_timeout" "${make_cmd[@]}" >"$log_file" 2>&1; then
            rc=0
        else
            rc=$?
        fi
    else
        if "${make_cmd[@]}" >"$log_file" 2>&1; then
            rc=0
        else
            rc=$?
        fi
    fi

    t_end="$(date +%s)"
    duration=$(( t_end - t_start ))

    if [[ "$rc" -eq 0 ]]; then
        printf '  [PASS]  %-50s  (%ds)\n' "$rel" "$duration"
        printf 'PASS\t%s\t%s\t%d\n' "$unit_dir" "$target" "$duration" >"$status_file"
        return 0
    elif [[ "$rc" -eq 124 ]]; then
        printf '  [TIMEOUT] %-50s  (>%ds) - see %s\n' "$rel" "$per_unit_timeout" "$log_file"
        printf 'TIMEOUT\t%s\t%s\t%d\n' "$unit_dir" "$target" "$duration" >"$status_file"
        return 1
    else
        printf '  [FAIL]  %-50s  (%ds) - see %s\n' "$rel" "$duration" "$log_file"
        printf 'FAIL\t%s\t%s\t%d\n' "$unit_dir" "$target" "$duration" >"$status_file"
        return 1
    fi
}

# --------------------------------------------------------------------------
# Dispatch: sequential or parallel
# --------------------------------------------------------------------------
declare -a passed=()
declare -a failed=()

if [[ "$jobs" -le 1 ]]; then
    for unit in "${units[@]}"; do
        if run_for_unit "$unit"; then
            passed+=("$unit")
        else
            failed+=("$unit")
            if [[ "$continue_on_error" -eq 0 ]]; then
                break
            fi
        fi
    done
else
    if [[ "$continue_on_error" -eq 0 ]]; then
        echo "[WARN] --stop-on-error with --jobs>1 stops scheduling new units after first detected failure." >&2
    fi

    active=0
    idx=0
    total="${#units[@]}"
    stop_scheduling=0

    while [[ "$idx" -lt "$total" ]] || [[ "$active" -gt 0 ]]; do
        while [[ "$idx" -lt "$total" ]] && \
              [[ "$active" -lt "$jobs" ]] && \
              [[ "$stop_scheduling" -eq 0 ]]; do
            run_for_unit "${units[$idx]}" &
            active=$(( active + 1 ))
            idx=$(( idx + 1 ))
        done

        if [[ "$active" -gt 0 ]]; then
            if ! wait -n; then
                if [[ "$continue_on_error" -eq 0 ]]; then
                    stop_scheduling=1
                fi
            fi
            active=$(( active - 1 ))
        fi
    done

    # Collect results from status files (deterministic order = submission order).
    while IFS=$'\t' read -r st unit _rest; do
        case "$st" in
            PASS)    passed+=("$unit") ;;
            FAIL|TIMEOUT) failed+=("$unit") ;;
        esac
    done < <(
        for u in "${units[@]}"; do
            slug="${u#"$root_dir"/}"
            slug="${slug//\//__}"
            sf="$status_dir/${slug}.status"
            [[ -f "$sf" ]] && cat "$sf"
        done
    )
fi

# --------------------------------------------------------------------------
# Summary
# --------------------------------------------------------------------------
echo
echo "ORFS synthesis run summary"
echo "  Platform : $platform"
echo "  Target   : $target"
echo "  Logs     : $run_dir"
printf  "  Passed   : %d\n" "${#passed[@]}"
printf  "  Failed   : %d\n" "${#failed[@]}"

if [[ "${#failed[@]}" -gt 0 ]]; then
    echo "  Failed units:"
    for f in "${failed[@]}"; do
        echo "    - ${f#"$root_dir"/}"
    done
    exit 1
fi

exit 0
