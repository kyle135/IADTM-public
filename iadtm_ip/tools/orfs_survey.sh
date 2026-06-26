#!/usr/bin/env bash
# Layer-1 OpenROAD-flow sweep: run `make orfs_synth` in every unit dir,
# parse the log, emit one CSV row per unit + a console summary.
#
# Usage:
#   ./tools/orfs_survey.sh [out.csv]
#
# Env overrides:
#   ORFS_ROOT             default: ${OPENROAD_HOME:-/NAS/tools/openroad}/OpenROAD-flow-scripts
#   ORFS_PLATFORM         default: sky130hd
#   ORFS_SURVEY_TIMEOUT   default: 600 (seconds, per unit)
#   ORFS_SURVEY_JOBS      default: $(nproc) (concurrent units; 1 = sequential)

set -uo pipefail

IADTM_IP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ORFS_ROOT="${ORFS_ROOT:-${OPENROAD_HOME:-/NAS/tools/openroad}/OpenROAD-flow-scripts}"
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
JOBS="${ORFS_SURVEY_JOBS:-$(nproc)}"

echo "[orfs_survey] platform=$PLATFORM  yosys=$(command -v yosys)"
echo "[orfs_survey] csv=$OUT_CSV  timeout=${TIMEOUT}s  jobs=${JOBS}"
echo

mapfile -t makefiles < <(find "$IADTM_IP_DIR/units" -mindepth 3 -maxdepth 3 \( -name Makefile -o -name makefile \) -not -empty | sort)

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

