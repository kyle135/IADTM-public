#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
units_dir="$script_dir/units"
target="librelane_prepare"
list_only=0
jobs=1
timeout_s=600
log_root="$script_dir/.librelane-run-logs"

usage() {
    cat <<'EOF'
Usage: run_librelane_units.sh [options]

Runs a shared LibreLane target in every hardware unit.

Options:
  --list-only          List discovered units without running them
  --target <name>      Target to run (default: librelane_prepare)
  -j, --jobs <N>       Concurrent units (default: 1)
  --timeout <seconds>  Per-unit timeout; 0 disables it (default: 600)
  --log-dir <path>     Log directory (default: .librelane-run-logs)
  -h, --help           Show this help

Common targets:
  librelane_prepare    Elaborate HDL and generate LibreLane configuration
  librelane_synth      Run through LibreLane synthesis
  librelane            Run the full ASIC implementation flow
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --list-only) list_only=1 ;;
        --target)
            shift
            target="${1:-}"
            [[ -n "$target" ]] || { echo "--target requires a value" >&2; exit 2; }
            ;;
        -j|--jobs)
            shift
            jobs="${1:-}"
            [[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "--jobs requires a positive integer" >&2; exit 2; }
            ;;
        --timeout)
            shift
            timeout_s="${1:-}"
            [[ "$timeout_s" =~ ^[0-9]+$ ]] || { echo "--timeout requires a non-negative integer" >&2; exit 2; }
            ;;
        --log-dir)
            shift
            log_root="${1:-}"
            [[ -n "$log_root" ]] || { echo "--log-dir requires a value" >&2; exit 2; }
            ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

mapfile -t makefiles < <(
    find "$units_dir" -name Makefile -type f -not -empty -not -path '*/sw/*' | sort
)

units=()
skipped=()
for makefile in "${makefiles[@]}"; do
    unit_dir="$(dirname "$makefile")"
    # NO_HDL.md marks a directory with no synthesizable HDL (verification-only units,
    # category roots): nothing for LibreLane to prepare
    if [[ -f "$unit_dir/NO_HDL.md" ]]; then
        skipped+=("$unit_dir")
        continue
    fi
    if make -C "$unit_dir" -n "$target" >/dev/null 2>&1; then
        units+=("$unit_dir")
    fi
done

printf 'Discovered %d unit(s) with target %s\n' "${#units[@]}" "$target"
for unit_dir in "${units[@]}"; do
    echo "  - ${unit_dir#"$script_dir"/}"
done
for unit_dir in "${skipped[@]}"; do
    echo "  skipped (NO_HDL.md): ${unit_dir#"$script_dir"/}"
done
[[ "$list_only" -eq 1 ]] && exit 0
[[ "${#units[@]}" -gt 0 ]] || exit 0

run_dir="$log_root/run_$(date +%Y%m%d_%H%M%S)"
status_dir="$run_dir/status"
mkdir -p "$status_dir"

run_unit() {
    local unit_dir="$1" rel slug log_file status_file start rc duration
    rel="${unit_dir#"$script_dir"/}"
    slug="${rel//\//__}"
    log_file="$run_dir/$slug.log"
    status_file="$status_dir/$slug.status"
    start="$(date +%s)"
    rc=0
    if [[ "$timeout_s" -gt 0 ]]; then
        timeout "$timeout_s" make -C "$unit_dir" "$target" >"$log_file" 2>&1 || rc=$?
    else
        make -C "$unit_dir" "$target" >"$log_file" 2>&1 || rc=$?
    fi
    duration=$(( $(date +%s) - start ))
    if [[ "$rc" -eq 0 ]]; then
        printf 'PASS\t%s\t%d\n' "$rel" "$duration" >"$status_file"
    elif [[ "$rc" -eq 124 ]]; then
        printf 'TIMEOUT\t%s\t%d\n' "$rel" "$duration" >"$status_file"
    else
        printf 'FAIL\t%s\t%d\n' "$rel" "$duration" >"$status_file"
    fi
}

running=0
for unit_dir in "${units[@]}"; do
    run_unit "$unit_dir" &
    running=$((running + 1))
    if [[ "$running" -ge "$jobs" ]]; then
        wait -n || true
        running=$((running - 1))
    fi
done
wait

passed=0
failed=0
for unit_dir in "${units[@]}"; do
    rel="${unit_dir#"$script_dir"/}"
    slug="${rel//\//__}"
    status_file="$status_dir/$slug.status"
    IFS=$'\t' read -r status _ duration <"$status_file"
    printf '[%-7s] %-58s %4ss\n' "$status" "$rel" "$duration"
    if [[ "$status" == PASS ]]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
    fi
done

echo "LibreLane run summary: passed=$passed failed=$failed logs=$run_dir"
[[ "$failed" -eq 0 ]]