#!/usr/bin/env bash
set -euo pipefail

ROOT=/NAS/users/kgilsdorf/IADTM
QUARTUS_BIN=/NAS/tools/altera/18.0/quartus/bin
OUT=/tmp/quartus_fp_remaining_math_$(date +%Y%m%d_%H%M%S)
mkdir -p "$OUT"
SUMMARY="$OUT/remaining_math_summary.tsv"
printf "impl\tmap_only_status\tle_map_only\tpins_map_only\tmap\tfit\tsta\tle_timing\tfmax_mhz\n" > "$SUMMARY"

SRC_DIRS=(
  "$ROOT/iadtm_ip/units/math/fixed_point/hdl"
  "$ROOT/iadtm_ip/units/math/fixed_point/add/hdl"
  "$ROOT/iadtm_ip/units/math/fixed_point/compare/hdl"
  "$ROOT/iadtm_ip/units/math/fixed_point/count_leading/hdl"
  "$ROOT/iadtm_ip/units/math/fixed_point/shift_rotate/hdl"
)
TOPS=(
  fixed_point_add_subtract
  fixed_point_compare
  fixed_point_count_leading_zeros
  fixed_point_count_leading_ones
  fixed_point_shift_rotate
)

build_qsf() {
  local dir="$1"
  local top="$2"
  local vp="$3"
  {
    echo 'set_global_assignment -name FAMILY "Cyclone IV E"'
    echo 'set_global_assignment -name DEVICE EP4CE6E22C8'
    echo "set_global_assignment -name TOP_LEVEL_ENTITY $top"
    echo 'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files'
    if [[ "$vp" == "yes" ]]; then
      echo 'set_global_assignment -name SDC_FILE top.sdc'
      echo 'set_instance_assignment -name VIRTUAL_PIN ON -to *'
    fi
    for d in "${SRC_DIRS[@]}"; do
      for f in "$d"/*.sv; do
        echo "set_global_assignment -name SYSTEMVERILOG_FILE $f"
      done
    done
  } > "$dir/top.qsf"
}

for top in "${TOPS[@]}"; do
  d1="$OUT/${top}_maponly"
  d2="$OUT/${top}_timing"
  mkdir -p "$d1" "$d2"

  printf 'QUARTUS_VERSION = "18.0"\nPROJECT_REVISION = "top"\n' > "$d1/top.qpf"
  build_qsf "$d1" "$top" "no"

  set +e
  "$QUARTUS_BIN/quartus_map" --read_settings_files=off --write_settings_files=off "$d1/top" -c top > "$d1/map.log" 2>&1
  rc_map_only=$?
  set -e

  map_only_status=FAIL
  [[ $rc_map_only -eq 0 ]] && map_only_status=OK

  le_map_only=$(grep -E '^Total logic elements' "$d1/map.log" | tail -1 | sed -E 's/.*: *([0-9,]+).*/\1/' | tr -d ',' || true)
  pins_map_only=$(grep -E '^Total pins' "$d1/map.log" | tail -1 | sed -E 's/.*: *([0-9,]+).*/\1/' | tr -d ',' || true)
  [[ -z "$le_map_only" ]] && le_map_only=NA
  [[ -z "$pins_map_only" ]] && pins_map_only=NA

  printf 'QUARTUS_VERSION = "18.0"\nPROJECT_REVISION = "top"\n' > "$d2/top.qpf"
  build_qsf "$d2" "$top" "yes"
  cat > "$d2/top.sdc" <<'SDC'
create_clock -name virt_clk -period 10.000
set_input_delay -clock virt_clk 0 [all_inputs]
set_output_delay -clock virt_clk 0 [all_outputs]
SDC

  set +e
  "$QUARTUS_BIN/quartus_map" --read_settings_files=off --write_settings_files=off "$d2/top" -c top > "$d2/map.log" 2>&1
  rc_map=$?
  map_status=FAIL
  [[ $rc_map -eq 0 ]] && map_status=OK

  fit_status=SKIP
  sta_status=SKIP
  if [[ "$map_status" == "OK" ]]; then
    "$QUARTUS_BIN/quartus_fit" --read_settings_files=off --write_settings_files=off "$d2/top" -c top > "$d2/fit.log" 2>&1
    rc_fit=$?
    fit_status=FAIL
    [[ $rc_fit -eq 0 ]] && fit_status=OK
    if [[ "$fit_status" == "OK" ]]; then
      "$QUARTUS_BIN/quartus_sta" "$d2/top" -c top > "$d2/sta.log" 2>&1
      rc_sta=$?
      sta_status=FAIL
      [[ $rc_sta -eq 0 ]] && sta_status=OK
    fi
  fi
  set -e

  fit_summary="$d2/output_files/top.fit.summary"
  sta_summary="$d2/output_files/top.sta.summary"

  le_timing=NA
  if [[ -f "$fit_summary" ]]; then
    le_timing=$(grep -E '^Total logic elements' "$fit_summary" | head -1 | sed -E 's/.*: *([0-9,]+).*/\1/' | tr -d ',' || true)
    [[ -z "$le_timing" ]] && le_timing=NA
  fi

  fmax=NA
  if [[ -f "$sta_summary" ]]; then
    worst_slack=$(awk '/^Slack/ {if (min=="" || $3 < min) min=$3} END{print min}' "$sta_summary")
    if [[ -n "$worst_slack" ]]; then
      fmax=$(awk -v s="$worst_slack" 'BEGIN {printf "%.3f", 1000/(10 - s)}')
    fi
  fi

  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$top" "$map_only_status" "$le_map_only" "$pins_map_only" "$map_status" "$fit_status" "$sta_status" "$le_timing" "$fmax" >> "$SUMMARY"

  echo "$top map_only=$map_only_status le_map=$le_map_only pins_map=$pins_map_only map=$map_status fit=$fit_status sta=$sta_status le_timing=$le_timing fmax=$fmax"
done

echo "OUT=$OUT"
cat "$SUMMARY"
