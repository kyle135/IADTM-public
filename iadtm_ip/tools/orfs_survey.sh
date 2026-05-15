#!/usr/bin/env bash
# Layer-1 OpenROAD-flow sweep: run `make orfs_synth` in every unit dir,
# parse the log, emit one CSV row per unit + a console summary.
#
# Usage:
#   ./tools/orfs_survey.sh [out.csv]
#
# Env overrides:
#   ORFS_ROOT             default: $HOME/OpenROAD-flow-scripts
#   ORFS_PLATFORM         default: sky130hd
#   ORFS_SURVEY_TIMEOUT   default: 600 (seconds, per unit)

set -uo pipefail

IADTM_IP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ORFS_ROOT="${ORFS_ROOT:-$HOME/OpenROAD-flow-scripts}"
ORFS_ENV="$ORFS_ROOT/env.sh"
if [[ -f "$ORFS_ENV" ]]; then
    # shellcheck disable=SC1090
    source "$ORFS_ENV"
fi

if ! command -v yosys >/dev/null; then
    echo "[orfs_survey] FATAL: yosys not on PATH. Source $ORFS_ENV first." >&2
    exit 1
fi

OUT_CSV="${1:-$IADTM_IP_DIR/orfs_survey.csv}"
PLATFORM="${ORFS_PLATFORM:-sky130hd}"
TIMEOUT="${ORFS_SURVEY_TIMEOUT:-600}"

echo "[orfs_survey] platform=$PLATFORM  yosys=$(command -v yosys)"
echo "[orfs_survey] csv=$OUT_CSV  timeout=${TIMEOUT}s"
echo

echo "unit,status,top,platform,chip_area_um2,ff_cells,total_cells,duration_s,error" > "$OUT_CSV"

mapfile -t makefiles < <(find "$IADTM_IP_DIR/units" -mindepth 3 -maxdepth 3 -name Makefile -not -empty | sort)

# Units that aren't synthesizable as a single top — leaf-gate libraries that
# only make sense to elaborate from a testbench. Skip rather than fail.
SKIP_UNITS=(
    "basic_combinational_logic/bit_wise"
    "basic_combinational_logic/logical"
    "basic_combinational_logic/unary"
    "crypto/common"
)

is_skipped() {
    local needle="$1" item
    for item in "${SKIP_UNITS[@]}"; do
        [[ "$needle" == "$item" ]] && return 0
    done
    return 1
}

total=${#makefiles[@]}
passed=0
failed=0
skipped=0
idx=0

for mk in "${makefiles[@]}"; do
    idx=$((idx + 1))
    unit_dir="$(dirname "$mk")"
    unit_path="${unit_dir#"$IADTM_IP_DIR"/units/}"

    printf "[%2d/%2d] %-44s " "$idx" "$total" "$unit_path"

    if is_skipped "$unit_path"; then
        skipped=$((skipped + 1))
        printf "%-7s (leaf-gate library, no synth top)\n" "skip"
        printf '%s,%s,,,%s,,,,"%s"\n' \
            "$unit_path" "skip" "$PLATFORM" "no synthesizable top" >> "$OUT_CSV"
        continue
    fi

    cap="$(mktemp)"
    start=$(date +%s)
    if timeout "$TIMEOUT" make -C "$unit_dir" orfs_synth \
            ORFS_PLATFORM="$PLATFORM" ORFS_ROOT="$ORFS_ROOT" \
            > "$cap" 2>&1; then
        status="ok"
        passed=$((passed + 1))
    else
        rc=$?
        if [[ $rc -eq 124 ]]; then
            status="timeout"
        else
            status="fail"
        fi
        failed=$((failed + 1))
    fi
    duration=$(( $(date +%s) - start ))

    synth_log="$(ls "$unit_dir"/*_orfs_synth.log 2>/dev/null | head -1)"
    top=""; chip_area=""; ff=""; cells=""; err=""
    if [[ -n "$synth_log" ]]; then
        top="$(basename "$synth_log" _orfs_synth.log)"
        # Last "Chip area for module" line wins (covers multi-top units).
        chip_area="$(grep -h 'Chip area for module' "$synth_log" | tail -1 \
                     | awk -F': ' '{print $2}' | tr -d ' ')"
        # Walk the per-cell stat breakdown. Yosys emits multiple "=== <mod> ==="
        # blocks during synth; only the final one (after liberty mapping) is
        # what we want, so reset on every block boundary.
        read -r cells ff < <(awk '
            /^=== / { c=0; f=0; next }
            $1 ~ /^[0-9]+$/ && NF >= 3 {
                c += $1
                if (tolower($NF) ~ /df/) f += $1
            }
            END { print c+0, f+0 }
        ' "$synth_log")
    fi
    if [[ "$status" != "ok" ]]; then
        err="$(grep -iE 'ERROR|error:' "$cap" | head -1 | tr -d ',' | cut -c1-160)"
    fi
    rm -f "$cap"

    printf "%-7s area=%-10s ff=%-5s cells=%-6s (%ds)\n" \
        "$status" "${chip_area:-?}" "${ff:-?}" "${cells:-?}" "$duration"

    printf '%s,%s,%s,%s,%s,%s,%s,%s,"%s"\n' \
        "$unit_path" "$status" "$top" "$PLATFORM" \
        "$chip_area" "$ff" "$cells" "$duration" "$err" \
        >> "$OUT_CSV"
done

echo
echo "Summary: $passed/$total passed, $failed failed, $skipped skipped."
echo "CSV: $OUT_CSV"
[[ $failed -eq 0 ]]
