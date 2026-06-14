#!/usr/bin/env bash
set -u

cd /NAS/users/kgilsdorf/IADTM
QUARTUS_BIN=/NAS/tools/altera/18.0/quartus/bin
OUT=/tmp/quartus_fp_sta_virtualpin_$(date +%Y%m%d_%H%M%S)
mkdir -p "$OUT"
DIV_HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/divide/hdl
MUL_HDL=/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/math/fixed_point/multiply/hdl
SUMMARY="$OUT/sta_summary.tsv"
printf "group\timpl\tmap\tfit\tsta\tlogic_elements\tregisters\tpins\tworst_slack_ns\tfit_summary\tsta_summary\n" > "$SUMMARY"

run_full() {
  local group="$1"
  local impl="$2"
  local top="$3"
  shift 3
  local dir="$OUT/${group}_${impl}"
  local rev=top
  mkdir -p "$dir"
  printf 'QUARTUS_VERSION = "18.0"\nPROJECT_REVISION = "%s"\n' "$rev" > "$dir/$rev.qpf"
  {
    echo 'set_global_assignment -name FAMILY "Cyclone IV E"'
    echo 'set_global_assignment -name DEVICE EP4CE6E22C8'
    echo "set_global_assignment -name TOP_LEVEL_ENTITY $top"
    echo 'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files'
    echo 'set_global_assignment -name SDC_FILE top.sdc'
    echo 'set_instance_assignment -name VIRTUAL_PIN ON -to *'
    for src in "$@"; do
      echo "set_global_assignment -name SYSTEMVERILOG_FILE $src"
    done
  } > "$dir/$rev.qsf"
  cat > "$dir/top.sdc" <<'SDC'
create_clock -name virt_clk -period 10.000
set_input_delay -clock virt_clk 0 [all_inputs]
set_output_delay -clock virt_clk 0 [all_outputs]
SDC

  set +e
  "$QUARTUS_BIN/quartus_map" --read_settings_files=off --write_settings_files=off "$dir/$rev" -c "$rev" > "$dir/map.log" 2>&1
  rc_map=$?
  map_status=FAIL
  [[ $rc_map -eq 0 ]] && map_status=OK
  [[ $rc_map -eq 124 ]] && map_status=TIMEOUT

  fit_status=SKIP
  sta_status=SKIP
  if [[ "$map_status" == OK ]]; then
    "$QUARTUS_BIN/quartus_fit" --read_settings_files=off --write_settings_files=off "$dir/$rev" -c "$rev" > "$dir/fit.log" 2>&1
    rc_fit=$?
    fit_status=FAIL
    [[ $rc_fit -eq 0 ]] && fit_status=OK
    [[ $rc_fit -eq 124 ]] && fit_status=TIMEOUT
    if [[ "$fit_status" == OK ]]; then
      "$QUARTUS_BIN/quartus_sta" "$dir/$rev" -c "$rev" > "$dir/sta.log" 2>&1
      rc_sta=$?
      sta_status=FAIL
      [[ $rc_sta -eq 0 ]] && sta_status=OK
      [[ $rc_sta -eq 124 ]] && sta_status=TIMEOUT
    fi
  fi
  set -e

  local fit_sum="$dir/output_files/$rev.fit.summary"
  local sta_sum="$dir/output_files/$rev.sta.summary"
  local le=NA
  local rg=NA
  local pn=NA
  local slack=NA
  if [[ -f "$fit_sum" ]]; then
    le=$(awk -F: '/^Total logic elements/ {gsub(/[^0-9]/, "", $2); print $2; exit}' "$fit_sum")
    rg=$(awk -F: '/^Total registers/ {gsub(/[^0-9]/, "", $2); print $2; exit}' "$fit_sum")
    pn=$(awk -F: '/^Total pins/ {gsub(/[^0-9]/, "", $2); print $2; exit}' "$fit_sum")
    [[ -z "$le" ]] && le=NA
    [[ -z "$rg" ]] && rg=NA
    [[ -z "$pn" ]] && pn=NA
  fi
  if [[ -f "$sta_sum" ]]; then
    slack=$(awk '/^Slack/ {gsub(/[^0-9.-]/, "", $3); if (min == "" || $3 < min) min = $3} END {if (min == "") print "NA"; else print min}' "$sta_sum")
    [[ -z "$slack" ]] && slack=NA
  fi

  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" "$group" "$impl" "$map_status" "$fit_status" "$sta_status" "$le" "$rg" "$pn" "$slack" "$fit_sum" "$sta_sum" >> "$SUMMARY"
  echo "${group}/${impl} map=${map_status} fit=${fit_status} sta=${sta_status} LE=${le} slack=${slack}"
}

DIV_FILES=("$DIV_HDL"/*.sv)
MUL_FILES=("$MUL_HDL"/*.sv)

for impl in restoring_divide non_restoring_divide radix4_srt_divide newton_raphson_divide goldschmidt_divide digit_recurrence_divide divide; do
  run_full divide "$impl" "$impl" "${DIV_FILES[@]}"
done

for impl in behavioral_multiply array_multiplier shift_add_multiplier booth_multiplier wallace_multiplier dadda_multiplier karatsuba_multiplier; do
  run_full multiply "$impl" "$impl" "${MUL_FILES[@]}"
done

echo "OUT=$OUT"
cat "$SUMMARY"