# Per-job scratch — each unit writes its CSV row and a one-line console
# summary into its own files. The aggregator concats them in submission
# order so output is deterministic regardless of finish order, and parallel
# stdout doesn't get interleaved mid-line.
TMP_DIR="$(mktemp -d -t orfs_survey.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Worker: synth one unit, write `<slug>.row` (CSV) and `<slug>.line` (status).
run_one() {
    local mk="$1" idx="$2" total="$3"
    local unit_dir unit_path slug
    unit_dir="$(dirname "$mk")"
    unit_path="${unit_dir#"$IADTM_IP_DIR"/units/}"
    slug="${unit_path//\//__}"

    local row_file="$TMP_DIR/$slug.row"
    local line_file="$TMP_DIR/$slug.line"

    if is_skipped "$unit_path"; then
        printf '%s,%s,,,%s,,,,,,"%s"\n' \
            "$unit_path" "skip" "$PLATFORM" "no synthesizable top" > "$row_file"
        printf "[%2d/%2d] %-44s %-7s (leaf-gate library, no synth top)\n" \
            "$idx" "$total" "$unit_path" "skip" > "$line_file"
        return 0
    fi

    local cap="$TMP_DIR/$slug.cap"
    local start status rc duration
    start=$(date +%s)
    if timeout "$TIMEOUT" make -C "$unit_dir" orfs_synth \
            ORFS_PLATFORM="$PLATFORM" ORFS_ROOT="$ORFS_ROOT" \
            > "$cap" 2>&1; then
        status="ok"
    else
        rc=$?
        if [[ $rc -eq 124 ]]; then
            status="timeout"
        else
            status="fail"
        fi
    fi
    duration=$(( $(date +%s) - start ))

    local synth_log top chip_area ff cells ram_blocks ram_bits err json
    synth_log="$(ls "$unit_dir"/*_orfs_synth.log 2>/dev/null | head -1)"
    top=""; chip_area=""; ff=""; cells=""; ram_blocks=""; ram_bits=""; err=""
    if [[ -n "$synth_log" ]]; then
        top="$(basename "$synth_log" _orfs_synth.log)"
        # Final stat block only: build the set of FF cell names from yosys's
        # `dfflibmap` pass (which dumps "cell <name> ... is a direct match"
        # lines), then sum any of those in the LAST "=== <top> ===" block.
        read -r cells ff chip_area < <(awk '
            /cell sky130_[A-Za-z0-9_]+.*is a direct match for cell type/ {
                match($0, /sky130_[A-Za-z0-9_]+/)
                if (RSTART > 0) ff_cells[substr($0, RSTART, RLENGTH)] = 1
            }
            /^=== / { last_start = NR }
            { lines[NR] = $0 }
            END {
                tc = 0; ff_total = 0; area = ""
                for (i = last_start; i <= NR; i++) {
                    l = lines[i]
                    if (l ~ /cells$/) {
                        tmp = l; gsub(/^[ \t]+/, "", tmp)
                        split(tmp, t, /[ \t]+/)
                        if (t[1] ~ /^[0-9]+$/) tc = t[1]
                    }
                    if (l ~ /sky130_/) {
                        tmp = l; gsub(/^[ \t]+/, "", tmp)
                        split(tmp, t, /[ \t]+/)
                        cnt = t[1]
                        cell = ""
                        for (j = 1; j in t; j++) if (t[j] != "") cell = t[j]
                        if (cnt ~ /^[0-9]+$/ && (cell in ff_cells)) ff_total += cnt
                    }
                    if (l ~ /Chip area for module/) {
                        tmp = l; sub(/.*: */, "", tmp); gsub(/[ \t]/, "", tmp)
                        area = tmp
                    }
                }
                print tc, ff_total, area
            }
        ' "$synth_log")
        json="$unit_dir/${top}_orfs.json"
        if [[ -f "$json" ]]; then
            read -r ram_blocks ram_bits < <(python3 - "$json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    print(0, 0); sys.exit()
blocks = 0; bits = 0
for _, mod in d.get('modules', {}).items():
    for _, c in mod.get('cells', {}).items():
        if c.get('type') == '$mem_v2':
            blocks += 1
            p = c.get('parameters', {})
            try:
                w = int(p.get('WIDTH', '0'), 2)
                s = int(p.get('SIZE', '0'), 2)
                bits += w * s
            except Exception:
                pass
print(blocks, bits)
PY
)
        fi
    fi
    if [[ "$status" != "ok" ]]; then
        err="$(grep -iE 'ERROR|error:' "$cap" | head -1 | tr -d ',' | cut -c1-160)"
    fi
    rm -f "$cap"

    printf "[%2d/%2d] %-44s %-7s area=%-10s ff=%-6s cells=%-6s ram=%s/%sb (%ds)\n" \
        "$idx" "$total" "$unit_path" \
        "$status" "${chip_area:-?}" "${ff:-?}" "${cells:-?}" \
        "${ram_blocks:-?}" "${ram_bits:-?}" "$duration" > "$line_file"

    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,"%s"\n' \
        "$unit_path" "$status" "$top" "$PLATFORM" \
        "$chip_area" "$ff" "$cells" "$ram_blocks" "$ram_bits" "$duration" "$err" \
        > "$row_file"
}

total=${#makefiles[@]}

# Dispatch with a bounded background-job semaphore. `wait -n` returns when
# any one child exits, so we keep `JOBS` workers busy without GNU parallel.
running=0
declare -a slugs=()
for ((i=0; i<total; i++)); do
    mk="${makefiles[$i]}"
    unit_dir="$(dirname "$mk")"
    unit_path="${unit_dir#"$IADTM_IP_DIR"/units/}"
    slugs+=("${unit_path//\//__}")
    run_one "$mk" "$((i+1))" "$total" &
    running=$((running+1))
    if (( running >= JOBS )); then
        wait -n
        running=$((running-1))
    fi
done
wait

# Aggregate in submission order: stable CSV + console output.
echo "unit,status,top,platform,chip_area_um2,ff_cells,total_cells,ram_blocks,ram_bits,duration_s,error" > "$OUT_CSV"
passed=0; failed=0; skipped=0
for slug in "${slugs[@]}"; do
    [[ -f "$TMP_DIR/$slug.line" ]] && cat "$TMP_DIR/$slug.line"
    if [[ -f "$TMP_DIR/$slug.row" ]]; then
        cat "$TMP_DIR/$slug.row" >> "$OUT_CSV"
        # Second field is status; cheap field grab.
        status_field="$(awk -F, 'NR==1 { print $2 }' "$TMP_DIR/$slug.row")"
        case "$status_field" in
            ok)      passed=$((passed+1)) ;;
            skip)    skipped=$((skipped+1)) ;;
            *)       failed=$((failed+1)) ;;
        esac
    fi
done

echo
echo "Summary: $passed/$total passed, $failed failed, $skipped skipped."
echo "CSV: $OUT_CSV"
[[ $failed -eq 0 ]]
